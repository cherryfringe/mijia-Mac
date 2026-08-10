import Darwin
import Foundation

struct CommandResult {
    let stdout: String
    let stderr: String
    let status: Int32
}

struct DeviceIdentity {
    let model: String?
}

enum AirConditionSetting: Equatable {
    case mode(String)
    case temperature(Int)
    case fanSpeed(String)
    case swing(String)
}

enum MiioClientError: LocalizedError {
    case executableMissing
    case commandFailed(String)
    case commandTimedOut(String)
    case invalidOutput
    case automaticProfileRequiresIdentification
    case unsupportedModel(String?)
    case unsupportedCapability(String)

    var isConnectionFailure: Bool {
        switch self {
        case .commandFailed, .commandTimedOut, .invalidOutput:
            return true
        case .executableMissing, .automaticProfileRequiresIdentification,
             .unsupportedModel, .unsupportedCapability:
            return false
        }
    }

    var errorDescription: String? {
        switch self {
        case .executableMissing:
            return "找不到 miiocli。请确认工作目录中的 python-miio 环境仍存在。"
        case .commandFailed(let message):
            return message
        case .commandTimedOut(let command):
            return "本地命令超时（\(command)）。设备可能没有有效 token、暂时离线，或当前局域网无法访问；请检查后重试。"
        case .invalidOutput:
            return "设备返回的数据无法解析。"
        case .automaticProfileRequiresIdentification:
            return "设备协议尚未识别，请先读取设备型号。"
        case .unsupportedModel(let model):
            if let model, !model.isEmpty {
                return "已读取设备型号 \(model)，但当前没有匹配的米家插座协议；可在配置中手动选择协议。"
            }
            return "没有读取到设备型号；可在配置中手动选择协议。"
        case .unsupportedCapability(let capability):
            return "当前设备暂不支持可靠的本地控制：\(capability)。"
        }
    }
}

struct MiioClient {
    let executable: URL

    init?() {
        let fileManager = FileManager.default
        var candidates: [URL] = []

        if let configured = ProcessInfo.processInfo.environment["MIIO_CLI"], !configured.isEmpty {
            candidates.append(URL(fileURLWithPath: configured))
        }

        let bundleURL = Bundle.main.bundleURL
        candidates.append(bundleURL.appendingPathComponent("Contents/Resources/miio-runtime/miiocli-run"))
        candidates.append(URL(fileURLWithPath: "/opt/homebrew/bin/miiocli"))
        candidates.append(URL(fileURLWithPath: "/usr/local/bin/miiocli"))

        guard let match = candidates.first(where: { fileManager.isExecutableFile(atPath: $0.path) }) else {
            return nil
        }
        executable = match
    }

    func execute(_ arguments: [String]) throws -> CommandResult {
        try execute(arguments, input: nil)
    }

    private func execute(_ arguments: [String], input: String?) throws -> CommandResult {
        let process = Process()
        let stdoutPipe = Pipe()
        let stderrPipe = Pipe()
        let stdinPipe = input.map { _ in Pipe() }

        process.executableURL = executable
        process.arguments = arguments
        process.standardOutput = stdoutPipe
        process.standardError = stderrPipe
        process.standardInput = stdinPipe

        do {
            try process.run()
        } catch {
            throw MiioClientError.commandFailed("无法启动 miiocli：\(error.localizedDescription)")
        }

        if let input, let stdinPipe {
            stdinPipe.fileHandleForWriting.write(Data(input.utf8))
            stdinPipe.fileHandleForWriting.closeFile()
        }
        let termination = DispatchSemaphore(value: 0)
        DispatchQueue.global(qos: .utility).async {
            process.waitUntilExit()
            termination.signal()
        }

        let timeout = commandTimeout(for: arguments)
        guard termination.wait(timeout: .now() + timeout) == .success else {
            process.terminate()
            if termination.wait(timeout: .now() + 1.0) == .timedOut {
                if process.isRunning {
                    _ = kill(process.processIdentifier, SIGKILL)
                }
                _ = termination.wait(timeout: .now() + 1.0)
            }
            throw MiioClientError.commandTimedOut(commandLabel(for: arguments))
        }

        let stdout = String(data: stdoutPipe.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
        let stderr = String(data: stderrPipe.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
        return CommandResult(stdout: stdout, stderr: stderr, status: process.terminationStatus)
    }

    private func commandTimeout(for arguments: [String]) -> TimeInterval {
        if arguments.first == "discover" { return 15 }
        if arguments.first == "cloud" { return 45 }
        return 15
    }

    private func commandLabel(for arguments: [String]) -> String {
        arguments.first ?? "miiocli"
    }

    func cloudDevices(username: String, password: String, locale: String) throws -> [CloudDeviceInfo] {
        let result = try execute(
            ["cloud", "list"],
            input: "\(username)\n\(password)\n\(locale)\n"
        )
        let text = result.stdout + "\n" + result.stderr
        let devices = parseCloudDevices(text)
        if result.status != 0 || text.localizedCaseInsensitiveContains("login failed") || text.contains("Error:") {
            throw MiioClientError.commandFailed(cleanCloudError(text))
        }
        return devices
    }

    func discover() throws -> [DiscoveredDevice] {
        let result = try execute(["discover"])
        guard result.status == 0 else {
            throw MiioClientError.commandFailed(cleanError(result.stderr))
        }

        let text = result.stdout + "\n" + result.stderr
        let range = NSRange(text.startIndex..<text.endIndex, in: text)
        var typesByIP: [String: String] = [:]

        let supportedRegex = try NSRegularExpression(pattern: #"Found a supported '([^']+)' at ([0-9.]+)"#)
        for match in supportedRegex.matches(in: text, range: range) {
            guard let typeRange = Range(match.range(at: 1), in: text),
                  let ipRange = Range(match.range(at: 2), in: text) else {
                continue
            }
            typesByIP[String(text[ipRange])] = String(text[typeRange])
        }

        // The mDNS part of python-miio does not recognize every plug model.
        // Keep the miIO handshake responders as generic candidates so the user
        // can select the actual air-conditioner socket by IP and protocol.
        let responderRegex = try NSRegularExpression(pattern: #"IP ([0-9.]+) \(ID:"#)
        for match in responderRegex.matches(in: text, range: range) {
            guard let ipRange = Range(match.range(at: 1), in: text) else { continue }
            let ip = String(text[ipRange])
            if typesByIP[ip] == nil {
                typesByIP[ip] = "MiIO"
            }
        }

        return typesByIP.keys.sorted().map { ip in
            DiscoveredDevice(type: typesByIP[ip] ?? "MiIO", ip: ip)
        }
    }

    func status(ip: String, token: String, profile: DeviceProfile) throws -> DeviceStatus {
        switch profile {
        case .automatic:
            throw MiioClientError.automaticProfileRequiresIdentification
        case .smartPlug:
            return try smartPlugStatus(ip: ip, token: token)
        case .powerStrip:
            return try statusCommand(
                command: "powerstrip",
                ip: ip,
                token: token,
                powerKeys: ["power", "on"]
            )
        case .airCompanionV3:
            return try statusCommand(
                command: "airconditioningcompanionv3",
                ip: ip,
                token: token,
                powerKeys: ["power_socket", "socket_power", "power"]
            )
        case .airCompanion:
            return try statusCommand(
                command: "airconditioningcompanion",
                ip: ip,
                token: token,
                powerKeys: ["power"]
            )
        case .airCompanionMCN02:
            return try statusCommand(
                command: "airconditioningcompanionmcn02",
                ip: ip,
                token: token,
                powerKeys: ["power"],
                model: "lumi.acpartner.mcn02"
            )
        case .yeelight:
            return try statusCommand(
                command: "yeelight",
                ip: ip,
                token: token,
                powerKeys: ["power"],
                model: nil
            )
        case .philipsBulb:
            return try statusCommand(
                command: "philipsbulb",
                ip: ip,
                token: token,
                powerKeys: ["power"]
            )
        case .philipsWhiteBulb:
            return try statusCommand(
                command: "philipswhitebulb",
                ip: ip,
                token: token,
                powerKeys: ["power"]
            )
        case .philipsMoonlight:
            return try statusCommand(
                command: "philipsmoonlight",
                ip: ip,
                token: token,
                powerKeys: ["power", "pow"]
            )
        case .philipsCeiling:
            return try statusCommand(
                command: "ceil",
                ip: ip,
                token: token,
                powerKeys: ["power"]
            )
        case .philipsEyecare:
            return try statusCommand(
                command: "philipseyecare",
                ip: ip,
                token: token,
                powerKeys: ["power"]
            )
        case .philipsRWRead:
            return try statusCommand(
                command: "philipsrwread",
                ip: ip,
                token: token,
                powerKeys: ["power"]
            )
        case .wifiSpeaker:
            return try wifiSpeakerStatus(ip: ip, token: token)
        case .genericMiot:
            throw MiioClientError.unsupportedModel(nil)
        }
    }

    /// Reads the known MIoT properties of the MCN02 locally in one request.
    /// This is the first connection route for this model; the older
    /// airconditioningcompanion command remains available as a compatibility
    /// fallback when the device rejects the MIoT property request.
    func localMIoTMCN02Status(ip: String, token: String) throws -> DeviceStatus {
        let properties: [(siid: Int, piid: Int)] = [
            (2, 1), // air-conditioner on
            (2, 2), // mode
            (2, 3), // target temperature
            (3, 1), // fan level
            (3, 2), // vertical swing
            (5, 1)  // electric power
        ]
        let payloadObject: [[String: Any]] = properties.map { property in
            [
                "did": "(property.siid)-(property.piid)",
                "siid": property.siid,
                "piid": property.piid
            ]
        }
        let payloadData = try JSONSerialization.data(withJSONObject: payloadObject)
        guard let payload = String(data: payloadData, encoding: .utf8) else {
            throw MiioClientError.invalidOutput
        }

        let result = try execute([
            "-o", "json", "miotdevice",
            "--ip", ip,
            "--token", token,
            "--model", "lumi.acpartner.mcn02",
            "raw_command", "get_properties", payload
        ])
        guard result.status == 0 else {
            throw MiioClientError.commandFailed(cleanError(result.stderr))
        }

        guard let object = jsonObject(from: result.stdout) else {
            throw MiioClientError.invalidOutput
        }
        let rows: [Any]
        if let array = object as? [Any] {
            rows = array
        } else if let dictionary = object as? [String: Any],
                  let resultRows = dictionary["result"] as? [Any] {
            rows = resultRows
        } else {
            throw MiioClientError.invalidOutput
        }

        func value(siid: Int, piid: Int, fallbackIndex: Int) -> Any? {
            if let row = rows.compactMap({ $0 as? [String: Any] }).first(where: { row in
                numberValue(row["siid"]) == siid && numberValue(row["piid"]) == piid
            }) {
                return row["value"]
            }
            guard rows.indices.contains(fallbackIndex) else { return nil }
            if let row = rows[fallbackIndex] as? [String: Any], row["value"] != nil {
                return row["value"]
            }
            return rows[fallbackIndex]
        }

        func intValue(_ value: Any?) -> Int? {
            numberValue(value)
        }

        func doubleValue(_ value: Any?) -> Double? {
            if let number = value as? NSNumber { return number.doubleValue }
            if let text = value as? String { return Double(text) }
            return nil
        }

        func boolValue(_ value: Any?) -> Bool? {
            if let value = value as? Bool { return value }
            if let number = value as? NSNumber { return number.boolValue }
            if let text = value as? String {
                switch text.lowercased() {
                case "true", "on", "1": return true
                case "false", "off", "0": return false
                default: return nil
                }
            }
            return nil
        }

        let modeNames = ["auto", "cool", "dry", "heat", "wind"]
        let fanNames = ["auto_fan", "small_fan", "medium_fan", "large_fan"]
        let mode = intValue(value(siid: 2, piid: 2, fallbackIndex: 1)).flatMap {
            modeNames.indices.contains($0) ? modeNames[$0] : nil
        }
        let fanSpeed = intValue(value(siid: 3, piid: 1, fallbackIndex: 3)).flatMap {
            fanNames.indices.contains($0) ? fanNames[$0] : nil
        }
        let swing = boolValue(value(siid: 3, piid: 2, fallbackIndex: 4)).map { $0 ? "on" : "off" }
        let power = boolValue(value(siid: 2, piid: 1, fallbackIndex: 0))
        let temperature = doubleValue(value(siid: 2, piid: 3, fallbackIndex: 2))
        guard power != nil || mode != nil || temperature != nil else {
            throw MiioClientError.invalidOutput
        }

        return DeviceStatus(
            model: "lumi.acpartner.mcn02",
            power: power,
            mode: mode,
            temperature: temperature,
            humidity: nil,
            filterRemaining: nil,
            updatedAt: Date(),
            error: nil,
            raw: result.stdout,
            fanSpeed: fanSpeed,
            swing: swing,
            loadPower: doubleValue(value(siid: 5, piid: 1, fallbackIndex: 5)),
            connectionFailed: false
        )
    }

    /// Writes a single MCN02 MIoT property locally.
    func setLocalMIoTMCN02Setting(
        ip: String,
        token: String,
        setting: AirConditionSetting
    ) throws {
        let property: (siid: Int, piid: Int, value: String, valueType: String)
        switch setting {
        case .mode(let mode):
            guard let normalized = MCN02CloudSpec.normalizeMode(mode) else {
                throw MiioClientError.commandFailed("当前 MCN02 空调模式无法映射：\(mode)。")
            }
            let values = ["auto", "cool", "dry", "heat", "wind"]
            guard let value = values.firstIndex(of: normalized) else {
                throw MiioClientError.commandFailed("当前 MCN02 空调模式无法映射：\(mode)。")
            }
            property = (2, 2, String(value), "int")
        case .temperature(let temperature):
            guard (16...30).contains(temperature) else {
                throw MiioClientError.commandFailed("空调目标温度必须在 16℃ 到 30℃ 之间。")
            }
            property = (2, 3, String(temperature), "float")
        case .fanSpeed(let fanSpeed):
            guard let normalized = MCN02CloudSpec.normalizeFan(fanSpeed) else {
                throw MiioClientError.commandFailed("当前 MCN02 空调风速无法映射：\(fanSpeed)。")
            }
            let values = ["auto_fan", "small_fan", "medium_fan", "large_fan"]
            guard let value = values.firstIndex(of: normalized) else {
                throw MiioClientError.commandFailed("当前 MCN02 空调风速无法映射：\(fanSpeed)。")
            }
            property = (3, 1, String(value), "int")
        case .swing(let swing):
            let normalized = swing.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            guard ["on", "off", "0", "1", "true", "false"].contains(normalized) else {
                throw MiioClientError.commandFailed("当前 MCN02 空调摆风状态无法映射：\(swing)。")
            }
            property = (3, 2, (["on", "1", "true"].contains(normalized)) ? "true" : "false", "bool")
        }

        try runControl([
            "miotdevice",
            "--ip", ip,
            "--token", token,
            "--model", "lumi.acpartner.mcn02",
            "set_property_by",
            String(property.siid),
            String(property.piid),
            property.value,
            property.valueType
        ])
    }

    func setLocalMIoTMCN02Power(ip: String, token: String, on: Bool) throws {
        try runControl([
            "miotdevice",
            "--ip", ip,
            "--token", token,
            "--model", "lumi.acpartner.mcn02",
            "set_property_by",
            "2", "1", on ? "true" : "false", "bool"
        ])
    }

    func setPower(ip: String, token: String, profile: DeviceProfile, on: Bool) throws {
        let command: String
        let action: String
        switch profile {
        case .automatic:
            throw MiioClientError.automaticProfileRequiresIdentification
        case .smartPlug:
            command = "chuangmiplug"
            action = on ? "on" : "off"
        case .powerStrip:
            command = "powerstrip"
            action = on ? "on" : "off"
        case .airCompanionV3:
            command = "airconditioningcompanionv3"
            action = on ? "socket_on" : "socket_off"
        case .airCompanion:
            command = "airconditioningcompanion"
            action = on ? "on" : "off"
        case .airCompanionMCN02:
            command = "airconditioningcompanionmcn02"
            action = on ? "on" : "off"
        case .yeelight:
            command = "yeelight"
            action = on ? "on" : "off"
        case .philipsBulb:
            command = "philipsbulb"
            action = on ? "on" : "off"
        case .philipsWhiteBulb:
            command = "philipswhitebulb"
            action = on ? "on" : "off"
        case .philipsMoonlight:
            command = "philipsmoonlight"
            action = on ? "on" : "off"
        case .philipsCeiling:
            command = "ceil"
            action = on ? "on" : "off"
        case .philipsEyecare:
            command = "philipseyecare"
            action = on ? "on" : "off"
        case .philipsRWRead:
            command = "philipsrwread"
            action = on ? "on" : "off"
        case .wifiSpeaker, .genericMiot:
            throw MiioClientError.unsupportedCapability("电源")
        }

        var arguments = [
            command,
            "--ip", ip,
            "--token", token,
        ]
        if profile == .airCompanionMCN02 {
            arguments.append(contentsOf: ["--model", "lumi.acpartner.mcn02"])
        }
        arguments.append(action)

        let result = try execute(arguments)
        guard result.status == 0 else {
            throw MiioClientError.commandFailed(cleanError(result.stderr))
        }
    }

    /// Builds the python-miio `send_configuration` invocation without
    /// contacting a device. Keeping this mapping pure makes it testable and
    /// prevents the UI from inventing an IR command for an unknown model.
    static func makeAirConditionConfigurationArguments(
        ip: String,
        token: String,
        profile: DeviceProfile,
        deviceModel: String?,
        modelHex: String,
        power: Bool,
        mode: String,
        temperature: Int,
        fanSpeed: String,
        swing: String,
        led: Bool
    ) throws -> [String] {
        guard profile == .airCompanion || profile == .airCompanionV3 else {
            throw MiioClientError.unsupportedCapability("空调模式/温度/风速/摆风")
        }

        let normalizedModelHex = modelHex
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .uppercased()
        guard normalizedModelHex.count == 18,
              normalizedModelHex.allSatisfy(\.isHexDigit) else {
            throw MiioClientError.commandFailed("没有读取到有效的空调遥控型号，暂时不会发送调节命令；请先刷新状态。")
        }

        guard (16...32).contains(temperature) else {
            throw MiioClientError.commandFailed("空调目标温度必须在 16℃ 到 32℃ 之间。")
        }

        let operationMode: String
        switch mode.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
        case "heat": operationMode = "heat"
        case "cool": operationMode = "cool"
        case "auto": operationMode = "auto"
        case "dry", "dehumidify": operationMode = "dehumidify"
        case "wind", "fan", "ventilate": operationMode = "ventilate"
        default:
            throw MiioClientError.commandFailed("当前空调模式无法映射到本地红外协议：\(mode)。")
        }

        let normalizedFanSpeed = fanSpeed
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
        let cliFanSpeed: String
        switch normalizedFanSpeed {
        case "low", "small_fan": cliFanSpeed = "low"
        case "medium", "medium_fan": cliFanSpeed = "medium"
        case "high", "large_fan": cliFanSpeed = "high"
        case "auto", "auto_fan": cliFanSpeed = "auto"
        default:
            throw MiioClientError.commandFailed("当前空调风速无法映射到本地红外协议：\(fanSpeed)。")
        }

        let normalizedSwing = swing
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
        let cliSwing: String
        switch normalizedSwing {
        case "on", "0": cliSwing = "on"
        case "off", "1": cliSwing = "off"
        case "unknown2", "2": cliSwing = "unknown2"
        case "unknown7", "7": cliSwing = "unknown7"
        case "chigoon", "c": cliSwing = "chigoon"
        case "chigoff", "d": cliSwing = "chigoff"
        default:
            throw MiioClientError.commandFailed("当前空调摆风状态无法映射到本地红外协议：\(swing)。")
        }

        let fallbackModel = profile == .airCompanionV3
            ? "lumi.acpartner.v3"
            : "lumi.acpartner.v2"
        let requestedModel = deviceModel?
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
        let supportedModels = [
            "lumi.acpartner.v1",
            "lumi.acpartner.v2",
            "lumi.acpartner.v3"
        ]
        let cliModel = requestedModel.flatMap { supportedModels.contains($0) ? $0 : nil }
            ?? fallbackModel

        return [
            "airconditioningcompanion",
            "--ip", ip,
            "--token", token,
            "--model", cliModel,
            "send_configuration",
            normalizedModelHex,
            power ? "on" : "off",
            operationMode,
            String(temperature),
            cliFanSpeed,
            cliSwing,
            led ? "on" : "off"
        ]
    }

    /// MCN02 accepts the four climate settings as individual raw commands.
    /// The parameters are expressed as a Python literal because that is the
    /// interface exposed by the bundled miiocli `raw_command` command.
    static func makeMCN02AirConditionConfigurationArguments(
        ip: String,
        token: String,
        mode: String,
        temperature: Int,
        fanSpeed: String,
        swing: String
    ) throws -> [[String]] {
        try [
            makeMCN02AirConditionSettingArguments(
                ip: ip,
                token: token,
                setting: .mode(mode)
            ),
            makeMCN02AirConditionSettingArguments(
                ip: ip,
                token: token,
                setting: .temperature(temperature)
            ),
            makeMCN02AirConditionSettingArguments(
                ip: ip,
                token: token,
                setting: .fanSpeed(fanSpeed)
            ),
            makeMCN02AirConditionSettingArguments(
                ip: ip,
                token: token,
                setting: .swing(swing)
            )
        ]
    }

    /// Builds one MCN02 raw command. The UI changes one property at a time,
    /// so a single command avoids replaying stale climate settings and makes
    /// each adjustment faster and easier to diagnose.
    static func makeMCN02AirConditionSettingArguments(
        ip: String,
        token: String,
        setting: AirConditionSetting
    ) throws -> [String] {
        let prefix = [
            "airconditioningcompanionmcn02",
            "--ip", ip,
            "--token", token,
            "--model", "lumi.acpartner.mcn02",
            "raw_command"
        ]
        func rawArguments(_ command: String, _ parameter: String, numeric: Bool = false) -> [String] {
            prefix + [command, numeric ? "[\(parameter)]" : "[\"\(parameter)\"]"]
        }

        switch setting {
        case .mode(let mode):
            let normalizedMode = mode
                .trimmingCharacters(in: .whitespacesAndNewlines)
                .lowercased()
            let cliMode: String
            switch normalizedMode {
            case "heat", "cool", "auto", "dry": cliMode = normalizedMode
            case "dehumidify": cliMode = "dry"
            case "wind", "fan", "ventilate": cliMode = "wind"
            default:
                throw MiioClientError.commandFailed("当前 MCN02 空调模式无法映射：\(mode)。")
            }
            return rawArguments("set_mode", cliMode)

        case .temperature(let temperature):
            guard (16...30).contains(temperature) else {
                throw MiioClientError.commandFailed("空调目标温度必须在 16℃ 到 30℃ 之间。")
            }
            return rawArguments("set_tar_temp", String(temperature), numeric: true)

        case .fanSpeed(let fanSpeed):
            let normalizedFanSpeed = fanSpeed
                .trimmingCharacters(in: .whitespacesAndNewlines)
                .lowercased()
            let cliFanSpeed: String
            switch normalizedFanSpeed {
            case "auto", "auto_fan": cliFanSpeed = "auto_fan"
            case "low", "small_fan": cliFanSpeed = "small_fan"
            case "medium", "medium_fan": cliFanSpeed = "medium_fan"
            case "high", "large_fan": cliFanSpeed = "large_fan"
            default:
                throw MiioClientError.commandFailed("当前 MCN02 空调风速无法映射：\(fanSpeed)。")
            }
            return rawArguments("set_fan_level", cliFanSpeed)

        case .swing(let swing):
            let normalizedSwing = swing
                .trimmingCharacters(in: .whitespacesAndNewlines)
                .lowercased()
            let cliSwing: String
            switch normalizedSwing {
            case "on", "0": cliSwing = "on"
            case "off", "1": cliSwing = "off"
            default:
                throw MiioClientError.commandFailed("当前 MCN02 空调摆风状态无法映射：\(swing)。")
            }
            return rawArguments("set_ver_swing", cliSwing)
        }
    }

    func setAirConditionConfiguration(
        ip: String,
        token: String,
        profile: DeviceProfile,
        deviceModel: String?,
        modelHex: String,
        power: Bool,
        mode: String,
        temperature: Int,
        fanSpeed: String,
        swing: String,
        led: Bool,
        changedSetting: AirConditionSetting? = nil
    ) throws {
        if profile == .airCompanionMCN02 {
            if let changedSetting {
                try runControl(try Self.makeMCN02AirConditionSettingArguments(
                    ip: ip,
                    token: token,
                    setting: changedSetting
                ))
                return
            }

            let commands = try Self.makeMCN02AirConditionConfigurationArguments(
                ip: ip,
                token: token,
                mode: mode,
                temperature: temperature,
                fanSpeed: fanSpeed,
                swing: swing
            )
            for command in commands {
                try runControl(command)
            }
            return
        }

        let arguments = try Self.makeAirConditionConfigurationArguments(
            ip: ip,
            token: token,
            profile: profile,
            deviceModel: deviceModel,
            modelHex: modelHex,
            power: power,
            mode: mode,
            temperature: temperature,
            fanSpeed: fanSpeed,
            swing: swing,
            led: led
        )
        try runControl(arguments)
    }

    func identify(ip: String, token: String) throws -> DeviceIdentity {
        let result = try execute([
            "-o", "json", "device",
            "--ip", ip,
            "--token", token,
            "info"
        ])

        guard result.status == 0 else {
            throw MiioClientError.commandFailed(cleanError(result.stderr))
        }

        let model = jsonDictionary(from: result.stdout)?["model"] as? String
        return DeviceIdentity(model: model)
    }

    private func smartPlugStatus(ip: String, token: String) throws -> DeviceStatus {
        // Different plug generations use either `power` or `on`. Try the
        // common models only when the default model does not expose power.
        let models = [
            "",
            "chuangmi.plug.m1",
            "chuangmi.plug.m3",
            "chuangmi.plug.v2",
            "chuangmi.plug.v1",
            "chuangmi.plug.v3",
            "chuangmi.plug.hmi205",
            "chuangmi.plug.hmi206",
            "chuangmi.plug.hmi208"
        ]
        var lastStatus: DeviceStatus?
        var lastError = "米家智能插座状态读取失败。"

        for model in models {
            var arguments = [
                "-o", "json", "chuangmiplug",
                "--ip", ip,
                "--token", token
            ]
            if !model.isEmpty {
                arguments.append(contentsOf: ["--model", model])
            }
            arguments.append("status")

            let result = try execute(arguments)
            if result.status == 0 {
                let status = parseStatus(result.stdout, powerKeys: ["power", "on"])
                if status.power != nil {
                    return status
                }
                lastStatus = status
            } else {
                lastError = cleanError(result.stderr)
            }
        }

        if let lastStatus, lastStatus.power != nil {
            return lastStatus
        }
        if lastStatus != nil {
            throw MiioClientError.invalidOutput
        }
        throw MiioClientError.commandFailed(lastError)
    }

    private func statusCommand(
        command: String,
        ip: String,
        token: String,
        powerKeys: [String],
        model: String? = nil,
        requirePower: Bool = true
    ) throws -> DeviceStatus {
        var arguments = [
            "-o", "json", command,
            "--ip", ip,
            "--token", token,
        ]
        if let model {
            arguments.append(contentsOf: ["--model", model])
        }
        arguments.append("status")

        let result = try execute(arguments)

        guard result.status == 0 else {
            throw MiioClientError.commandFailed(cleanError(result.stderr))
        }
        let status = parseStatus(result.stdout, powerKeys: powerKeys)
        guard !requirePower || status.power != nil else {
            throw MiioClientError.invalidOutput
        }
        return status
    }

    private func wifiSpeakerStatus(ip: String, token: String) throws -> DeviceStatus {
        var status = try statusCommand(
            command: "wifispeaker",
            ip: ip,
            token: token,
            powerKeys: [],
            requirePower: false
        )

        let arguments = [
            "-o", "json", "wifispeaker",
            "--ip", ip,
            "--token", token,
            "volume"
        ]
        let volumeResult = try execute(arguments)
        if volumeResult.status == 0,
           let volume = numberFromJSON(volumeResult.stdout) {
            status.volume = volume
        }
        return status
    }

    func setBrightness(ip: String, token: String, profile: DeviceProfile, value: Int) throws {
        let command: String
        let range: ClosedRange<Int>
        switch profile {
        case .yeelight:
            command = "yeelight"
            range = 0...100
        case .philipsBulb, .philipsWhiteBulb, .philipsMoonlight, .philipsCeiling,
             .philipsEyecare, .philipsRWRead:
            command = profile == .philipsBulb ? "philipsbulb" : profile.cliCommand
            range = 1...100
        default:
            throw MiioClientError.unsupportedCapability("亮度")
        }
        guard range.contains(value) else {
            throw MiioClientError.commandFailed("亮度必须在 0 到 100 之间。")
        }
        try runControl([command, "--ip", ip, "--token", token, "set_brightness", String(value)])
    }

    func setColorTemperature(ip: String, token: String, profile: DeviceProfile, value: Int) throws {
        switch profile {
        case .yeelight:
            guard (1700...6500).contains(value) else {
                throw MiioClientError.commandFailed("色温必须在 1700K 到 6500K 之间。")
            }
            try runControl(["yeelight", "--ip", ip, "--token", token, "set_color_temp", String(value)])
        case .philipsBulb, .philipsMoonlight, .philipsCeiling:
            guard (1...100).contains(value) else {
                throw MiioClientError.commandFailed("飞利浦灯具色温档位必须在 1 到 100 之间。")
            }
            try runControl([
                profile.cliCommand, "--ip", ip, "--token", token,
                "set_color_temperature", String(value)
            ])
        default:
            throw MiioClientError.unsupportedCapability("色温")
        }
    }

    func setRGB(ip: String, token: String, profile: DeviceProfile, red: Int, green: Int, blue: Int) throws {
        guard profile == .yeelight || profile == .philipsMoonlight else {
            throw MiioClientError.unsupportedCapability("颜色")
        }
        let values = [red, green, blue]
        guard values.allSatisfy({ (0...255).contains($0) }) else {
            throw MiioClientError.commandFailed("RGB 每个颜色分量必须在 0 到 255 之间。")
        }
        try runControl([
            profile.cliCommand, "--ip", ip, "--token", token,
            "set_rgb", String(red), String(green), String(blue)
        ])
    }

    func setScene(ip: String, token: String, profile: DeviceProfile, scene: Int) throws {
        guard profile.capabilities.contains(.scene) else {
            throw MiioClientError.unsupportedCapability("场景")
        }
        let maxScene = profile == .philipsMoonlight ? 6 : 4
        guard (1...maxScene).contains(scene) else {
            throw MiioClientError.commandFailed("当前设备场景编号必须在 1 到 \(maxScene) 之间。")
        }
        try runControl([
            profile.cliCommand, "--ip", ip, "--token", token,
            "set_scene", String(scene)
        ])
    }

    func setAmbientLight(ip: String, token: String, profile: DeviceProfile, on: Bool) throws {
        guard profile == .philipsEyecare else {
            throw MiioClientError.unsupportedCapability("环境灯")
        }
        try runControl([
            profile.cliCommand, "--ip", ip, "--token", token,
            on ? "ambient_on" : "ambient_off"
        ])
    }

    func setAmbientBrightness(ip: String, token: String, profile: DeviceProfile, value: Int) throws {
        guard profile == .philipsEyecare else {
            throw MiioClientError.unsupportedCapability("环境灯亮度")
        }
        guard (1...100).contains(value) else {
            throw MiioClientError.commandFailed("环境灯亮度必须在 1 到 100 之间。")
        }
        try runControl([
            profile.cliCommand, "--ip", ip, "--token", token,
            "set_ambient_brightness", String(value)
        ])
    }

    func setEyeCare(ip: String, token: String, profile: DeviceProfile, on: Bool) throws {
        guard profile == .philipsEyecare else {
            throw MiioClientError.unsupportedCapability("护眼模式")
        }
        try runControl([
            profile.cliCommand, "--ip", ip, "--token", token,
            on ? "eyecare_on" : "eyecare_off"
        ])
    }

    func setMotionDetection(ip: String, token: String, profile: DeviceProfile, on: Bool) throws {
        guard profile == .philipsRWRead else {
            throw MiioClientError.unsupportedCapability("人体感应")
        }
        try runControl([
            profile.cliCommand, "--ip", ip, "--token", token,
            "set_motion_detection", on ? "true" : "false"
        ])
    }

    func setChildLock(ip: String, token: String, profile: DeviceProfile, on: Bool) throws {
        guard profile == .philipsRWRead else {
            throw MiioClientError.unsupportedCapability("童锁")
        }
        try runControl([
            profile.cliCommand, "--ip", ip, "--token", token,
            "set_child_lock", on ? "true" : "false"
        ])
    }

    func setSmartNightLight(ip: String, token: String, profile: DeviceProfile, on: Bool) throws {
        guard profile == .philipsEyecare || profile == .philipsCeiling else {
            throw MiioClientError.unsupportedCapability("夜灯")
        }
        try runControl([
            profile.cliCommand, "--ip", ip, "--token", token,
            on ? "smart_night_light_on" : "smart_night_light_off"
        ])
    }

    func setAutomaticColorTemperature(ip: String, token: String, profile: DeviceProfile, on: Bool) throws {
        guard profile == .philipsCeiling else {
            throw MiioClientError.unsupportedCapability("自动色温")
        }
        try runControl([
            profile.cliCommand, "--ip", ip, "--token", token,
            on ? "automatic_color_temperature_on" : "automatic_color_temperature_off"
        ])
    }

    func togglePlayback(ip: String, token: String, profile: DeviceProfile) throws {
        guard profile == .wifiSpeaker else {
            throw MiioClientError.unsupportedCapability("播放控制")
        }
        try runControl(["wifispeaker", "--ip", ip, "--token", token, "toggle"])
    }

    func changeVolume(ip: String, token: String, profile: DeviceProfile, delta: Int) throws {
        guard profile == .wifiSpeaker else {
            throw MiioClientError.unsupportedCapability("音量")
        }
        guard delta != 0 else { return }
        let command = delta > 0 ? "volume_up" : "volume_down"
        try runControl([
            "wifispeaker", "--ip", ip, "--token", token,
            command, String(abs(delta))
        ])
    }

    func skipTrack(ip: String, token: String, profile: DeviceProfile, forward: Bool) throws {
        guard profile == .wifiSpeaker else {
            throw MiioClientError.unsupportedCapability("曲目控制")
        }
        try runControl([
            "wifispeaker", "--ip", ip, "--token", token,
            forward ? "track_next" : "track_previous"
        ])
    }

    private func runControl(_ arguments: [String]) throws {
        let result = try execute(arguments)
        guard result.status == 0 else {
            throw MiioClientError.commandFailed(cleanError(result.stderr))
        }
    }

    private func cleanError(_ text: String) -> String {
        let lines = text
            .split(separator: "\n")
            .map(String.init)
            .filter { !$0.contains("Sending discovery") && !$0.contains("Discovery done") }
        return lines.last ?? "米家本地命令执行失败。"
    }

    private func cleanCloudError(_ text: String) -> String {
        if text.localizedCaseInsensitiveContains("login failed") {
            return "米家云端拒绝了旧版密码登录。请确认账号标识和地区；如果米家账号使用验证码、二维码或安全验证登录，请改用“二维码免密登录”。"
        }

        let lines = text
            .split(separator: "\n")
            .map(String.init)
            .filter {
                !$0.contains("Username:") &&
                !$0.contains("Password:") &&
                !$0.contains("Locale") &&
                !$0.contains("Token:") &&
                !$0.contains("IP:")
            }
        return lines.last?.trimmingCharacters(in: .whitespacesAndNewlines)
            ?? "米家账号登录失败，请检查账号、密码和地区。"
    }

    private func parseCloudDevices(_ text: String) -> [CloudDeviceInfo] {
        struct Draft {
            var id = ""
            var name = ""
            var description = ""
            var model = ""
            var ip = ""
            var token = ""
            var locale = ""
        }

        func finish(_ draft: Draft?) -> CloudDeviceInfo? {
            guard let draft,
                  !draft.id.isEmpty || !draft.name.isEmpty || !draft.model.isEmpty || !draft.ip.isEmpty else {
                return nil
            }
            // Keep cloud devices even when the legacy command does not expose
            // a token or current LAN address. The UI can then explain why a
            // device cannot be imported instead of silently hiding it.
            return CloudDeviceInfo(
                id: draft.id.isEmpty ? draft.ip : draft.id,
                name: draft.name.isEmpty ? "米家设备" : draft.name,
                description: draft.description,
                model: draft.model,
                ip: draft.ip.trimmingCharacters(in: .whitespacesAndNewlines),
                token: draft.token.trimmingCharacters(in: .whitespacesAndNewlines),
                locale: draft.locale
            )
        }

        var results: [CloudDeviceInfo] = []
        var current: Draft?
        let lines = text.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)

        for line in lines {
            let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed.hasPrefix("== ") && trimmed.hasSuffix(" ==") {
                if let device = finish(current), !results.contains(where: { $0.id == device.id }) {
                    results.append(device)
                }
                let body = String(trimmed.dropFirst(3).dropLast(3))
                if let separator = body.lastIndex(of: "(") {
                    let name = body[..<separator].trimmingCharacters(in: .whitespaces)
                    let description = body[body.index(after: separator)..<body.index(before: body.endIndex)]
                    current = Draft(name: String(name), description: String(description))
                } else {
                    current = Draft(name: body)
                }
                continue
            }

            guard current != nil else { continue }
            if let value = value(after: "Model:", in: trimmed) { current?.model = value }
            if let value = value(after: "Token:", in: trimmed) { current?.token = value }
            if let value = value(after: "IP:", in: trimmed) {
                current?.ip = value.split(separator: " ").first.map(String.init) ?? value
            }
            if let value = value(after: "DID:", in: trimmed) { current?.id = value }
            if let value = value(after: "Locale:", in: trimmed) { current?.locale = value }
        }

        if let device = finish(current), !results.contains(where: { $0.id == device.id }) {
            results.append(device)
        }
        return results
    }

    private func value(after label: String, in line: String) -> String? {
        guard line.hasPrefix(label) else { return nil }
        return String(line.dropFirst(label.count)).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func parseStatus(_ text: String, powerKeys: [String]) -> DeviceStatus {
        MiioStatusParser.parse(text, powerKeys: powerKeys)
    }

    private func jsonObject(from text: String) -> Any? {
        var candidates = [text]
        if let start = text.firstIndex(of: "["),
           let end = text.lastIndex(of: "]"),
           start <= end {
            candidates.append(String(text[start...end]))
        }
        if let start = text.firstIndex(of: "{"),
           let end = text.lastIndex(of: "}"),
           start <= end {
            candidates.append(String(text[start...end]))
        }
        for candidate in candidates {
            guard let data = candidate.data(using: .utf8),
                  let object = try? JSONSerialization.jsonObject(with: data) else {
                continue
            }
            return object
        }
        return nil
    }

    private func numberValue(_ value: Any?) -> Int? {
        if let number = value as? NSNumber { return number.intValue }
        if let text = value as? String { return Int(text) }
        return nil
    }

    private func jsonDictionary(from text: String) -> [String: Any]? {
        jsonObject(from: text) as? [String: Any]
    }

    private func numberFromJSON(_ text: String) -> Double? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if let value = Double(trimmed) {
            return value
        }
        guard let data = trimmed.data(using: .utf8),
              let object = try? JSONSerialization.jsonObject(with: data) else {
            return nil
        }
        if let number = object as? NSNumber {
            return number.doubleValue
        }
        if let values = object as? [Any], let first = values.first as? NSNumber {
            return first.doubleValue
        }
        if let dictionary = object as? [String: Any] {
            for key in ["volume", "value", "result"] {
                if let number = dictionary[key] as? NSNumber {
                    return number.doubleValue
                }
            }
        }
        return nil
    }
}
