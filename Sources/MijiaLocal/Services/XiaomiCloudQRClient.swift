import CryptoKit
import Darwin
import Foundation

struct CloudQRChallenge {
    let imageData: Data
    let loginURL: URL
    let pollingURL: URL
    let timeout: TimeInterval
}

struct CloudQRSession: Codable, Equatable {
    let userID: String
    let ssecurity: String
    let serviceToken: String

    var isUsable: Bool {
        !userID.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && !ssecurity.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && !serviceToken.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }
}

struct CloudDeviceFetchResult {
    let devices: [CloudDeviceInfo]
    let regionReports: [String]

    var regionSummary: String {
        regionReports.joined(separator: "；")
    }
}

/// Verified MIoT-Spec-V2 contract for lumi.acpartner.mcn02.
/// Keep this map in one place so the UI cannot accidentally send a mode or
/// temperature value to the fan service.
enum MCN02CloudSpec {
    static let model = "lumi.acpartner.mcn02"
    static let power = (siid: 2, piid: 1)
    static let mode = (siid: 2, piid: 2)
    static let targetTemperature = (siid: 2, piid: 3)
    static let fanLevel = (siid: 3, piid: 1)
    static let verticalSwing = (siid: 3, piid: 2)
    static let electricPower = (siid: 5, piid: 1)

    static let modeValues: [String: Int] = [
        "auto": 0,
        "cool": 1,
        "dry": 2,
        "heat": 3,
        "wind": 4
    ]

    static let fanValues: [String: Int] = [
        "auto_fan": 0,
        "small_fan": 1,
        "medium_fan": 2,
        "large_fan": 3
    ]

    static let minimumTemperature = 16.0
    static let maximumTemperature = 30.0

    static let readableProperties = [
        power,
        mode,
        targetTemperature,
        fanLevel,
        verticalSwing,
        electricPower
    ]

    static func normalizeMode(_ value: String) -> String? {
        let normalized = value.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        switch normalized {
        case "auto", "automatic", "自动": return "auto"
        case "cool", "制冷": return "cool"
        case "heat", "制热": return "heat"
        case "dry", "dehumidify", "除湿": return "dry"
        case "fan", "wind", "ventilate", "送风": return "wind"
        default: return modeValues[normalized] == nil ? nil : normalized
        }
    }

    static func normalizeFan(_ value: String) -> String? {
        let normalized = value.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let mapped: String
        switch normalized {
        case "auto", "automatic", "自动": mapped = "auto_fan"
        case "low", "silent", "small", "低": mapped = "small_fan"
        case "medium", "mid", "中": mapped = "medium_fan"
        case "high", "large", "高": mapped = "large_fan"
        default: mapped = normalized
        }
        return fanValues[mapped] == nil ? nil : mapped
    }
}

enum XiaomiCloudQRClientError: LocalizedError {
    case invalidChallenge
    case imageDownloadFailed
    case loginExpired
    case loginCancelled
    case loginRejected
    case cloudSessionInvalid
    case deviceListTimedOut
    case cloudRequestFailed(String)

    var errorDescription: String? {
        switch self {
        case .invalidChallenge:
            return "米家二维码服务返回的数据无法解析，请稍后重试。"
        case .imageDownloadFailed:
            return "米家二维码图片获取失败，请检查网络后重试。"
        case .loginExpired:
            return "二维码已过期或未完成确认，请重新获取二维码。"
        case .loginCancelled:
            return "二维码登录已取消。"
        case .loginRejected:
            return "二维码登录未完成确认，或已被米家云端拒绝。"
        case .cloudSessionInvalid:
            return "米家二维码登录会话已失效或未完成确认，请重新扫码并在米家 App 内点击“确认登录”。"
        case .deviceListTimedOut:
            return "读取米家云端设备列表超时；请检查网络后重试。"
        case .cloudRequestFailed(let message):
            return "米家云端控制失败：\(message)"
        }
    }
}

/// Passwordless Xiaomi cloud login and authenticated MIoT cloud transport.
/// The app deliberately does not use the account session to infer local
/// tokens or to silently fall back to a LAN command path.
final class XiaomiCloudQRClient: @unchecked Sendable {
    private struct HTTPResult {
        let data: Data
        let response: HTTPURLResponse
    }

    private let session: URLSession
    private let cookieStorage: HTTPCookieStorage
    private let userAgent: String
    private let lock = NSLock()
    private var activeTask: URLSessionDataTask?
    private var cancelled = false

    init() {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 20
        configuration.timeoutIntervalForResource = 30
        configuration.httpShouldSetCookies = true
        configuration.httpCookieAcceptPolicy = .always

        let storage = HTTPCookieStorage()
        configuration.httpCookieStorage = storage
        cookieStorage = storage
        let agentID = (0..<13).map { _ in String("ABCDE".randomElement()!) }.joined()
        let randomText = (0..<18).map { _ in String("abcdefghijklmnopqrstuvwxyz".randomElement()!) }.joined()
        userAgent = "\(randomText)-\(agentID) APP/com.xiaomi.mihome APPV/10.5.201"
        session = URLSession(configuration: configuration)
    }

    deinit {
        session.invalidateAndCancel()
    }

    func cancel() {
        lock.lock()
        cancelled = true
        activeTask?.cancel()
        lock.unlock()
    }

    func createChallenge() throws -> CloudQRChallenge {
        var components = URLComponents(string: "https://account.xiaomi.com/longPolling/loginUrl")
        components?.queryItems = [
            URLQueryItem(name: "_qrsize", value: "480"),
            URLQueryItem(name: "qs", value: "?sid=xiaomiio&_json=true"),
            URLQueryItem(name: "callback", value: "https://sts.api.io.mi.com/sts"),
            URLQueryItem(name: "_hasLogo", value: "false"),
            URLQueryItem(name: "sid", value: "xiaomiio"),
            URLQueryItem(name: "serviceParam", value: ""),
            URLQueryItem(name: "_locale", value: "en_GB"),
            URLQueryItem(name: "_dc", value: String(Int(Date().timeIntervalSince1970 * 1000)))
        ]
        guard let url = components?.url else { throw XiaomiCloudQRClientError.invalidChallenge }

        let response = try send(makeRequest(url: url))
        guard response.response.statusCode == 200,
              let payload = jsonObject(from: response.data) as? [String: Any],
              let qrString = payload["qr"] as? String,
              let loginString = payload["loginUrl"] as? String,
              let pollingString = payload["lp"] as? String,
              let qrURL = URL(string: qrString),
              let loginURL = URL(string: loginString),
              let pollingURL = URL(string: pollingString) else {
            throw XiaomiCloudQRClientError.invalidChallenge
        }

        var imageRequest = makeRequest(url: qrURL)
        imageRequest.timeoutInterval = 20
        let imageResponse = try send(imageRequest)
        guard imageResponse.response.statusCode == 200, !imageResponse.data.isEmpty else {
            throw XiaomiCloudQRClientError.imageDownloadFailed
        }

        let timeout = number(from: payload["timeout"]) ?? 300
        return CloudQRChallenge(
            imageData: imageResponse.data,
            loginURL: loginURL,
            pollingURL: pollingURL,
            timeout: timeout
        )
    }

    func waitForApproval(_ challenge: CloudQRChallenge) throws -> CloudQRSession {
        let deadline = Date().addingTimeInterval(challenge.timeout)
        while Date() < deadline {
            if isCancelled { throw XiaomiCloudQRClientError.loginCancelled }

            var request = makeRequest(url: challenge.pollingURL)
            request.timeoutInterval = 12
            do {
                let result = try send(request)
                guard result.response.statusCode == 200 else { continue }
                guard let payload = jsonObject(from: result.data) as? [String: Any] else { continue }

                if let userID = string(from: payload["userId"]),
                   let ssecurity = payload["ssecurity"] as? String,
                   let locationString = payload["location"] as? String,
                   !userID.isEmpty,
                   !ssecurity.isEmpty,
                   let location = URL(string: locationString) {
                    let serviceToken = try fetchServiceToken(at: location)
                    return CloudQRSession(
                        userID: userID,
                        ssecurity: ssecurity,
                        serviceToken: serviceToken
                    )
                }

                // Xiaomi's long-poll endpoint returns several non-zero
                // intermediate states while the QR code is waiting to be
                // scanned or confirmed. Only an explicit textual terminal
                // state should end the polling early; otherwise keep waiting
                // until the challenge expires.
                if isTerminalQRFailure(payload) {
                    throw XiaomiCloudQRClientError.loginRejected
                }
                Thread.sleep(forTimeInterval: 0.25)
            } catch let error as URLError where error.code == .timedOut {
                continue
            } catch let error as URLError where error.code == .cancelled {
                throw XiaomiCloudQRClientError.loginCancelled
            }
        }
        throw XiaomiCloudQRClientError.loginExpired
    }

    func cloudDevices(session cloudSession: CloudQRSession, locale: String) throws -> CloudDeviceFetchResult {
        if cloudBridgeURL() != nil {
            do {
                let bridged = try pythonBridgeDevices(session: cloudSession, locale: locale)
                let allRegionsFailed = !bridged.regionReports.isEmpty
                    && bridged.regionReports.allSatisfy { $0.contains("请求失败") }
                if !allRegionsFailed {
                    return bridged
                }
            } catch {
                if isCancelled { throw error }
                // Keep the native implementation as a fallback if the bundled
                // Python runtime is unavailable on this Mac.
            }
        }

        let regions = locale == "all"
            ? ["cn", "sg", "tw", "de", "us", "ru", "i2"]
            : [locale]
        var homesSeen = Set<String>()
        var devicesByID: [String: CloudDeviceInfo] = [:]
        var regionReports: [String] = []

        for region in regions {
            if isCancelled { throw XiaomiCloudQRClientError.loginCancelled }

            var regionRequestSucceeded = false
            var regionDeviceIDs = Set<String>()
            var needsRicherData = true

            // Older Mi Home accounts expose devices through this endpoint even
            // when the newer home/room endpoints return an empty homelist.
            if let legacyResponse = try? cloudAPI(
                session: cloudSession,
                region: region,
                path: "/home/device_list",
                payload: [
                    "getVirtualModel": true,
                    "getHuamiDevices": 1,
                    "get_split_device": false,
                    "support_smart_home": true
                ]
            ) {
                regionRequestSucceeded = true
                let legacyDevices = legacyDeviceInfo(from: legacyResponse, region: region)
                // Cloud-only mode needs the richer endpoint only when the
                // account response itself is missing model metadata; local IP
                // and token availability are intentionally irrelevant.
                needsRicherData = legacyDevices.isEmpty || legacyDevices.contains {
                    $0.model.isEmpty
                }
                for device in legacyDevices {
                    regionDeviceIDs.insert(device.id)
                    devicesByID[device.id] = mergeCloudDevice(devicesByID[device.id], with: device)
                }
            }

            // Query the newer home/room API as well when the account response
            // is missing model metadata. Some accounts expose a device in
            // both lists, so merging both results keeps the cloud device
            // identity complete without consulting local connectivity.
            if needsRicherData {
                var homes = [HomeReference]()
                if let homeResponse = try? cloudAPI(
                session: cloudSession,
                region: region,
                path: "/v2/homeroom/gethome",
                payload: [
                    "fg": true,
                    "fetch_share": true,
                    "fetch_share_dev": true,
                    "limit": 300,
                    "app_ver": 7
                ]
                ) {
                    regionRequestSucceeded = true
                    homes.append(contentsOf: homeReferences(from: homeResponse, owner: cloudSession.userID))
                }

                if let countResponse = try? cloudAPI(
                session: cloudSession,
                region: region,
                path: "/v2/user/get_device_cnt",
                payload: ["fetch_own": true, "fetch_share": true]
                ) {
                    regionRequestSucceeded = true
                    homes.append(contentsOf: sharedHomeReferences(from: countResponse))
                }

                for home in homes {
                    let key = "\(region)|\(home.owner)|\(home.id)"
                    guard homesSeen.insert(key).inserted else { continue }
                    guard let response = try? cloudAPI(
                    session: cloudSession,
                    region: region,
                    path: "/v2/home/home_device_list",
                    payload: [
                        "home_owner": jsonScalar(home.owner),
                        "home_id": jsonScalar(home.id),
                        "limit": 200,
                        "get_split_device": true,
                        "support_smart_home": true
                    ]
                    ) else { continue }

                    let regionDevices = deviceInfo(from: response, region: region)
                    for device in regionDevices {
                        regionDeviceIDs.insert(device.id)
                        devicesByID[device.id] = mergeCloudDevice(devicesByID[device.id], with: device)
                    }
                }
            }

            if !regionDeviceIDs.isEmpty {
                regionReports.append("\(region): \(regionDeviceIDs.count) 台")
            } else if regionRequestSucceeded {
                regionReports.append("\(region): 0 台")
            } else {
                regionReports.append("\(region): 请求失败")
            }
        }

        return CloudDeviceFetchResult(
            devices: devicesByID.values.sorted { lhs, rhs in
                lhs.name.localizedStandardCompare(rhs.name) == .orderedAscending
            },
            regionReports: regionReports
        )
    }

    /// Reads MIoT properties through the same authenticated cloud session used
    /// to load the account device list. The caller supplies the service and
    /// property instance IDs from the device's MIoT specification.
    func cloudGetProperties(
        session cloudSession: CloudQRSession,
        region: String,
        deviceID: String,
        properties: [(siid: Int, piid: Int)],
        allowPartial: Bool = false
    ) throws -> [[String: Any]] {
        let params: [[String: Any]] = properties.map { property in
            [
                "did": deviceID,
                "siid": property.siid,
                "piid": property.piid
            ]
        }
        let response = try cloudAPI(
            session: cloudSession,
            region: region,
            path: "/v2/miotspec/prop/get",
            payload: [
                "datasource": 1,
                "params": params
            ]
        )
        guard let root = response as? [String: Any],
              let result = root["result"] as? [[String: Any]] else {
            throw XiaomiCloudQRClientError.cloudRequestFailed("返回数据格式无法解析")
        }
        guard !result.isEmpty else {
            throw XiaomiCloudQRClientError.cloudRequestFailed("属性读取没有返回结果")
        }
        let failures = result.filter { row in
            guard let code = number(from: row["code"]) else { return false }
            return Int(code) != 0
        }
        if !failures.isEmpty && !allowPartial {
            let detail = failures.map { row in
                let siid = Int(number(from: row["siid"]) ?? 0)
                let piid = Int(number(from: row["piid"]) ?? 0)
                let code = Int(number(from: row["code"]) ?? -1)
                return String(siid) + "/" + String(piid) + "=" + String(code)
            }.joined(separator: ", ")
            throw XiaomiCloudQRClientError.cloudRequestFailed("属性读取失败：" + detail)
        }
        let successful = result.filter { row in
            guard let code = number(from: row["code"]) else { return true }
            return Int(code) == 0
        }
        if allowPartial && successful.isEmpty {
            let detail = failures.map { row in
                let siid = Int(number(from: row["siid"]) ?? 0)
                let piid = Int(number(from: row["piid"]) ?? 0)
                let code = Int(number(from: row["code"]) ?? -1)
                return String(siid) + "/" + String(piid) + "=" + String(code)
            }.joined(separator: ", ")
            throw XiaomiCloudQRClientError.cloudRequestFailed("属性读取全部失败：" + detail)
        }
        return allowPartial ? successful : result
    }

    /// Reads the properties described by the exact MIoT-Spec-V2 instance for
    /// a model. Optional properties are allowed to fail independently because
    /// some devices publish a property in their spec but do not expose it in
    /// the current cloud firmware.
    func cloudMIoTStatus(
        session cloudSession: CloudQRSession,
        region: String,
        deviceID: String,
        spec: CloudMIoTSpec,
        model: String?
    ) throws -> DeviceStatus {
        guard !spec.readableProperties.isEmpty else {
            throw CloudMIoTSpecError.noReadableProperties(model ?? spec.model)
        }
        let rows = try cloudGetProperties(
            session: cloudSession,
            region: region,
            deviceID: deviceID,
            properties: spec.readableProperties,
            allowPartial: true
        )
        return try CloudMIoTStatusAdapter.makeStatus(spec: spec, rows: rows, model: model)
    }

    /// Minimal cloud status adapter for the user's MCN02 air-conditioner
    /// companion. The property IDs are the MIoT-Spec-V2 IDs published for this
    /// model; the generic spec-driven adapter can replace this in the next
    /// phase once the basic connection path is stable.
    func cloudMCN02Status(
        session cloudSession: CloudQRSession,
        region: String,
        deviceID: String,
        model: String?
    ) throws -> DeviceStatus {
        let rows = try cloudGetProperties(
            session: cloudSession,
            region: region,
            deviceID: deviceID,
            properties: MCN02CloudSpec.readableProperties,
            allowPartial: true
        )

        func value(siid: Int, piid: Int) -> Any? {
            rows.first {
                ($0["siid"] as? NSNumber)?.intValue == siid
                    && ($0["piid"] as? NSNumber)?.intValue == piid
            }?["value"]
        }

        func intValue(_ value: Any?) -> Int? {
            if let number = value as? NSNumber { return number.intValue }
            if let text = value as? String { return Int(text) }
            return nil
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

        let mode = intValue(value(siid: MCN02CloudSpec.mode.siid, piid: MCN02CloudSpec.mode.piid)).flatMap { rawValue in
            MCN02CloudSpec.modeValues.first(where: { $0.value == rawValue })?.key
        }
        let fanSpeed = intValue(value(siid: MCN02CloudSpec.fanLevel.siid, piid: MCN02CloudSpec.fanLevel.piid)).flatMap { rawValue in
            MCN02CloudSpec.fanValues.first(where: { $0.value == rawValue })?.key
        }
        let swing = boolValue(value(siid: 3, piid: 2)).map { $0 ? "on" : "off" }
        let power = boolValue(value(siid: MCN02CloudSpec.power.siid, piid: MCN02CloudSpec.power.piid))
        let temperature = doubleValue(value(siid: MCN02CloudSpec.targetTemperature.siid, piid: MCN02CloudSpec.targetTemperature.piid))
        if let temperature,
           (temperature < MCN02CloudSpec.minimumTemperature || temperature > MCN02CloudSpec.maximumTemperature) {
            throw XiaomiCloudQRClientError.cloudRequestFailed("MCN02 云端状态字段不完整，未更新界面，避免把错误字段当成温度或风速")
        }
        guard power != nil || mode != nil || temperature != nil || fanSpeed != nil || swing != nil else {
            throw XiaomiCloudQRClientError.cloudRequestFailed("MCN02 云端状态没有返回可识别的空调属性")
        }

        let raw: String?
        if let data = try? JSONSerialization.data(withJSONObject: rows),
           let text = String(data: data, encoding: .utf8) {
            raw = text
        } else {
            raw = nil
        }

        return DeviceStatus(
            model: model ?? MCN02CloudSpec.model,
            power: power,
            mode: mode,
            temperature: temperature,
            humidity: nil,
            filterRemaining: nil,
            updatedAt: Date(),
            error: nil,
            raw: raw,
            fanSpeed: fanSpeed,
            swing: swing,
            loadPower: doubleValue(value(siid: 5, piid: 1)),
            connectionFailed: false
        )
    }

    func cloudSetMCN02Power(
        session cloudSession: CloudQRSession,
        region: String,
        deviceID: String,
        on: Bool
    ) throws {
        _ = try cloudSetProperties(
            session: cloudSession,
            region: region,
            deviceID: deviceID,
            values: [
                (
                    siid: MCN02CloudSpec.power.siid,
                    piid: MCN02CloudSpec.power.piid,
                    value: on
                )
            ]
        )
    }

    func cloudSetMCN02Setting(
        session cloudSession: CloudQRSession,
        region: String,
        deviceID: String,
        setting: AirConditionSetting
    ) throws {
        let property: (siid: Int, piid: Int, value: Any)
        switch setting {
        case .mode(let mode):
            guard let normalized = MCN02CloudSpec.normalizeMode(mode),
                  let value = MCN02CloudSpec.modeValues[normalized] else {
                throw XiaomiCloudQRClientError.cloudRequestFailed("空调模式不在 MCN02 的 MIoT 值域内")
            }
            property = (
                siid: MCN02CloudSpec.mode.siid,
                piid: MCN02CloudSpec.mode.piid,
                value: value
            )
        case .temperature(let temperature):
            let value = Double(temperature)
            guard value >= MCN02CloudSpec.minimumTemperature,
                  value <= MCN02CloudSpec.maximumTemperature else {
                throw XiaomiCloudQRClientError.cloudRequestFailed("目标温度必须在 16℃ 到 30℃ 之间")
            }
            property = (
                siid: MCN02CloudSpec.targetTemperature.siid,
                piid: MCN02CloudSpec.targetTemperature.piid,
                value: value
            )
        case .fanSpeed(let fanSpeed):
            guard let normalized = MCN02CloudSpec.normalizeFan(fanSpeed),
                  let value = MCN02CloudSpec.fanValues[normalized] else {
                throw XiaomiCloudQRClientError.cloudRequestFailed("空调风速不在 MCN02 的 MIoT 值域内")
            }
            property = (
                siid: MCN02CloudSpec.fanLevel.siid,
                piid: MCN02CloudSpec.fanLevel.piid,
                value: value
            )
        case .swing(let swing):
            let normalized = swing.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            guard ["on", "off", "0", "1"].contains(normalized) else {
                throw XiaomiCloudQRClientError.cloudRequestFailed("空调摆风值无法映射为布尔值")
            }
            property = (
                siid: MCN02CloudSpec.verticalSwing.siid,
                piid: MCN02CloudSpec.verticalSwing.piid,
                value: normalized == "on" || normalized == "1"
            )
        }

        _ = try cloudSetProperties(
            session: cloudSession,
            region: region,
            deviceID: deviceID,
            values: [property]
        )
    }

    /// Writes one or more MIoT properties through Xiaomi Cloud.
    func cloudSetProperties(
        session cloudSession: CloudQRSession,
        region: String,
        deviceID: String,
        values: [(siid: Int, piid: Int, value: Any)]
    ) throws -> [[String: Any]] {
        let params: [[String: Any]] = values.map { value in
            [
                "did": deviceID,
                "siid": value.siid,
                "piid": value.piid,
                "value": value.value
            ]
        }
        let response = try cloudAPI(
            session: cloudSession,
            region: region,
            path: "/v2/miotspec/prop/set",
            payload: ["params": params]
        )
        guard let root = response as? [String: Any],
              let result = root["result"] as? [[String: Any]] else {
            throw XiaomiCloudQRClientError.cloudRequestFailed("返回数据格式无法解析")
        }
        guard !result.isEmpty else {
            throw XiaomiCloudQRClientError.cloudRequestFailed("属性写入没有返回结果")
        }
        let failures = result.filter { row in
            guard let code = number(from: row["code"]) else { return false }
            return Int(code) != 0
        }
        if !failures.isEmpty {
            let detail = failures
                .map { row in
                    let siid = Int(number(from: row["siid"]) ?? 0)
                    let piid = Int(number(from: row["piid"]) ?? 0)
                    let code = Int(number(from: row["code"]) ?? -1)
                    return "\(siid)/\(piid)=\(code)"
                }
                .joined(separator: ", ")
            throw XiaomiCloudQRClientError.cloudRequestFailed("属性写入失败：\(detail)")
        }

        // Some cloud responses omit the identifiers, so only enforce the
        // correspondence when they are present. This catches a malformed or
        // misrouted response without rejecting a valid compact response.
        let identifiedRows = result.filter { $0["siid"] != nil || $0["piid"] != nil }
        if !identifiedRows.isEmpty {
            for value in values {
                let matched = identifiedRows.contains { row in
                    Int(number(from: row["siid"]) ?? -1) == value.siid
                        && Int(number(from: row["piid"]) ?? -1) == value.piid
                }
                guard matched else {
                    throw XiaomiCloudQRClientError.cloudRequestFailed(
                        "云端写入回执与请求属性不一致：\(value.siid)/\(value.piid)"
                    )
                }
            }
        }
        return result
    }

    /// Executes a MIoT action through Xiaomi Cloud. This is kept separate from
    /// property writes because Xiaomi uses a different request shape.
    func cloudCallAction(
        session cloudSession: CloudQRSession,
        region: String,
        deviceID: String,
        siid: Int,
        aiid: Int,
        input: [Any]
    ) throws -> [String: Any] {
        let response = try cloudAPI(
            session: cloudSession,
            region: region,
            path: "/v2/miotspec/action",
            payload: [
                "params": [
                    "did": deviceID,
                    "siid": siid,
                    "aiid": aiid,
                    "in": input
                ]
            ]
        )
        guard let root = response as? [String: Any],
              let result = root["result"] as? [String: Any] else {
            throw XiaomiCloudQRClientError.cloudRequestFailed("返回数据格式无法解析")
        }
        if let code = number(from: result["code"]), Int(code) != 0 {
            throw XiaomiCloudQRClientError.cloudRequestFailed("动作执行失败，错误码 " + String(Int(code)))
        }
        return result
    }

    private func cloudBridgeURL() -> URL? {
        let candidates = [
            Bundle.main.bundleURL.appendingPathComponent("Contents/Resources/miio-runtime/mihome-cloud-run"),
            URL(fileURLWithPath: "/Applications/MijiaLocal.app/Contents/Resources/miio-runtime/mihome-cloud-run")
        ]
        return candidates.first(where: { FileManager.default.isExecutableFile(atPath: $0.path) })
    }

    private func pythonBridgeDevices(
        session cloudSession: CloudQRSession,
        locale: String
    ) throws -> CloudDeviceFetchResult {
        guard let executable = cloudBridgeURL() else {
            throw XiaomiCloudQRClientError.invalidChallenge
        }
        let inputObject: [String: Any] = [
            "userID": cloudSession.userID,
            "ssecurity": cloudSession.ssecurity,
            "serviceToken": cloudSession.serviceToken,
            "locale": locale
        ]
        let inputData = try JSONSerialization.data(withJSONObject: inputObject)

        let process = Process()
        let inputPipe = Pipe()
        let outputPipe = Pipe()
        let errorPipe = Pipe()
        process.executableURL = executable
        process.standardInput = inputPipe
        process.standardOutput = outputPipe
        process.standardError = errorPipe

        try process.run()
        inputPipe.fileHandleForWriting.write(inputData)
        inputPipe.fileHandleForWriting.closeFile()

        let exited = DispatchSemaphore(value: 0)
        DispatchQueue.global(qos: .utility).async {
            process.waitUntilExit()
            exited.signal()
        }
        guard exited.wait(timeout: .now() + 60) == .success else {
            process.terminate()
            if exited.wait(timeout: .now() + 1) == .timedOut, process.isRunning {
                _ = kill(process.processIdentifier, SIGKILL)
            }
            throw XiaomiCloudQRClientError.deviceListTimedOut
        }

        let output = outputPipe.fileHandleForReading.readDataToEndOfFile()
        _ = errorPipe.fileHandleForReading.readDataToEndOfFile()
        guard process.terminationStatus == 0,
              let object = jsonObject(from: output) as? [String: Any],
              object["ok"] as? Bool == true else {
            throw XiaomiCloudQRClientError.loginRejected
        }

        let devices = (object["devices"] as? [[String: Any]] ?? []).compactMap { device -> CloudDeviceInfo? in
            guard let id = string(from: device["id"]), !id.isEmpty else { return nil }
            return CloudDeviceInfo(
                id: id,
                name: string(from: device["name"]) ?? "米家设备",
                description: string(from: device["description"]) ?? "",
                model: string(from: device["model"]) ?? "",
                ip: string(from: device["ip"]) ?? "",
                token: string(from: device["token"]) ?? "",
                locale: string(from: device["locale"]) ?? locale
            )
        }
        let regions = (object["regions"] as? [String]) ?? []
        return CloudDeviceFetchResult(devices: devices, regionReports: regions)
    }

    private struct HomeReference {
        let id: String
        let owner: String
    }

    private func fetchServiceToken(at location: URL) throws -> String {
        var request = makeRequest(url: location)
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        let result = try send(request)

        if let cookies = cookieStorage.cookies,
           let serviceToken = cookies.first(where: { $0.name == "serviceToken" })?.value,
           !serviceToken.isEmpty {
            return serviceToken
        }

        let headers = result.response.allHeaderFields.reduce(into: [String: String]()) { output, item in
            output[String(describing: item.key)] = String(describing: item.value)
        }
        if let header = headers.first(where: { $0.key.caseInsensitiveCompare("Set-Cookie") == .orderedSame })?.value {
            let cookies = HTTPCookie.cookies(
                withResponseHeaderFields: ["Set-Cookie": header],
                for: location
            )
            if let serviceToken = cookies.first(where: { $0.name == "serviceToken" })?.value,
               !serviceToken.isEmpty {
                return serviceToken
            }
        }

        throw XiaomiCloudQRClientError.loginRejected
    }

    private func homeReferences(from response: Any, owner: String) -> [HomeReference] {
        guard let root = response as? [String: Any],
              let result = root["result"] as? [String: Any],
              let homes = result["homelist"] as? [[String: Any]] else {
            return []
        }
        return homes.compactMap { home in
            guard let id = string(from: home["id"]), !id.isEmpty else { return nil }
            return HomeReference(id: id, owner: owner)
        }
    }

    private func sharedHomeReferences(from response: Any) -> [HomeReference] {
        guard let root = response as? [String: Any],
              let result = root["result"] as? [String: Any],
              let share = result["share"] as? [String: Any],
              let families = share["share_family"] as? [[String: Any]] else {
            return []
        }
        return families.compactMap { family in
            guard let id = string(from: family["home_id"]),
                  let owner = string(from: family["home_owner"]),
                  !id.isEmpty,
                  !owner.isEmpty else { return nil }
            return HomeReference(id: id, owner: owner)
        }
    }

    private func deviceInfo(from response: Any, region: String) -> [CloudDeviceInfo] {
        guard let root = response as? [String: Any],
              let result = root["result"] as? [String: Any],
              let devices = result["device_info"] as? [[String: Any]] else {
            return []
        }

        return devices.compactMap { device in
            guard let did = string(from: device["did"]), !did.isEmpty else { return nil }
            return CloudDeviceInfo(
                id: did,
                name: string(from: device["name"]) ?? "米家设备",
                description: "",
                model: string(from: device["model"]) ?? "",
                ip: string(from: device["localip"]) ?? "",
                token: string(from: device["token"]) ?? "",
                locale: region
            )
        }
    }

    private func legacyDeviceInfo(from response: Any, region: String) -> [CloudDeviceInfo] {
        guard let root = response as? [String: Any],
              let result = root["result"] as? [String: Any],
              let devices = result["list"] as? [[String: Any]] else {
            return []
        }

        return devices.compactMap { device in
            guard let did = string(from: device["did"]), !did.isEmpty else { return nil }
            return CloudDeviceInfo(
                id: did,
                name: string(from: device["name"]) ?? "米家设备",
                description: string(from: device["desc"]) ?? "",
                model: string(from: device["model"]) ?? "",
                ip: string(from: device["localip"]) ?? string(from: device["localIP"]) ?? "",
                token: string(from: device["token"]) ?? "",
                locale: region
            )
        }
    }

    private func mergeCloudDevice(
        _ current: CloudDeviceInfo?,
        with candidate: CloudDeviceInfo
    ) -> CloudDeviceInfo {
        guard let current else { return candidate }

        let token: String
        if MiioToken.isUsable(current.token) {
            token = current.token
        } else if MiioToken.isUsable(candidate.token) {
            token = candidate.token
        } else if !current.token.isEmpty {
            token = current.token
        } else {
            token = candidate.token
        }

        let ip = current.hasLocalIP ? current.ip : candidate.ip
        let name = current.name.isEmpty ? candidate.name : current.name
        let description = current.description.isEmpty ? candidate.description : current.description
        let model = current.model.isEmpty ? candidate.model : current.model
        let locale = current.locale.isEmpty ? candidate.locale : current.locale

        return CloudDeviceInfo(
            id: current.id,
            name: name,
            description: description,
            model: model,
            ip: ip,
            token: token,
            locale: locale
        )
    }

    private func cloudAPI(
        session cloudSession: CloudQRSession,
        region: String,
        path: String,
        payload: [String: Any]
    ) throws -> Any {
        let host = region == "cn" ? "api.io.mi.com" : "\(region).api.io.mi.com"
        let urlString = "https://\(host)/app\(path)"
        guard let url = URL(string: urlString) else { throw XiaomiCloudQRClientError.invalidChallenge }

        if path.hasPrefix("/v2/miotspec/"), cloudBridgeURL() != nil {
            return try pythonBridgeAPI(
                session: cloudSession,
                region: region,
                path: path,
                payload: payload
            )
        }

        guard let jsonData = try? JSONSerialization.data(withJSONObject: payload),
              let json = String(data: jsonData, encoding: .utf8) else {
            throw XiaomiCloudQRClientError.invalidChallenge
        }

        let nonce = makeNonce()
        let signedNonce = makeSignedNonce(nonce: nonce, ssecurity: cloudSession.ssecurity)
        var fields: [(String, String)] = [("data", json)]
        fields.append(("rc4_hash__", makeSignature(url: urlString, method: "POST", signedNonce: signedNonce, fields: fields)))

        let encryptedFields = fields.map { key, value in
            (key, rc4(value: value, key: signedNonce))
        }
        var finalFields = encryptedFields
        finalFields.append((
            "signature",
            makeSignature(url: urlString, method: "POST", signedNonce: signedNonce, fields: encryptedFields)
        ))
        finalFields.append(("ssecurity", cloudSession.ssecurity))
        finalFields.append(("_nonce", nonce))

        var components = URLComponents(url: url, resolvingAgainstBaseURL: false)
        components?.queryItems = finalFields.map { URLQueryItem(name: $0.0, value: $0.1) }
        guard let requestURL = components?.url else { throw XiaomiCloudQRClientError.invalidChallenge }

        do {
            return try sendCloudAPIRequest(
                url: url,
                requestURL: url,
                fields: finalFields,
                signedNonce: signedNonce,
                cloudSession: cloudSession
            )
        } catch {
            return try sendCloudAPIRequest(
                url: url,
                requestURL: requestURL,
                fields: nil,
                signedNonce: signedNonce,
                cloudSession: cloudSession
            )
        }
    }

    private func pythonBridgeAPI(
        session cloudSession: CloudQRSession,
        region: String,
        path: String,
        payload: [String: Any]
    ) throws -> Any {
        guard let executable = cloudBridgeURL() else {
            throw XiaomiCloudQRClientError.cloudRequestFailed("云端桥接组件未找到")
        }

        let inputObject: [String: Any] = [
            "operation": "api",
            "userID": cloudSession.userID,
            "ssecurity": cloudSession.ssecurity,
            "serviceToken": cloudSession.serviceToken,
            "region": region,
            "path": path,
            "payload": payload
        ]
        let inputData = try JSONSerialization.data(withJSONObject: inputObject)

        let process = Process()
        let inputPipe = Pipe()
        let outputPipe = Pipe()
        let errorPipe = Pipe()
        process.executableURL = executable
        process.standardInput = inputPipe
        process.standardOutput = outputPipe
        process.standardError = errorPipe

        try process.run()
        inputPipe.fileHandleForWriting.write(inputData)
        inputPipe.fileHandleForWriting.closeFile()

        let exited = DispatchSemaphore(value: 0)
        DispatchQueue.global(qos: .utility).async {
            process.waitUntilExit()
            exited.signal()
        }
        guard exited.wait(timeout: .now() + 30) == .success else {
            process.terminate()
            if exited.wait(timeout: .now() + 1) == .timedOut, process.isRunning {
                _ = kill(process.processIdentifier, SIGKILL)
            }
            throw XiaomiCloudQRClientError.cloudRequestFailed("云端桥接请求超时")
        }

        let output = outputPipe.fileHandleForReading.readDataToEndOfFile()
        _ = errorPipe.fileHandleForReading.readDataToEndOfFile()
        guard let object = jsonObject(from: output) as? [String: Any] else {
            throw XiaomiCloudQRClientError.cloudRequestFailed("云端桥接返回无法解析")
        }

        guard process.terminationStatus == 0, object["ok"] as? Bool == true else {
            let detail = string(from: object["detail"]) ?? string(from: object["error"])
            if let detail, isSessionFailureMessage(detail) || detail.contains("401") || detail.contains("403") {
                throw XiaomiCloudQRClientError.cloudSessionInvalid
            }
            throw XiaomiCloudQRClientError.cloudRequestFailed(
                detail.map { "云端桥接失败：\($0)" } ?? "云端桥接失败"
            )
        }

        guard let result = object["result"] else {
            throw XiaomiCloudQRClientError.cloudRequestFailed("云端桥接没有返回结果")
        }
        return result
    }

    private func sendCloudAPIRequest(
        url: URL,
        requestURL: URL,
        fields: [(String, String)]?,
        signedNonce: String,
        cloudSession: CloudQRSession
    ) throws -> Any {
        var request = makeRequest(url: requestURL)
        request.httpMethod = "POST"
        request.httpShouldHandleCookies = false
        request.setValue("identity", forHTTPHeaderField: "Accept-Encoding")
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        request.setValue("PROTOCAL-HTTP2", forHTTPHeaderField: "x-xiaomi-protocal-flag-cli")
        request.setValue("ENCRYPT-RC4", forHTTPHeaderField: "MIOT-ENCRYPT-ALGORITHM")
        request.setValue(
            cloudCookieHeader(for: cloudSession),
            forHTTPHeaderField: "Cookie"
        )
        if let fields {
            var form = URLComponents()
            form.queryItems = fields.map { URLQueryItem(name: $0.0, value: $0.1) }
            guard let encodedForm = form.percentEncodedQuery?.data(using: .utf8) else {
                throw XiaomiCloudQRClientError.invalidChallenge
            }
            request.httpBody = encodedForm
        }

        let result = try send(request)
        guard result.response.statusCode == 200 else {
            if result.response.statusCode == 401 || result.response.statusCode == 403 {
                throw XiaomiCloudQRClientError.cloudSessionInvalid
            }
            throw XiaomiCloudQRClientError.cloudRequestFailed(
                "云端 HTTP 状态码 \(result.response.statusCode)"
            )
        }

        guard let encrypted = String(data: result.data, encoding: .utf8),
              let decoded = Data(base64Encoded: encrypted.trimmingCharacters(in: .whitespacesAndNewlines)),
              let plain = rc4(data: decoded, key: signedNonce),
              let object = try? JSONSerialization.jsonObject(with: plain),
              let dictionary = object as? [String: Any] else {
            // A valid MIoT cloud response is RC4 + Base64 encoded. A 200
            // response that cannot be decoded is normally Xiaomi's plain
            // authentication/session error page, not a device-state payload.
            if let message = cloudResponseMessage(from: result.data), !message.isEmpty {
                if isSessionFailureMessage(message) {
                    throw XiaomiCloudQRClientError.cloudSessionInvalid
                }
                throw XiaomiCloudQRClientError.cloudRequestFailed(message)
            }
            throw XiaomiCloudQRClientError.cloudSessionInvalid
        }
        if let code = number(from: dictionary["code"]), code != 0 {
            let message = cloudResponseMessage(from: dictionary)
            if let message, isSessionFailureMessage(message) {
                throw XiaomiCloudQRClientError.cloudSessionInvalid
            }
            let suffix = message.map { "：\($0)" } ?? ""
            throw XiaomiCloudQRClientError.cloudRequestFailed(
                "云端返回错误码 " + String(Int(code)) + suffix
            )
        }
        return object
    }

    private func cloudCookieHeader(for cloudSession: CloudQRSession) -> String {
        let now = Date()
        let timeZone = TimeZone.current
        let offset = timeZone.secondsFromGMT(for: now)
        let sign = offset >= 0 ? "+" : "-"
        let absoluteOffset = abs(offset)
        let hours = absoluteOffset / 3600
        let minutes = (absoluteOffset % 3600) / 60
        let timezone = String(format: "GMT%@%02d:%02d", sign, hours, minutes)
        let daylightOffset = Int(timeZone.daylightSavingTimeOffset(for: now) * 1000)
        let isDaylight = daylightOffset == 0 ? 0 : 1

        return "userId=\(cloudSession.userID); yetAnotherServiceToken=\(cloudSession.serviceToken); serviceToken=\(cloudSession.serviceToken); locale=en_GB; timezone=\(timezone); is_daylight=\(isDaylight); dst_offset=\(daylightOffset); channel=MI_APP_STORE"
    }

    private func send(_ request: URLRequest) throws -> HTTPResult {
        if isCancelled { throw URLError(.cancelled) }

        var responseData: Data?
        var responseObject: HTTPURLResponse?
        var responseError: Error?
        let semaphore = DispatchSemaphore(value: 0)
        let task = session.dataTask(with: request) { data, response, error in
            responseData = data
            responseObject = response as? HTTPURLResponse
            responseError = error
            semaphore.signal()
        }

        lock.lock()
        activeTask = task
        lock.unlock()
        task.resume()
        semaphore.wait()

        lock.lock()
        activeTask = nil
        let wasCancelled = cancelled
        lock.unlock()

        if wasCancelled { throw URLError(.cancelled) }
        if let responseError { throw responseError }
        guard let responseObject, let responseData else {
            throw URLError(.badServerResponse)
        }
        return HTTPResult(data: responseData, response: responseObject)
    }

    private func makeRequest(url: URL) -> URLRequest {
        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.setValue(userAgent, forHTTPHeaderField: "User-Agent")
        request.timeoutInterval = 20
        return request
    }

    private var isCancelled: Bool {
        lock.lock()
        defer { lock.unlock() }
        return cancelled
    }

    private func jsonObject(from data: Data) -> Any? {
        guard var text = String(data: data, encoding: .utf8) else { return nil }
        if let range = text.range(of: "&&&START&&&") {
            text.removeSubrange(text.startIndex..<range.upperBound)
        }
        guard let jsonData = text.data(using: .utf8) else { return nil }
        return try? JSONSerialization.jsonObject(with: jsonData)
    }

    private func string(from value: Any?) -> String? {
        if let value = value as? String { return value }
        if let value = value as? NSNumber { return value.stringValue }
        return nil
    }

    private func number(from value: Any?) -> TimeInterval? {
        if let value = value as? NSNumber { return value.doubleValue }
        if let value = value as? String { return Double(value) }
        return nil
    }

    private func isTerminalQRFailure(_ payload: [String: Any]) -> Bool {
        let fields = ["message", "msg", "description", "error", "status"]
        let text = fields
            .compactMap { string(from: payload[$0]) }
            .joined(separator: " ")
            .lowercased()
        guard !text.isEmpty else { return false }

        let terminalMarkers = [
            "expired", "expire", "rejected", "reject", "denied", "cancelled", "canceled",
            "过期", "失效", "拒绝", "取消"
        ]
        return terminalMarkers.contains(where: text.contains)
    }

    private func cloudResponseMessage(from value: Any) -> String? {
        guard let dictionary = value as? [String: Any] else { return nil }
        for key in ["message", "msg", "description", "error"] {
            if let message = string(from: dictionary[key]), !message.isEmpty {
                return message
            }
        }
        return nil
    }

    private func isSessionFailureMessage(_ message: String) -> Bool {
        let normalized = message.lowercased()
        let markers = [
            "二维码", "未确认", "登录", "会话", "service token", "servicetoken",
            "unauthorized", "authentication", "not logged", "session expired", "login"
        ]
        return markers.contains(where: normalized.contains)
    }

    private func jsonScalar(_ value: String) -> Any {
        if let integer = Int(value) { return integer }
        return value
    }

    private func makeNonce() -> String {
        var bytes = (0..<8).map { _ in UInt8.random(in: 0...255) }
        let minute = UInt32(Date().timeIntervalSince1970 * 1000 / 60000)
        bytes.append(UInt8((minute >> 24) & 0xff))
        bytes.append(UInt8((minute >> 16) & 0xff))
        bytes.append(UInt8((minute >> 8) & 0xff))
        bytes.append(UInt8(minute & 0xff))
        return Data(bytes).base64EncodedString()
    }

    private func makeSignedNonce(nonce: String, ssecurity: String) -> String {
        guard let nonceData = Data(base64Encoded: nonce),
              let securityData = Data(base64Encoded: ssecurity) else { return "" }
        let digest = SHA256.hash(data: securityData + nonceData)
        return Data(digest).base64EncodedString()
    }

    private func makeSignature(
        url: String,
        method: String,
        signedNonce: String,
        fields: [(String, String)]
    ) -> String {
        guard let comRange = url.range(of: "com") else { return "" }
        var path = String(url[comRange.upperBound...])
        path = path.replacingOccurrences(of: "/app/", with: "/")
        var components = [method.uppercased(), path]
        components.append(contentsOf: fields.map { "\($0.0)=\($0.1)" })
        components.append(signedNonce)
        let signature = components.joined(separator: "&")
        let digest = Insecure.SHA1.hash(data: Data(signature.utf8))
        return Data(digest).base64EncodedString()
    }

    private func rc4(value: String, key: String) -> String {
        guard let data = value.data(using: .utf8),
              let keyData = Data(base64Encoded: key),
              !keyData.isEmpty else { return "" }
        let encrypted = rc4(data: data, key: keyData)
        return encrypted.base64EncodedString()
    }

    private func rc4(data: Data, key: String) -> Data? {
        guard let keyData = Data(base64Encoded: key) else { return nil }
        return rc4(data: data, key: keyData)
    }

    private func rc4(data: Data, key: Data) -> Data {
        let keyBytes = [UInt8](key)
        guard !keyBytes.isEmpty else { return data }
        let input = [UInt8](data)
        var state = Array(0...255).map(UInt8.init)
        var j = 0
        for index in 0..<256 {
            j = (j + Int(state[index]) + Int(keyBytes[index % keyBytes.count])) & 0xff
            state.swapAt(index, j)
        }

        var i = 0
        j = 0
        var output = [UInt8]()
        output.reserveCapacity(input.count)
        // Xiaomi's RC4 transport discards the first 1024 bytes of the keystream.
        for index in 0..<(input.count + 1024) {
            i = (i + 1) & 0xff
            j = (j + Int(state[i])) & 0xff
            state.swapAt(i, j)
            let keyByte = state[(Int(state[i]) + Int(state[j])) & 0xff]
            if index >= 1024 {
                output.append(input[index - 1024] ^ keyByte)
            }
        }
        return Data(output)
    }
}
