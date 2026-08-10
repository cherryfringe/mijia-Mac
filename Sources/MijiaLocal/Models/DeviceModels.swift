import Foundation

enum MiioToken {
    static func isUsable(_ value: String) -> Bool {
        let token = value.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard token.count == 32, token.allSatisfy(\.isHexDigit) else { return false }
        // miIO discovery/cloud responses can expose an all-ff/all-00
        // handshake placeholder. It is not a device control token.
        return token != String(repeating: "0", count: 32)
            && token != String(repeating: "f", count: 32)
    }
}

enum DeviceProfile: String, CaseIterable, Identifiable, Hashable {
    case automatic = "automatic"
    case smartPlug = "chuangmiplug"
    case powerStrip = "powerstrip"
    case airCompanionV3 = "airconditioningcompanionv3"
    case airCompanion = "airconditioningcompanion"
    case airCompanionMCN02 = "airconditioningcompanionmcn02"
    case yeelight = "yeelight"
    case philipsBulb = "philipsbulb"
    case philipsWhiteBulb = "philipswhitebulb"
    case philipsMoonlight = "philipsmoonlight"
    case philipsCeiling = "philipsceil"
    case philipsEyecare = "philipseyecare"
    case philipsRWRead = "philipsrwread"
    case wifiSpeaker = "wifispeaker"
    case genericMiot = "miotdevice"

    var id: String { rawValue }

    var cliCommand: String {
        self == .philipsCeiling ? "ceil" : rawValue
    }

    var displayName: String {
        switch self {
        case .automatic:
            return "自动识别（空调插座/空调伴侣）"
        case .smartPlug:
            return "米家智能插座（空调插座）"
        case .powerStrip:
            return "米家智能插线板"
        case .airCompanionV3:
            return "米家空调伴侣 V3（插座电源）"
        case .airCompanion:
            return "米家空调伴侣（红外电源）"
        case .airCompanionMCN02:
            return "米家空调伴侣 MCN02（红外电源）"
        case .yeelight:
            return "Yeelight 灯具"
        case .philipsBulb:
            return "飞利浦彩光/可调色温灯具"
        case .philipsWhiteBulb:
            return "飞利浦白光灯具"
        case .philipsMoonlight:
            return "飞利浦智睿床头灯"
        case .philipsCeiling:
            return "飞利浦吸顶灯"
        case .philipsEyecare:
            return "飞利浦护眼台灯"
        case .philipsRWRead:
            return "飞利浦阅读灯"
        case .wifiSpeaker:
            return "小米 Wi-Fi 音箱"
        case .genericMiot:
            return "通用 MIoT 设备"
        }
    }

    var deviceName: String {
        switch self {
        case .automatic:
            return "米家空调插座"
        case .smartPlug:
            return "米家空调插座"
        case .powerStrip:
            return "米家智能插线板"
        case .airCompanionV3:
            return "米家空调伴侣 V3"
        case .airCompanion:
            return "米家空调伴侣"
        case .airCompanionMCN02:
            return "米家空调伴侣 MCN02"
        case .yeelight:
            return "米家灯具"
        case .philipsBulb:
            return "飞利浦灯具"
        case .philipsWhiteBulb:
            return "飞利浦白光灯"
        case .philipsMoonlight:
            return "飞利浦床头灯"
        case .philipsCeiling:
            return "飞利浦吸顶灯"
        case .philipsEyecare:
            return "飞利浦台灯"
        case .philipsRWRead:
            return "飞利浦阅读灯"
        case .wifiSpeaker:
            return "小爱音箱"
        case .genericMiot:
            return "米家设备"
        }
    }

    var iconName: String { "powerplug.fill" }

    var powerMetricTitle: String {
        switch self {
        case .automatic:
            return "电源"
        case .smartPlug, .airCompanionV3:
            return "插座电源"
        case .powerStrip:
            return "插线板电源"
        case .airCompanion, .airCompanionMCN02:
            return "空调电源"
        case .yeelight:
            return "灯具电源"
        case .philipsBulb, .philipsWhiteBulb, .philipsMoonlight, .philipsCeiling,
             .philipsEyecare, .philipsRWRead:
            return "灯具电源"
        case .wifiSpeaker:
            return "音箱电源"
        case .genericMiot:
            return "电源"
        }
    }

    var powerOnTitle: String {
        switch self {
        case .automatic:
            return "打开设备"
        case .smartPlug, .airCompanionV3:
            return "接通插座"
        case .powerStrip:
            return "接通插线板"
        case .airCompanion, .airCompanionMCN02:
            return "打开空调"
        case .yeelight:
            return "开灯"
        case .philipsBulb, .philipsWhiteBulb, .philipsMoonlight, .philipsCeiling,
             .philipsEyecare, .philipsRWRead:
            return "开灯"
        case .wifiSpeaker:
            return "打开音箱"
        case .genericMiot:
            return "打开设备"
        }
    }

    var powerOffTitle: String {
        switch self {
        case .automatic:
            return "关闭设备"
        case .smartPlug, .airCompanionV3:
            return "断开插座"
        case .powerStrip:
            return "断开插线板"
        case .airCompanion, .airCompanionMCN02:
            return "关闭空调"
        case .yeelight:
            return "关灯"
        case .philipsBulb, .philipsWhiteBulb, .philipsMoonlight, .philipsCeiling,
             .philipsEyecare, .philipsRWRead:
            return "关灯"
        case .wifiSpeaker:
            return "关闭音箱"
        case .genericMiot:
            return "关闭设备"
        }
    }

    var menuBarTitleOn: String {
        switch self {
        case .automatic:
            return "设备已开"
        case .smartPlug, .airCompanionV3:
            return "插座已开"
        case .powerStrip:
            return "插线板已开"
        case .airCompanion, .airCompanionMCN02:
            return "空调已开"
        case .yeelight:
            return "灯已开"
        case .philipsBulb, .philipsWhiteBulb, .philipsMoonlight, .philipsCeiling,
             .philipsEyecare, .philipsRWRead:
            return "灯已开"
        case .wifiSpeaker:
            return "音箱已开"
        case .genericMiot:
            return "设备已开"
        }
    }

    var menuBarTitleOff: String {
        switch self {
        case .automatic:
            return "设备已关"
        case .smartPlug, .airCompanionV3:
            return "插座已关"
        case .powerStrip:
            return "插线板已关"
        case .airCompanion, .airCompanionMCN02:
            return "空调已关"
        case .yeelight:
            return "灯已关"
        case .philipsBulb, .philipsWhiteBulb, .philipsMoonlight, .philipsCeiling,
             .philipsEyecare, .philipsRWRead:
            return "灯已关"
        case .wifiSpeaker:
            return "音箱已关"
        case .genericMiot:
            return "设备已关"
        }
    }

    var hint: String {
        switch self {
        case .automatic:
            return "保存 token 后先读取 miIO.info，再按设备型号选择本地协议。"
        case .smartPlug:
            return "控制插座继电器通断，适合米家智能插座。"
        case .powerStrip:
            return "控制插线板总电源；功率读数会随设备状态显示。"
        case .airCompanionV3:
            return "支持插座电源，以及已读取到空调遥控状态时的模式、温度、风速和摆风。"
        case .airCompanion:
            return "支持空调红外电源、模式、目标温度、风速和摆风。"
        case .airCompanionMCN02:
            return "支持空调电源、模式、目标温度、风速、摆风和当前功率。"
        case .yeelight:
            return "支持开关、亮度、色温和 RGB（设备型号允许时）。"
        case .philipsBulb:
            return "支持开关、亮度、色温和固定场景。"
        case .philipsWhiteBulb:
            return "支持开关和亮度。"
        case .philipsMoonlight:
            return "支持开关、亮度、色温、RGB 和固定场景。"
        case .philipsCeiling:
            return "支持开关、亮度、色温、固定场景和自动色温。"
        case .philipsEyecare:
            return "支持主灯亮度、护眼模式、环境灯、夜灯和固定场景。"
        case .philipsRWRead:
            return "支持亮度、固定场景、人体感应和童锁。"
        case .wifiSpeaker:
            return "支持播放切换、音量和上一首/下一首。"
        case .genericMiot:
            return "按设备的 MIoT 型号读取可用属性；未知属性不会虚构为可控制。"
        }
    }

    var capabilities: Set<DeviceCapability> {
        switch self {
        case .automatic:
            return []
        case .smartPlug:
            return [.power]
        case .powerStrip:
            return [.power]
        case .airCompanionV3, .airCompanion:
            return [.power, .mode, .targetTemperature, .fanSpeed, .swing]
        case .airCompanionMCN02:
            return [.power, .mode, .targetTemperature, .fanSpeed, .swing]
        case .yeelight:
            return [.power, .brightness, .colorTemperature, .color]
        case .philipsBulb:
            return [.power, .brightness, .colorTemperature, .scene]
        case .philipsWhiteBulb:
            return [.power, .brightness]
        case .philipsMoonlight:
            return [.power, .brightness, .colorTemperature, .color, .scene]
        case .philipsCeiling:
            return [.power, .brightness, .colorTemperature, .scene, .automaticColorTemperature]
        case .philipsEyecare:
            return [.power, .brightness, .scene, .ambientLight, .eyeCare, .smartNightLight]
        case .philipsRWRead:
            return [.power, .brightness, .scene, .motionDetection, .childLock]
        case .wifiSpeaker:
            return [.playback, .volume, .track]
        case .genericMiot:
            return []
        }
    }

    static func detect(from model: String?) -> DeviceProfile? {
        guard let model else { return nil }
        let normalized = model.lowercased()

        if normalized.contains("acpartner")
            || normalized.contains("airconditioningcompanion")
            || normalized == "lumi-mcn02" {
            if normalized.contains("v3") {
                return .airCompanionV3
            }
            if normalized.contains("mcn02") || normalized.contains("mcn-02") {
                return .airCompanionMCN02
            }
            return .airCompanion
        }

        if normalized.contains("chuangmi.plug") || normalized.contains("chuangmi-plug") {
            return .smartPlug
        }

        if normalized.contains("powerstrip") || normalized.contains("power-strip") {
            return .powerStrip
        }

        if normalized.contains("yeelink.light") || normalized.contains("yeelight") {
            return .yeelight
        }

        if normalized.contains("philips.light.sread") || normalized.contains("philips-light-sread") {
            return .philipsEyecare
        }

        if normalized.contains("philips.light.rwread") || normalized.contains("philips-light-rwread") {
            return .philipsRWRead
        }

        if normalized.contains("philips.light.moonlight") || normalized.contains("philips-light-moonlight") {
            return .philipsMoonlight
        }

        if normalized.contains("philips.light.ceiling") || normalized.contains("philips.light.zyceiling") {
            return .philipsCeiling
        }

        if normalized.contains("philips.light.hbulb") || normalized.contains("philips-light-hbulb") {
            return .philipsWhiteBulb
        }

        if normalized.contains("philips.light.bulb") || normalized.contains("philips.light.downlight")
            || normalized.contains("philips.light.candle") || normalized.contains("philips-light-bulb") {
            return .philipsBulb
        }

        if normalized.contains("wifispeaker") || normalized.contains("xiaomi.soundbox") {
            return .wifiSpeaker
        }

        if normalized.contains("airconditioner") && !normalized.contains("acpartner") {
            return .genericMiot
        }

        return .genericMiot
    }
}

enum DeviceConnectionRoute: String, Hashable {
    case localMIoT = "本地 MIoT"
    case cloudMIoT = "米家云端"
    case legacyMiio = "本地兼容"
    case unavailable = "未连接"
}

enum DeviceAccountConnectionState: String, Hashable {
    case pending = "待确认"
    case checking = "检查中"
    case online = "在线"
    case unsupported = "无 MIoT 实例"
    case failed = "云端失败"
}

enum DeviceCapability: String, CaseIterable, Hashable {
    case power
    case mode
    case targetTemperature
    case fanSpeed
    case swing
    case brightness
    case colorTemperature
    case color
    case scene
    case volume
    case playback
    case track
    case ambientLight
    case eyeCare
    case motionDetection
    case childLock
    case smartNightLight
    case automaticColorTemperature
}

struct MiioDevice: Identifiable, Hashable {
    let id: String
    var name: String
    var ip: String
    var type: String
    var discoveredType: String?
    var model: String?
    var status: DeviceStatus = .empty
    var accountDeviceID: String? = nil
    var accountDescription: String = ""
    var accountAvailability: String? = nil
    var accountCanImport: Bool = false
    var accountConnectionState: DeviceAccountConnectionState = .pending
    /// Populated from the public MIoT-Spec-V2 instance after a cloud status
    /// read. The static profile is only a fallback before the real model
    /// contract has been loaded.
    var cloudCapabilities: Set<DeviceCapability>? = nil
    var cloudTargetTemperatureRange: CloudMIoTValueRange? = nil
    var cloudColorTemperatureRange: CloudMIoTValueRange? = nil

    var isAccountDevice: Bool { accountDeviceID != nil }

    var hasLocalEndpoint: Bool {
        !ip.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && ip != "0.0.0.0"
    }

    var profile: DeviceProfile {
        get { DeviceProfile(rawValue: type) ?? .smartPlug }
        set {
            type = newValue.rawValue
        }
    }

    var capabilities: Set<DeviceCapability> {
        cloudCapabilities ?? profile.capabilities
    }
}

struct DeviceStatus: Hashable {
    var model: String?
    var power: Bool?
    var mode: String?
    var temperature: Double?
    var humidity: Double?
    var filterRemaining: Int?
    var updatedAt: Date?
    var error: String?
    var raw: String?
    var fanSpeed: String? = nil
    var swing: String? = nil
    var loadPower: Double? = nil
    var brightness: Double? = nil
    var colorTemperature: Double? = nil
    var rgb: String? = nil
    var volume: Double? = nil
    var playing: Bool? = nil
    var trackTitle: String? = nil
    var scene: Int? = nil
    var batteryLevel: Double? = nil
    var ambientLight: Bool? = nil
    var ambientBrightness: Double? = nil
    var eyeCare: Bool? = nil
    var motionDetection: Bool? = nil
    var childLock: Bool? = nil
    var smartNightLight: Bool? = nil
    var automaticColorTemperature: Bool? = nil
    /// For V3, `power` represents the socket while this field represents the
    /// infrared air-conditioner state. Classic V1/V2 uses the same value for
    /// both, so the parser fills it there as well.
    var airConditionPower: Bool? = nil
    var led: Bool? = nil
    /// True only when a local status/identify request failed at the network or
    /// device-protocol level. Missing tokens and unsupported profiles keep this
    /// false so the account row remains available for recovery.
    var connectionFailed: Bool = false

    static let empty = DeviceStatus(
        model: nil,
        power: nil,
        mode: nil,
        temperature: nil,
        humidity: nil,
        filterRemaining: nil,
        updatedAt: nil,
        error: nil,
        raw: nil
    )
}

struct DiscoveredDevice: Hashable {
    let type: String
    let ip: String
}

struct CloudDeviceInfo: Identifiable, Hashable {
    let id: String
    let name: String
    let description: String
    let model: String
    let ip: String
    let token: String
    let locale: String

    var hasLocalToken: Bool {
        MiioToken.isUsable(token)
    }

    var hasLocalIP: Bool {
        !ip.isEmpty && ip != "0.0.0.0"
    }

    var canImportForLocalControl: Bool {
        hasLocalToken && hasLocalIP
    }

    /// A non-empty model is enough to enter the cloud MIoT inspection flow.
    /// The actual writable controls are decided only after the public
    /// MIoT-Spec-V2 instance for this exact model is loaded.
    var supportsCloudControl: Bool {
        !model.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var cloudAvailabilityDescription: String {
        let modelName = model.isEmpty ? "型号未知" : model
        return supportsCloudControl
            ? "已返回云端型号，正在按 MIoT 实例核对 · " + modelName
            : "米家云端已返回，但没有返回设备型号"
    }

    var localAvailabilityDescription: String {
        switch (hasLocalToken, hasLocalIP) {
        case (true, true):
            return "可本地导入 · \(ip)"
        case (false, true):
            return "云端可见，但没有返回本地 token · \(ip)"
        case (true, false):
            return "云端可见，但没有返回当前局域网 IP"
        case (false, false):
            return "云端可见，但没有返回本地 token 或局域网 IP"
        }
    }
}
