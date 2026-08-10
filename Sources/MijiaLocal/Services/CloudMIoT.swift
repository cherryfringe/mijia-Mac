import Foundation

/// A JSON scalar that can safely be passed to the MIoT cloud property API.
/// Keeping the scalar typed prevents a UI string such as "24" from being
/// accidentally sent to a boolean or value-list property.
enum CloudMIoTScalar: Hashable {
    case bool(Bool)
    case int(Int)
    case double(Double)
    case string(String)

    var jsonValue: Any {
        switch self {
        case .bool(let value): return value
        case .int(let value): return value
        case .double(let value): return value
        case .string(let value): return value
        }
    }

    var numberValue: Double? {
        switch self {
        case .int(let value): return Double(value)
        case .double(let value): return value
        default: return nil
        }
    }

    static func fromJSON(_ value: Any?) -> CloudMIoTScalar? {
        if let value = value as? NSNumber {
            let objcType = String(cString: value.objCType)
            if objcType == "c" || objcType == "B" {
                return .bool(value.boolValue)
            }
            let number = value.doubleValue
            return number.rounded() == number ? .int(value.intValue) : .double(number)
        }
        if let value = value as? Bool {
            return .bool(value)
        }
        if let value = value as? String {
            return .string(value)
        }
        return nil
    }

    func numericallyEquals(_ other: CloudMIoTScalar) -> Bool {
        guard let lhs = numberValue, let rhs = other.numberValue else { return self == other }
        return abs(lhs - rhs) < 0.000001
    }
}

struct CloudMIoTValueOption: Hashable {
    let value: CloudMIoTScalar
    let description: String
}

struct CloudMIoTValueRange: Hashable {
    let minimum: Double
    let maximum: Double
    let step: Double
}

struct CloudMIoTProperty: Hashable {
    let siid: Int
    let piid: Int
    let name: String
    let format: String
    let access: Set<String>
    let valueList: [CloudMIoTValueOption]
    let valueRange: CloudMIoTValueRange?

    var normalizedName: String {
        name.lowercased().replacingOccurrences(of: "_", with: "-")
    }

    var isReadable: Bool {
        access.contains("read") || access.contains("notify")
    }

    var isWritable: Bool {
        access.contains("write")
    }
}

struct CloudMIoTAction: Hashable {
    let siid: Int
    let aiid: Int
    let name: String
    let inputCount: Int

    var normalizedName: String {
        name.lowercased().replacingOccurrences(of: "_", with: "-")
    }
}

struct CloudMIoTService: Hashable {
    let siid: Int
    let name: String
    let properties: [CloudMIoTProperty]
    let actions: [CloudMIoTAction]
}

struct AirConditionOption: Identifiable, Hashable {
    let id: String
    let title: String
}

enum CloudMIoTSpecError: LocalizedError, Equatable {
    case missingModel
    case notFound(String)
    case invalidResponse
    case noReadableProperties(String)
    case unsupportedControl(String)
    case invalidValue(String)

    var errorDescription: String? {
        switch self {
        case .missingModel:
            return "云端没有返回设备型号，无法读取该设备的 MIoT 实例。"
        case .notFound(let model):
            return "型号 " + model + " 没有找到公开的 MIoT 实例，未发送猜测命令。"
        case .invalidResponse:
            return "MIoT 实例服务返回的数据无法解析。"
        case .noReadableProperties(let model):
            return "型号 " + model + " 没有可读取的云端属性。"
        case .unsupportedControl(let control):
            return "该型号没有可写入的 MIoT 控制项：" + control + "。"
        case .invalidValue(let message):
            return message
        }
    }
}

struct CloudMIoTSpec: Hashable {
    let urn: String
    let model: String
    let deviceType: String
    let services: [CloudMIoTService]

    var allProperties: [CloudMIoTProperty] {
        services.flatMap(\.properties)
    }

    var allActions: [CloudMIoTAction] {
        services.flatMap(\.actions)
    }

    func property(named names: [String], writable: Bool = false) -> CloudMIoTProperty? {
        property(forNames: names, capability: nil, writable: writable)
    }

    func property(for capability: DeviceCapability, writable: Bool = false) -> CloudMIoTProperty? {
        let names: [String]
        switch capability {
        case .power:
            names = ["on"]
        case .mode:
            names = ["mode"]
        case .targetTemperature:
            names = ["target-temperature", "temperature"]
        case .fanSpeed:
            names = ["fan-level", "fan-speed", "speed"]
        case .swing:
            names = ["vertical-swing", "swing"]
        case .brightness:
            names = ["brightness"]
        case .colorTemperature:
            names = ["color-temperature", "color-temp"]
        case .color:
            names = ["color"]
        case .scene:
            names = ["scene", "scene-id", "scene-mode"]
        case .volume:
            names = ["volume"]
        case .playback:
            names = ["playing-state", "playback-state"]
        case .track:
            return nil
        case .ambientLight:
            names = ["ambient-light", "ambient-light-on", "ambient-light-state"]
        case .eyeCare:
            names = ["eye-care-mode", "eye-care"]
        case .motionDetection:
            names = ["motion-detection", "motion"]
        case .childLock:
            names = ["child-lock"]
        case .smartNightLight:
            names = ["night-light", "smart-night-light"]
        case .automaticColorTemperature:
            names = ["automatic-color-temperature", "auto-color-temperature"]
        }
        return property(forNames: names, capability: capability, writable: writable)
    }

    /// Selects a property only after considering both its exact instance name
    /// and the service that owns it. MIoT devices frequently publish generic
    /// properties such as `temperature` or `speed` for unrelated sensors; a
    /// first-match lookup can therefore send an air-conditioner command to the
    /// wrong service.
    private func property(
        forNames names: [String],
        capability: DeviceCapability?,
        writable: Bool
    ) -> CloudMIoTProperty? {
        let orderedNames = names.map(normalizeInstanceName)
        for name in orderedNames {
            let candidates = services.flatMap { service in
                service.properties.compactMap { property -> (property: CloudMIoTProperty, serviceName: String)? in
                    guard property.normalizedName == name else { return nil }
                    let available = writable
                        ? property.isWritable && property.isReadable
                        : property.isReadable
                    guard available else { return nil }
                    return (property, service.name)
                }
            }
            guard !candidates.isEmpty else { continue }

            let ranked = candidates.sorted {
                serviceRank($0.serviceName, for: capability) < serviceRank($1.serviceName, for: capability)
            }
            guard let first = ranked.first else { continue }
            let bestRank = serviceRank(first.serviceName, for: capability)
            let best = ranked.filter { serviceRank($0.serviceName, for: capability) == bestRank }
            // If two equally suitable services expose the same property, do
            // not guess. The UI will report the control as unsupported.
            guard best.count == 1 else { continue }
            return first.property
        }
        return nil
    }

    private var isAirConditionerSpec: Bool {
        let type = deviceType.lowercased()
        return type.contains("air-conditioner")
            || type.contains("climate")
            || services.contains { service in
                let name = service.name.lowercased()
                return name.contains("air-conditioner") || name.contains("climate")
            }
    }

    private func serviceRank(_ serviceName: String, for capability: DeviceCapability?) -> Int {
        let normalized = serviceName.lowercased().replacingOccurrences(of: "_", with: "-")
        let isClimate = normalized.contains("air-conditioner") || normalized.contains("climate")
        let isFan = normalized.contains("fan-control") || normalized == "fan"
        let isLight = normalized.contains("light") || normalized.contains("lamp")
        let isPower = normalized.contains("power-consumption") || normalized.contains("electricity")

        if isAirConditionerSpec {
            switch capability {
            case .fanSpeed, .swing:
                if isFan { return 0 }
                if isClimate { return 1 }
            case .mode, .targetTemperature, .power:
                if isClimate { return 0 }
                if isFan { return 2 }
            default:
                break
            }
        }

        switch capability {
        case .brightness, .colorTemperature, .color, .scene,
             .ambientLight, .eyeCare, .motionDetection, .childLock,
             .smartNightLight, .automaticColorTemperature:
            if isLight { return 0 }
        case .volume, .playback:
            if normalized.contains("speaker") || normalized.contains("audio") { return 0 }
        default:
            break
        }

        if capability == nil && isPower { return 0 }
        return 10
    }

    func action(named names: [String]) -> CloudMIoTAction? {
        let normalizedNames = Set(names.map(normalizeInstanceName))
        return allActions.first { normalizedNames.contains($0.normalizedName) }
    }

    var capabilities: Set<DeviceCapability> {
        var result = Set<DeviceCapability>()
        let writableCapabilities: [DeviceCapability] = [
            .power, .mode, .targetTemperature, .fanSpeed, .swing,
            .brightness, .colorTemperature, .color, .scene, .volume,
            .ambientLight, .eyeCare, .motionDetection, .childLock,
            .smartNightLight, .automaticColorTemperature
        ]
        for capability in writableCapabilities where property(for: capability, writable: true) != nil {
            result.insert(capability)
        }

        if property(for: .playback) != nil
            || action(named: ["play", "pause"]) != nil {
            result.insert(.playback)
        }
        if action(named: ["next", "previous"]) != nil {
            result.insert(.track)
        }
        return result
    }

    var readableProperties: [(siid: Int, piid: Int)] {
        let readableCapabilities: [DeviceCapability] = [
            .power, .mode, .targetTemperature, .fanSpeed, .swing,
            .brightness, .colorTemperature, .color, .scene, .volume,
            .playback, .ambientLight, .eyeCare, .motionDetection, .childLock,
            .smartNightLight, .automaticColorTemperature
        ]
        var result: [(siid: Int, piid: Int)] = []
        var seen = Set<String>()

        func append(_ property: CloudMIoTProperty?) {
            guard let property else { return }
            let key = "\(property.siid)/\(property.piid)"
            guard seen.insert(key).inserted else { return }
            result.append((siid: property.siid, piid: property.piid))
        }

        for capability in readableCapabilities {
            append(property(for: capability))
        }
        append(property(named: ["electric-power", "power-consumption"]))
        append(property(named: ["relative-humidity", "humidity"]))
        append(property(named: ["battery-level", "battery"]))
        return result
    }

    var airConditionModeOptions: [AirConditionOption] {
        guard let property = property(for: .mode) else { return [] }
        var seen = Set<String>()
        return property.valueList.compactMap { option in
            guard let mode = Self.canonicalModeDescription(option.description), seen.insert(mode).inserted else {
                return nil
            }
            return AirConditionOption(id: mode, title: Self.modeTitle(mode))
        }
    }

    var airConditionFanOptions: [AirConditionOption] {
        guard let property = property(for: .fanSpeed) else { return [] }
        var seen = Set<String>()
        return property.valueList.compactMap { option in
            guard let fan = Self.canonicalFanDescription(option.description), seen.insert(fan).inserted else {
                return nil
            }
            return AirConditionOption(id: fan, title: Self.fanTitle(fan))
        }
    }

    func value(for setting: AirConditionSetting) throws -> (property: CloudMIoTProperty, value: CloudMIoTScalar) {
        switch setting {
        case .mode(let mode):
            guard let property = property(for: .mode, writable: true) else {
                throw CloudMIoTSpecError.unsupportedControl("空调模式")
            }
            guard let normalized = Self.canonicalMode(mode),
                  let option = property.valueList.first(where: {
                Self.canonicalModeDescription($0.description) == normalized
            }) else {
                throw CloudMIoTSpecError.invalidValue("该型号的 MIoT 模式值域中没有“" + mode + "”")
            }
            return (property, option.value)

        case .temperature(let temperature):
            guard let property = property(for: .targetTemperature, writable: true) else {
                throw CloudMIoTSpecError.unsupportedControl("空调目标温度")
            }
            let value: CloudMIoTScalar = property.format.lowercased() == "float"
                || property.format.lowercased() == "double"
                ? .double(Double(temperature))
                : .int(temperature)
            try validate(value, for: property)
            return (property, value)

        case .fanSpeed(let fanSpeed):
            guard let property = property(for: .fanSpeed, writable: true) else {
                throw CloudMIoTSpecError.unsupportedControl("空调风速")
            }
            guard let normalized = Self.canonicalFan(fanSpeed),
                  let option = property.valueList.first(where: {
                Self.canonicalFanDescription($0.description) == normalized
            }) else {
                throw CloudMIoTSpecError.invalidValue("该型号的 MIoT 风速值域中没有“" + fanSpeed + "”")
            }
            return (property, option.value)

        case .swing(let swing):
            guard let property = property(for: .swing, writable: true) else {
                throw CloudMIoTSpecError.unsupportedControl("空调摆风")
            }
            let normalized = swing.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            guard ["on", "off", "1", "0", "true", "false", "开启", "关闭"].contains(normalized) else {
                throw CloudMIoTSpecError.invalidValue("空调摆风值无法映射为开关")
            }
            let enabled = ["on", "1", "true", "开启"].contains(normalized)
            let value: CloudMIoTScalar
            switch property.format.lowercased() {
            case "bool":
                value = .bool(enabled)
            case "string":
                if let option = property.valueList.first(where: {
                    Self.canonicalSwingDescription($0.description) == enabled
                }) {
                    value = option.value
                } else {
                    value = .string(enabled ? "on" : "off")
                }
            default:
                if let option = property.valueList.first(where: {
                    Self.canonicalSwingDescription($0.description) == enabled
                }) {
                    value = option.value
                } else {
                    value = .int(enabled ? 1 : 0)
                }
            }
            try validate(value, for: property)
            return (property, value)
        }
    }

    func booleanValue(_ enabled: Bool, for property: CloudMIoTProperty) throws -> CloudMIoTScalar {
        if let option = property.valueList.first(where: { option in
            if case .bool(let value) = option.value {
                return value == enabled
            }
            return Self.canonicalSwingDescription(option.description) == enabled
        }) {
            try validate(option.value, for: property)
            return option.value
        }

        let value: CloudMIoTScalar
        switch property.format.lowercased() {
        case "bool":
            value = .bool(enabled)
        case "string":
            value = .string(enabled ? "on" : "off")
        default:
            value = .int(enabled ? 1 : 0)
        }
        try validate(value, for: property)
        return value
    }

    func validate(_ value: CloudMIoTScalar, for property: CloudMIoTProperty) throws {
        let format = property.format.lowercased()
        switch format {
        case "bool":
            guard case .bool = value else {
                throw CloudMIoTSpecError.invalidValue(property.name + " 需要布尔值，未发送命令")
            }
        case "string":
            guard case .string = value else {
                throw CloudMIoTSpecError.invalidValue(property.name + " 需要字符串，未发送命令")
            }
        default:
            guard value.numberValue != nil else {
                throw CloudMIoTSpecError.invalidValue(property.name + " 需要数值，未发送命令")
            }
        }

        if !property.valueList.isEmpty,
           !property.valueList.contains(where: { $0.value.numericallyEquals(value) }) {
            throw CloudMIoTSpecError.invalidValue(property.name + " 的值不在该型号公开的 MIoT 值域内，未发送命令")
        }

        if let range = property.valueRange, let number = value.numberValue {
            guard number >= range.minimum, number <= range.maximum else {
                throw CloudMIoTSpecError.invalidValue(
                    property.name + " 必须在 " + String(range.minimum) + " 到 " + String(range.maximum) + " 范围内，未发送命令"
                )
            }
            if range.step > 0 {
                let steps = (number - range.minimum) / range.step
                guard abs(steps.rounded() - steps) < 0.000001 else {
                    throw CloudMIoTSpecError.invalidValue(
                        property.name + " 不符合该型号的步进值，未发送命令"
                    )
                }
            }
        }
    }

    private func normalizeInstanceName(_ value: String) -> String {
        value.lowercased().replacingOccurrences(of: "_", with: "-")
    }

    static func canonicalMode(_ value: String) -> String? {
        switch value.lowercased().trimmingCharacters(in: .whitespacesAndNewlines) {
        case "auto", "automatic", "自动": return "auto"
        case "cool", "制冷": return "cool"
        case "heat", "制热": return "heat"
        case "dry", "dehumidify", "除湿": return "dry"
        case "fan", "wind", "ventilate", "送风": return "fan"
        default: return nil
        }
    }

    static func canonicalModeDescription(_ value: String) -> String? {
        let normalized = value.lowercased()
        if normalized.contains("auto") || normalized.contains("automatic") || normalized.contains("自动") { return "auto" }
        if normalized.contains("cool") || normalized.contains("制冷") { return "cool" }
        if normalized.contains("heat") || normalized.contains("制热") { return "heat" }
        if normalized.contains("dry") || normalized.contains("dehumid") || normalized.contains("除湿") { return "dry" }
        if normalized.contains("fan") || normalized.contains("wind") || normalized.contains("送风") { return "fan" }
        return nil
    }

    static func canonicalFan(_ value: String) -> String? {
        switch value.lowercased().trimmingCharacters(in: .whitespacesAndNewlines) {
        case "auto", "automatic", "自动": return "auto"
        case "low", "silent", "small", "低": return "low"
        case "medium", "mid", "中": return "medium"
        case "high", "large", "高": return "high"
        default: return nil
        }
    }

    static func canonicalFanDescription(_ value: String) -> String? {
        let normalized = value.lowercased()
        if normalized.contains("auto") || normalized.contains("automatic") || normalized.contains("自动") { return "auto" }
        if normalized.contains("low") || normalized.contains("small") || normalized.contains("低") { return "low" }
        if normalized.contains("medium") || normalized.contains("mid") || normalized.contains("中") { return "medium" }
        if normalized.contains("high") || normalized.contains("large") || normalized.contains("高") { return "high" }
        return nil
    }

    static func canonicalSwingDescription(_ value: String) -> Bool? {
        let normalized = value.lowercased()
        if normalized.contains("on") || normalized.contains("open") || normalized.contains("enable") || normalized.contains("开启") {
            return true
        }
        if normalized.contains("off") || normalized.contains("close") || normalized.contains("disable") || normalized.contains("关闭") {
            return false
        }
        return nil
    }

    static func modeTitle(_ mode: String) -> String {
        switch mode {
        case "cool": return "制冷"
        case "heat": return "制热"
        case "dry": return "除湿"
        case "fan": return "送风"
        default: return "自动"
        }
    }

    static func fanTitle(_ fan: String) -> String {
        switch fan {
        case "low": return "低"
        case "medium": return "中"
        case "high": return "高"
        default: return "自动"
        }
    }

    static func parse(data: Data) throws -> CloudMIoTSpec {
        guard let root = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let urn = root["type"] as? String,
              let rawServices = root["services"] as? [[String: Any]] else {
            throw CloudMIoTSpecError.invalidResponse
        }

        let services = rawServices.compactMap { rawService -> CloudMIoTService? in
            guard let siid = integer(rawService["iid"]),
                  let type = rawService["type"] as? String else { return nil }
            let serviceName = instanceName(from: type)
            let properties = (rawService["properties"] as? [[String: Any]] ?? []).compactMap { rawProperty -> CloudMIoTProperty? in
                guard let piid = integer(rawProperty["iid"]),
                      let propertyType = rawProperty["type"] as? String else { return nil }
                let valueList = (rawProperty["value-list"] as? [[String: Any]] ?? []).compactMap { item -> CloudMIoTValueOption? in
                    guard let value = CloudMIoTScalar.fromJSON(item["value"]) else { return nil }
                    return CloudMIoTValueOption(
                        value: value,
                        description: item["description"] as? String ?? ""
                    )
                }
                let valueRange: CloudMIoTValueRange?
                if let values = rawProperty["value-range"] as? [Any], values.count >= 3,
                   let minimum = number(values[0]),
                   let maximum = number(values[1]),
                   let step = number(values[2]) {
                    valueRange = CloudMIoTValueRange(minimum: minimum, maximum: maximum, step: step)
                } else {
                    valueRange = nil
                }
                return CloudMIoTProperty(
                    siid: siid,
                    piid: piid,
                    name: instanceName(from: propertyType),
                    format: rawProperty["format"] as? String ?? "string",
                    access: Set((rawProperty["access"] as? [String]) ?? []),
                    valueList: valueList,
                    valueRange: valueRange
                )
            }
            let actions = (rawService["actions"] as? [[String: Any]] ?? []).compactMap { rawAction -> CloudMIoTAction? in
                guard let aiid = integer(rawAction["iid"]),
                      let actionType = rawAction["type"] as? String else { return nil }
                return CloudMIoTAction(
                    siid: siid,
                    aiid: aiid,
                    name: instanceName(from: actionType),
                    inputCount: (rawAction["in"] as? [Any])?.count ?? 0
                )
            }
            return CloudMIoTService(siid: siid, name: serviceName, properties: properties, actions: actions)
        }

        let model = urn.split(separator: ":").dropFirst(5).first.map(String.init) ?? urn
        return CloudMIoTSpec(
            urn: urn,
            model: model,
            deviceType: urn.split(separator: ":").dropFirst(3).first.map(String.init) ?? "",
            services: services
        )
    }

    private static func instanceName(from type: String) -> String {
        let parts = type.split(separator: ":")
        return parts.count > 3 ? String(parts[3]) : type
    }

    private static func integer(_ value: Any?) -> Int? {
        if let value = value as? NSNumber { return value.intValue }
        if let value = value as? String { return Int(value) }
        return nil
    }

    private static func number(_ value: Any?) -> Double? {
        if let value = value as? NSNumber { return value.doubleValue }
        if let value = value as? String { return Double(value) }
        return nil
    }
}

enum CloudMIoTStatusAdapter {
    static func makeStatus(
        spec: CloudMIoTSpec,
        rows: [[String: Any]],
        model: String?
    ) throws -> DeviceStatus {
        func value(for property: CloudMIoTProperty?) -> Any? {
            guard let property else { return nil }
            return rows.first {
                integer($0["siid"]) == property.siid && integer($0["piid"]) == property.piid
            }?["value"]
        }

        // Resolve each property once. Repeating a fuzzy lookup while mapping
        // the returned rows makes it too easy for a status value and a write
        // value to drift onto different same-named services.
        let powerProperty = spec.property(for: .power)
        let modeProperty = spec.property(for: .mode)
        let temperatureProperty = spec.property(for: .targetTemperature)
        let fanProperty = spec.property(for: .fanSpeed)
        let swingProperty = spec.property(for: .swing)
        let brightnessProperty = spec.property(for: .brightness)
        let colorTemperatureProperty = spec.property(for: .colorTemperature)
        let colorProperty = spec.property(for: .color)
        let volumeProperty = spec.property(for: .volume)
        let playbackProperty = spec.property(for: .playback)
        let humidityProperty = spec.property(named: ["relative-humidity", "humidity"])
        let batteryProperty = spec.property(named: ["battery-level", "battery"])

        let power = bool(value(for: powerProperty))
        let mode = token(value(for: modeProperty), property: modeProperty, kind: .mode)
        let temperature = number(value(for: temperatureProperty))
        let fanSpeed = token(value(for: fanProperty), property: fanProperty, kind: .fan)
        let swing = swingValue(value(for: swingProperty), property: swingProperty).map { $0 ? "on" : "off" }
        let brightness = number(value(for: brightnessProperty))
        let colorTemperature = number(value(for: colorTemperatureProperty))
        let rgb = rgbValue(value(for: colorProperty))
        let volume = number(value(for: volumeProperty))
        let playing = playbackValue(value(for: playbackProperty), property: playbackProperty)
        let humidity = number(value(for: humidityProperty))
        let batteryLevel = number(value(for: batteryProperty))
        let loadPower = number(value(for: spec.property(named: ["electric-power", "power-consumption"])))
        let ambientLight = bool(value(for: spec.property(for: .ambientLight)))
        let eyeCare = bool(value(for: spec.property(for: .eyeCare)))
        let motionDetection = bool(value(for: spec.property(for: .motionDetection)))
        let childLock = bool(value(for: spec.property(for: .childLock)))
        let smartNightLight = bool(value(for: spec.property(for: .smartNightLight)))
        let automaticColorTemperature = bool(value(for: spec.property(for: .automaticColorTemperature)))

        guard rows.contains(where: { $0["value"] != nil }) else {
            throw CloudMIoTSpecError.noReadableProperties(model ?? spec.model)
        }

        let raw: String?
        if let data = try? JSONSerialization.data(withJSONObject: rows),
           let text = String(data: data, encoding: .utf8) {
            raw = text
        } else {
            raw = nil
        }

        return DeviceStatus(
            model: model ?? spec.model,
            power: power,
            mode: mode,
            temperature: temperature,
            humidity: humidity,
            filterRemaining: nil,
            updatedAt: Date(),
            error: nil,
            raw: raw,
            fanSpeed: fanSpeed,
            swing: swing,
            loadPower: loadPower,
            brightness: brightness,
            colorTemperature: colorTemperature,
            rgb: rgb,
            volume: volume,
            playing: playing,
            batteryLevel: batteryLevel,
            ambientLight: ambientLight,
            eyeCare: eyeCare,
            motionDetection: motionDetection,
            childLock: childLock,
            smartNightLight: smartNightLight,
            automaticColorTemperature: automaticColorTemperature,
            connectionFailed: false
        )
    }

    private static func integer(_ value: Any?) -> Int? {
        if let value = value as? NSNumber { return value.intValue }
        if let value = value as? String { return Int(value) }
        return nil
    }

    private static func number(_ value: Any?) -> Double? {
        if let value = value as? NSNumber { return value.doubleValue }
        if let value = value as? String { return Double(value) }
        return nil
    }

    private static func bool(_ value: Any?) -> Bool? {
        guard let scalar = CloudMIoTScalar.fromJSON(value) else { return nil }
        switch scalar {
        case .bool(let value): return value
        case .int(let value): return value != 0
        case .double(let value): return value != 0
        case .string(let value):
            switch value.lowercased() {
            case "true", "on", "1": return true
            case "false", "off", "0": return false
            default: return nil
            }
        }
    }

    private static func token(
        _ value: Any?,
        property: CloudMIoTProperty?,
        kind: TokenKind
    ) -> String? {
        guard let value = CloudMIoTScalar.fromJSON(value) else { return nil }
        if let option = property?.valueList.first(where: { $0.value.numericallyEquals(value) }) {
            switch kind {
            case .mode: return CloudMIoTSpec.canonicalModeDescription(option.description)
            case .fan: return CloudMIoTSpec.canonicalFanDescription(option.description)
            }
        }
        if case .string(let text) = value {
            switch kind {
            case .mode: return CloudMIoTSpec.canonicalMode(text)
            case .fan: return CloudMIoTSpec.canonicalFan(text)
            }
        }
        return nil
    }

    private static func swingValue(_ value: Any?, property: CloudMIoTProperty?) -> Bool? {
        guard let scalar = CloudMIoTScalar.fromJSON(value) else { return nil }
        if let option = property?.valueList.first(where: { $0.value.numericallyEquals(scalar) }),
           let enabled = CloudMIoTSpec.canonicalSwingDescription(option.description) {
            return enabled
        }
        return bool(scalar.jsonValue)
    }

    private static func playbackValue(_ value: Any?, property: CloudMIoTProperty?) -> Bool? {
        guard let value = CloudMIoTScalar.fromJSON(value) else { return nil }
        if let option = property?.valueList.first(where: { $0.value.numericallyEquals(value) }) {
            let text = option.description.lowercased()
            if text.contains("playing") || text.contains("play") || text.contains("播放") { return true }
            if text.contains("idle") || text.contains("pause") || text.contains("暂停") { return false }
        }
        if let number = value.numberValue { return number != 0 }
        return bool(value.jsonValue)
    }

    private static func rgbValue(_ value: Any?) -> String? {
        guard let number = number(value) else { return nil }
        let integer = max(0, min(0xFFFFFF, Int(number.rounded())))
        return String(format: "#%06X", integer)
    }

    private enum TokenKind {
        case mode
        case fan
    }
}

/// Public Xiaomi MIoT-Spec-V2 metadata service. It is used only for metadata;
/// device state and commands still go through the authenticated Xiaomi cloud
/// transport in XiaomiCloudQRClient.
final class CloudMIoTSpecClient {
    private let session: URLSession

    init() {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 5
        configuration.timeoutIntervalForResource = 8
        session = URLSession(configuration: configuration)
    }

    func fetch(model: String, profile: DeviceProfile) throws -> CloudMIoTSpec {
        let model = model.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !model.isEmpty else { throw CloudMIoTSpecError.missingModel }

        // Prefer the bundled released catalog. This makes model analysis
        // independent of the public metadata endpoint during login and lets
        // accounts containing previously unseen models use the same generic
        // property/action mapping.
        do {
            if let spec = try MIoTCatalog.shared.spec(for: model) {
                return spec
            }
        } catch {
            // A damaged or outdated catalog must not block the online
            // fallback. The cloud transport still uses the exact parsed URN.
        }

        // Some published MIoT instances contain a product revision suffix
        // after the version (for example :0000C802). The old heuristic only
        // tried the shorter URN and incorrectly reported these models as
        // unsupported. Keep exact model mappings ahead of heuristics so a
        // successful public definition is never hidden behind a false
        // "no MIoT instance" state.
        for urn in Self.knownInstanceURNs(for: model) {
            guard let url = Self.instanceURL(urn: urn),
                  let data = try? request(url: url),
                  let spec = try? CloudMIoTSpec.parse(data: data) else { continue }
            return spec
        }

        for type in Self.candidateTypes(model: model, profile: profile) {
            for product in Self.candidateProducts(model) {
                for version in ["1", "2"] {
                    guard let url = Self.instanceURL(
                        deviceType: type.name,
                        typeCode: type.code,
                        product: product,
                        version: version
                    ) else { continue }
                    guard let data = try? request(url: url),
                          let spec = try? CloudMIoTSpec.parse(data: data) else { continue }
                    return spec
                }
            }
        }

        throw CloudMIoTSpecError.notFound(model)
    }

    static func knownInstanceURNs(for model: String) -> [String] {
        let normalized = model.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return knownInstances[normalized] ?? []
    }

    private static let knownInstances: [String: [String]] = [
        "mijia.light.group3": [
            "urn:miot-spec-v2:device:light:0000A001:mijia-group3:2:0000C802"
        ],
        "miaomiaoce.sensor_ht.t1": [
            "urn:miot-spec-v2:device:temperature-humidity-sensor:0000A00A:miaomiaoce-t1:1"
        ],
        "yeelink.light.mbulb3": [
            "urn:miot-spec-v2:device:light:0000A001:yeelink-mbulb3:1:0000C802"
        ]
    ]

    private func request(url: URL) throws -> Data {
        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.timeoutInterval = 5
        request.setValue("MijiaLocal/1.0", forHTTPHeaderField: "User-Agent")

        var data: Data?
        var response: URLResponse?
        var error: Error?
        let semaphore = DispatchSemaphore(value: 0)
        let task = session.dataTask(with: request) { responseData, urlResponse, requestError in
            data = responseData
            response = urlResponse
            error = requestError
            semaphore.signal()
        }
        task.resume()
        semaphore.wait()

        if let error { throw error }
        guard let httpResponse = response as? HTTPURLResponse,
              httpResponse.statusCode == 200,
              let data,
              !data.isEmpty else {
            throw CloudMIoTSpecError.invalidResponse
        }
        return data
    }

    private static func instanceURL(
        deviceType: String,
        typeCode: String,
        product: String,
        version: String
    ) -> URL? {
        instanceURL(urn: "urn:miot-spec-v2:device:\(deviceType):\(typeCode):\(product):\(version)")
    }

    private static func instanceURL(urn: String) -> URL? {
        var components = URLComponents(string: "https://miot-spec.org/miot-spec-v2/instance")
        components?.queryItems = [
            URLQueryItem(name: "type", value: urn)
        ]
        return components?.url
    }

    private static func candidateProducts(_ model: String) -> [String] {
        let parts = model.lowercased()
            .split(separator: ".")
            .map(String.init)
            .filter { !$0.isEmpty }
        guard !parts.isEmpty else { return [] }

        var candidates: [String] = []
        func append(_ value: String) {
            let normalized = value
                .replacingOccurrences(of: "_", with: "-")
                .replacingOccurrences(of: ".", with: "-")
            if !normalized.isEmpty && !candidates.contains(normalized) {
                candidates.append(normalized)
            }
        }

        if parts.count >= 2 {
            append("\(parts[0])-\(parts.last!)")
            append(parts[0] + "-" + parts.dropFirst().joined(separator: "-"))
            append(parts.dropFirst().joined(separator: "-"))
        }
        append(parts.joined(separator: "-"))
        append(parts.last!)
        return candidates
    }

    private static func candidateTypes(
        model: String,
        profile: DeviceProfile
    ) -> [(name: String, code: String)] {
        let normalized = model.lowercased()
        if normalized.contains("sensor_ht")
            || normalized.contains("sensor-ht")
            || normalized.contains("temperature")
            || normalized.contains("humidity") {
            return [("temperature-humidity-sensor", "0000A00A")]
        }

        switch profile {
        case .airCompanion, .airCompanionV3, .airCompanionMCN02:
            return [("air-conditioner", "0000A004")]
        case .smartPlug, .powerStrip:
            return [("outlet", "0000A002"), ("switch", "0000A003")]
        case .yeelight, .philipsBulb, .philipsWhiteBulb, .philipsMoonlight,
             .philipsCeiling, .philipsEyecare, .philipsRWRead:
            return [("light", "0000A001")]
        case .wifiSpeaker:
            return [("speaker", "0000A015")]
        case .automatic, .genericMiot:
            if normalized.contains("aircondition") || normalized.contains("airc.") {
                return [("air-conditioner", "0000A004")]
            }
            if normalized.contains("speaker") || normalized.contains("soundbox") {
                return [("speaker", "0000A015")]
            }
            if normalized.contains("light") || normalized.contains("lamp") || normalized.contains("bulb") {
                return [("light", "0000A001")]
            }
            if normalized.contains("plug") || normalized.contains("outlet") || normalized.contains("powerstrip") {
                return [("outlet", "0000A002"), ("switch", "0000A003")]
            }
            return [
                ("outlet", "0000A002"),
                ("switch", "0000A003"),
                ("light", "0000A001"),
                ("speaker", "0000A015"),
                ("air-conditioner", "0000A004")
            ]
        }
    }
}
