import AppKit
import SwiftUI

enum DashboardTheme {
    static let canvas = Color(nsColor: .windowBackgroundColor)
    static let accent = Color(red: 0.17, green: 0.38, blue: 0.96)
    static let accentSoft = Color(red: 0.17, green: 0.38, blue: 0.96).opacity(0.10)
    static let online = Color(red: 0.16, green: 0.72, blue: 0.31)
    static let power = Color(red: 0.98, green: 0.64, blue: 0.10)
    static let panelStroke = Color.primary.opacity(0.08)
}

struct DashboardShell: View {
    @EnvironmentObject private var model: AppModel
    @Binding var selectedID: String?
    @Binding var showSidebar: Bool
    @Binding var showInspector: Bool
    let openCloudLogin: () -> Void
    let openDeviceSettings: () -> Void

    var body: some View {
        HStack(spacing: 0) {
            if showSidebar {
                DashboardSidebar(
                    selectedID: $selectedID,
                    openCloudLogin: openCloudLogin,
                    openDeviceSettings: openDeviceSettings
                )
                Divider()
            }

            DashboardMainColumn(
                selectedID: $selectedID,
                openCloudLogin: openCloudLogin
            )
                .frame(maxWidth: .infinity, maxHeight: .infinity)

            if showInspector {
                Divider()
                DashboardInspector()
                    .frame(width: 292)
            }
        }
        .background(DashboardTheme.canvas)
    }
}

private struct DashboardSidebar: View {
    @EnvironmentObject private var model: AppModel
    @Binding var selectedID: String?
    let openCloudLogin: () -> Void
    let openDeviceSettings: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("账号设备")
                .font(.title3.weight(.semibold))
                .padding(.horizontal, 18)
                .padding(.top, 22)
                .padding(.bottom, 14)

            Button(action: openCloudLogin) {
                HStack(spacing: 12) {
                    Image(systemName: "person.crop.circle.fill")
                        .font(.system(size: 34))
                        .foregroundStyle(.secondary)

                    VStack(alignment: .leading, spacing: 3) {
                        Text(accountTitle)
                            .font(.body)
                            .lineLimit(1)
                        Text(accountSubtitle)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }

                    Spacer(minLength: 4)
                    Image(systemName: "chevron.down")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .padding(.horizontal, 18)
            .padding(.bottom, 17)

            Divider()
                .padding(.horizontal, 18)

            ScrollView(showsIndicators: false) {
                LazyVStack(alignment: .leading, spacing: 8) {
                    if model.visibleDevices.isEmpty {
                        VStack(alignment: .leading, spacing: 6) {
                            Image(systemName: "externaldrive.badge.questionmark")
                                .font(.title2)
                                .foregroundStyle(.secondary)
                            Text(model.devices.isEmpty ? "当前账号没有返回设备" : "当前没有可用设备")
                                .font(.callout)
                            Text("点击上方账号区域重新登录或刷新设备列表。")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        .padding(18)
                    } else {
                        ForEach(model.visibleDevices) { device in
                            DashboardDeviceRow(
                                device: device,
                                isSelected: selectedID == device.id
                            ) {
                                selectedID = device.id
                            }
                        }
                    }
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 14)
            }

            Spacer(minLength: 0)

            Divider()
                .padding(.horizontal, 18)

            Button(action: openDeviceSettings) {
                HStack(spacing: 13) {
                    Image(systemName: "gearshape")
                        .font(.system(size: 20))
                        .foregroundStyle(.secondary)
                        .frame(width: 26)
                    Text("设备设置")
                        .font(.callout)
                    Spacer()
                    Circle()
                        .fill(model.isAccountScoped ? DashboardTheme.online : Color.secondary)
                        .frame(width: 7, height: 7)
                    Text(model.isAccountScoped ? "云端模式" : "未登录")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .padding(.horizontal, 18)
            .padding(.vertical, 18)
        }
        .frame(width: 318)
        .background(.thinMaterial)
    }

    private var accountTitle: String {
        if let summary = model.storedCloudAccountSummary, !summary.isEmpty {
            return summary
        }
        return model.isAccountScoped ? "米家账号已登录" : "尚未登录米家账号"
    }

    private var accountSubtitle: String {
        if model.isAccountScoped {
            return "\(model.visibleDevices.count) 台可用账号设备"
        }
        return "点击登录并读取设备"
    }
}

private struct DashboardDeviceRow: View {
    let device: MiioDevice
    let isSelected: Bool
    let select: () -> Void

    var body: some View {
        Button(action: select) {
            HStack(spacing: 12) {
                DeviceGlyph(device: device, size: 27)
                    .frame(width: 48, height: 48)

                VStack(alignment: .leading, spacing: 4) {
                    Text(device.name)
                        .font(.body.weight(isSelected ? .semibold : .regular))
                        .lineLimit(1)
                    Text("\(modelText) · \(statusText)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }

                Spacer(minLength: 4)

                Circle()
                    .fill(statusColor)
                    .frame(width: 8, height: 8)
            }
            .padding(.horizontal, 13)
            .padding(.vertical, 12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(isSelected ? DashboardTheme.accentSoft : Color.clear)
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(alignment: .leading) {
                if isSelected {
                    RoundedRectangle(cornerRadius: 3, style: .continuous)
                        .fill(DashboardTheme.accent)
                        .frame(width: 4, height: 54)
                        .offset(x: 0)
                }
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(device.name)
        .accessibilityValue(statusText)
    }

    private var modelText: String {
        device.model ?? device.discoveredType ?? "型号未知"
    }

    private var statusText: String {
        if device.isAccountDevice {
            switch device.accountConnectionState {
            case .pending: return "待确认"
            case .checking: return "连接检查中"
            case .online: return "在线"
            case .unsupported: return "无 MIoT 实例"
            case .failed: return "云端失败"
            }
        }
        if device.status.updatedAt != nil,
           device.status.power != nil || device.status.brightness != nil || device.status.volume != nil {
            return "在线"
        }
        if device.status.error != nil {
            return device.isAccountDevice
                ? (device.accountCanImport ? "等待云端状态" : "云端未适配")
                : "等待状态"
        }
        if device.isAccountDevice {
            return device.accountCanImport ? "等待云端状态" : "云端未适配"
        }
        return "等待状态"
    }

    private var statusColor: Color {
        if device.isAccountDevice {
            switch device.accountConnectionState {
            case .online: return DashboardTheme.online
            case .checking: return DashboardTheme.accent
            case .pending, .unsupported, .failed: return .orange
            }
        }
        switch statusText {
        case "在线": return DashboardTheme.online
        default: return .orange
        }
    }
}

private struct DashboardMainColumn: View {
    @EnvironmentObject private var model: AppModel
    @Binding var selectedID: String?
    let openCloudLogin: () -> Void

    private var device: MiioDevice? { model.selectedDevice }

    var body: some View {
        ScrollView(showsIndicators: false) {
            VStack(alignment: .leading, spacing: 18) {
                if let device {
                    DashboardDeviceHeader(device: device)

                    if device.accountConnectionState == .checking {
                        DashboardDeviceChecking()
                    } else if let error = device.status.error {
                        DashboardDeviceError(
                            device: device,
                            message: error,
                            openCloudLogin: openCloudLogin
                        )
                    } else if isAirConditioner(device) {
                        DashboardAirControl(device: device)
                    } else if isLight(device) {
                        DashboardLightControl(device: device)
                    } else if device.profile == .wifiSpeaker
                        || device.capabilities.contains(.volume)
                        || device.capabilities.contains(.playback) {
                        DashboardSpeakerControl(device: device)
                    } else if hasSensorReadings(device) {
                        DashboardSensorStatus(device: device)
                    } else {
                        DashboardGenericControl(device: device)
                    }

                    DashboardCapabilityHint(device: device)

                    if let light = previewLight(for: device) {
                        DashboardLightPreview(light: light, selectedID: $selectedID)
                    }
                } else {
                    DashboardEmptyState()
                }
            }
            .padding(.horizontal, 22)
            .padding(.vertical, 22)
        }
        .background(DashboardTheme.canvas)
    }

    private func isAirConditioner(_ device: MiioDevice) -> Bool {
        [.airCompanion, .airCompanionV3, .airCompanionMCN02].contains(device.profile)
            || (device.capabilities.contains(.mode) && device.capabilities.contains(.targetTemperature))
    }

    private func isLight(_ device: MiioDevice) -> Bool {
        device.capabilities.contains(.brightness)
            || device.capabilities.contains(.colorTemperature)
            || device.capabilities.contains(.color)
            || device.capabilities.contains(.scene)
            || device.capabilities.contains(.ambientLight)
            || device.capabilities.contains(.eyeCare)
            || device.capabilities.contains(.motionDetection)
            || device.capabilities.contains(.childLock)
    }

    private func previewLight(for selectedDevice: MiioDevice) -> MiioDevice? {
        model.visibleDevices.first {
            $0.id != selectedDevice.id && isLight($0)
        }
    }
}

private struct DashboardDeviceHeader: View {
    @EnvironmentObject private var model: AppModel
    let device: MiioDevice

    var body: some View {
        HStack(alignment: .top, spacing: 16) {
            DeviceGlyph(device: device, size: 39)
                .frame(width: 72, height: 60)

            VStack(alignment: .leading, spacing: 5) {
                Text(device.name)
                    .font(.system(size: 28, weight: .semibold, design: .rounded))
                    .lineLimit(1)
                Text(device.model ?? device.status.model ?? device.discoveredType ?? "型号未知")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                HStack(spacing: 7) {
                    Circle()
                        .fill(statusColor)
                        .frame(width: 8, height: 8)
                    Text(statusLabel)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
            }

            Spacer(minLength: 12)

            if device.capabilities.contains(.power) {
                DashboardPowerToggle(
                    isOn: device.status.power == true,
                    enabled: device.status.power != nil && !model.isBusy
                ) {
                    model.togglePower()
                }
                .padding(.top, 8)
            }
        }
    }

    private var isOnline: Bool {
        if device.isAccountDevice {
            return device.accountConnectionState == .online
        }
        return device.status.error == nil
            && (device.status.power != nil || device.status.brightness != nil || device.status.volume != nil)
    }

    private var statusColor: Color {
        if device.isAccountDevice {
            switch device.accountConnectionState {
            case .online: return DashboardTheme.online
            case .checking: return DashboardTheme.accent
            case .pending, .unsupported, .failed: return .orange
            }
        }
        return isOnline ? DashboardTheme.online : .orange
    }

    private var statusLabel: String {
        if device.isAccountDevice {
            return device.accountConnectionState.rawValue + " · " + model.connectionRoute(for: device).rawValue
        }
        return (isOnline ? "在线" : "等待状态") + " · " + model.connectionRoute(for: device).rawValue
    }
}

private struct DashboardPowerToggle: View {
    let isOn: Bool
    let enabled: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            ZStack(alignment: isOn ? .trailing : .leading) {
                Capsule(style: .continuous)
                    .fill(isOn ? DashboardTheme.accent : Color.secondary.opacity(0.30))
                    .frame(width: 88, height: 44)

                Circle()
                    .fill(Color.white)
                    .frame(width: 36, height: 36)
                    .shadow(color: .black.opacity(0.12), radius: 3, y: 1)
                    .padding(4)

                Image(systemName: "power")
                    .font(.system(size: 16, weight: .medium))
                    .foregroundStyle(isOn ? DashboardTheme.accent : .secondary)
                    .frame(width: 36, height: 36)
                    .padding(4)
                    .opacity(isOn ? 1 : 0.9)
            }
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .opacity(enabled ? 1 : 0.45)
        .accessibilityLabel(isOn ? "关闭设备" : "打开设备")
        .accessibilityAddTraits(.isToggle)
    }
}

private struct DashboardAirControl: View {
    @EnvironmentObject private var model: AppModel
    let device: MiioDevice

    private var status: DeviceStatus { device.status }
    private var temperatureRange: ClosedRange<Int>? {
        model.airConditionTemperatureRange(for: device)
    }
    private var targetTemperature: Int {
        let raw = Int((status.temperature ?? Double(temperatureRange?.lowerBound ?? 24)).rounded())
        guard let range = temperatureRange else { return raw }
        return min(range.upperBound, max(range.lowerBound, raw))
    }
    private var selectedMode: String { airConditionModeSelection(status.mode) }
    private var selectedFanSpeed: String { airConditionFanSelection(status.fanSpeed) }
    private var swingOn: Bool { isAirConditionSwingOn(status.swing) }
    private var modeOptions: [AirConditionOption] { model.airConditionModeOptions(for: device) }
    private var fanOptions: [AirConditionOption] { model.airConditionFanOptions(for: device) }

    var body: some View {
        VStack(spacing: 16) {
            HStack(alignment: .center, spacing: 4) {
                DashboardRoundButton(systemName: "minus") {
                    model.setAirConditionTemperature(targetTemperature - 1)
                }
                .disabled(
                    status.temperature == nil
                        || temperatureRange == nil
                        || targetTemperature <= (temperatureRange?.lowerBound ?? targetTemperature)
                        || model.isBusy
                )

                DashboardTemperatureDial(
                    temperature: targetTemperature,
                    range: temperatureRange ?? 16...30
                )
                    .frame(maxWidth: .infinity)

                DashboardRoundButton(systemName: "plus") {
                    model.setAirConditionTemperature(targetTemperature + 1)
                }
                .disabled(
                    status.temperature == nil
                        || temperatureRange == nil
                        || targetTemperature >= (temperatureRange?.upperBound ?? targetTemperature)
                        || model.isBusy
                )
            }
            .frame(height: 360)

            HStack(spacing: 18) {
                DashboardModeMenu(
                    title: "模式",
                    value: airConditionModeName(selectedMode),
                    systemImage: "snowflake",
                    selected: selectedMode == "cool",
                    options: modeOptions,
                    enabled: status.mode != nil && !model.isBusy
                ) { mode in
                    model.setAirConditionMode(mode)
                }

                DashboardModeMenu(
                    title: "风速",
                    value: airConditionFanName(selectedFanSpeed),
                    systemImage: "fanblades",
                    selected: selectedFanSpeed == "auto",
                    options: fanOptions,
                    enabled: status.fanSpeed != nil && !model.isBusy
                ) { fanSpeed in
                    model.setAirConditionFanSpeed(fanSpeed)
                }

                DashboardActionTile(
                    title: "摆风",
                    value: swingOn ? "开启" : "关闭",
                    systemImage: "arrow.up.and.down",
                    selected: swingOn
                ) {
                    model.setAirConditionSwing(!swingOn)
                }
                .disabled(status.swing == nil || model.isBusy)
            }
            .frame(maxWidth: .infinity)
        }
    }
}

private struct DashboardTemperatureDial: View {
    let temperature: Int
    let range: ClosedRange<Int>

    private var progress: CGFloat {
        let span = max(1, range.upperBound - range.lowerBound)
        let normalized = CGFloat(temperature - range.lowerBound) / CGFloat(span)
        return min(0.82, max(0.22, 0.22 + normalized * 0.62))
    }

    var body: some View {
        ZStack {
            Circle()
                .stroke(Color.primary.opacity(0.07), lineWidth: 13)
                .padding(12)

            Circle()
                .trim(from: 0.12, to: 0.12 + progress)
                .stroke(
                    DashboardTheme.accent.opacity(0.82),
                    style: StrokeStyle(lineWidth: 13, lineCap: .round)
                )
                .rotationEffect(.degrees(-40))
                .padding(12)

            VStack(spacing: 4) {
                Text("目标温度")
                    .font(.headline)
                    .foregroundStyle(.secondary)
                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    Text("\(temperature)")
                        .font(.system(size: 84, weight: .light, design: .rounded))
                        .monospacedDigit()
                    Text("℃")
                        .font(.title2)
                        .foregroundStyle(.secondary)
                }
                Text("当前设定 \(temperature)℃")
                    .font(.title3)
                    .foregroundStyle(.secondary)
            }
        }
        .frame(width: 342, height: 342)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("目标温度 \(temperature) 摄氏度")
    }
}

private struct DashboardRoundButton: View {
    let systemName: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: 23, weight: .medium))
                .foregroundStyle(DashboardTheme.accent)
                .frame(width: 68, height: 68)
                .background(DashboardTheme.accentSoft, in: Circle())
        }
        .buttonStyle(.plain)
    }
}

private struct DashboardModeMenu: View {
    let title: String
    let value: String
    let systemImage: String
    let selected: Bool
    let options: [AirConditionOption]
    let enabled: Bool
    let choose: (String) -> Void

    var body: some View {
        Menu {
            if options.isEmpty {
                Text("该型号未公开可用选项")
            } else {
                ForEach(options) { option in
                    Button(option.title) { choose(option.id) }
                }
            }
        } label: {
            DashboardActionTileLabel(
                title: title,
                value: value,
                systemImage: systemImage,
                selected: selected
            )
        }
        .menuStyle(.borderlessButton)
        .frame(minWidth: 145, maxWidth: .infinity)
        .disabled(!enabled || options.isEmpty)
    }
}

private struct DashboardActionTile: View {
    let title: String
    let value: String
    let systemImage: String
    let selected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            DashboardActionTileLabel(
                title: title,
                value: value,
                systemImage: systemImage,
                selected: selected
            )
        }
        .buttonStyle(.plain)
        .frame(minWidth: 145, maxWidth: .infinity)
    }
}

private struct DashboardActionTileLabel: View {
    let title: String
    let value: String
    let systemImage: String
    let selected: Bool

    var body: some View {
        VStack(spacing: 10) {
            Image(systemName: systemImage)
                .font(.system(size: 24, weight: .medium))
                .foregroundStyle(selected ? DashboardTheme.accent : DashboardTheme.accent.opacity(0.55))
            Text(title)
                .font(.callout)
                .foregroundStyle(selected ? DashboardTheme.accent : .primary)
            Text(value)
                .font(.callout.weight(selected ? .semibold : .regular))
                .foregroundStyle(selected ? DashboardTheme.accent : .secondary)
        }
        .frame(minWidth: 145, maxWidth: .infinity)
        .frame(height: 112)
        .background(selected ? DashboardTheme.accentSoft : Color.primary.opacity(0.015))
        .overlay {
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .stroke(selected ? DashboardTheme.accent.opacity(0.25) : DashboardTheme.panelStroke, lineWidth: 1)
        }
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
    }
}

private struct DashboardLightControl: View {
    @EnvironmentObject private var model: AppModel
    let device: MiioDevice
    @State private var selectedColor = Color.white

    private var status: DeviceStatus { device.status }
    private var brightness: Double { status.brightness ?? 50 }
    private var colorTemperature: Double { status.colorTemperature ?? 4000 }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            DashboardPanel {
                VStack(alignment: .leading, spacing: 18) {
                    HStack(alignment: .firstTextBaseline) {
                        Text("亮度")
                            .font(.title3.weight(.semibold))
                        Spacer()
                        Text("\(Int(brightness.rounded()))%")
                            .font(.system(size: 28, weight: .semibold, design: .rounded))
                            .monospacedDigit()
                            .foregroundStyle(DashboardTheme.accent)
                    }

                    Slider(
                        value: Binding(
                            get: { brightness },
                            set: { model.setBrightness(Int($0.rounded())) }
                        ),
                        in: 1...100,
                        step: 1
                    )
                    .tint(DashboardTheme.accent)

                    if device.capabilities.contains(.colorTemperature) {
                        HStack(spacing: 10) {
                            Text(device.profile == .yeelight ? "色温" : "色温档位")
                                .font(.callout)
                                .foregroundStyle(.secondary)
                            Spacer()
                            ForEach(lightTemperatureOptions(for: device), id: \.0) { option in
                                Button(option.1) {
                                    model.setColorTemperature(option.0)
                                }
                                .buttonStyle(.bordered)
                                .tint(isTemperatureSelected(option.0, current: colorTemperature, device: device) ? DashboardTheme.accent : nil)
                            }
                        }
                    }

                    if device.capabilities.contains(.color) {
                        ColorPicker("颜色", selection: $selectedColor, supportsOpacity: false)
                            .onChange(of: selectedColor) { _, newValue in
                                guard let color = NSColor(newValue).usingColorSpace(.deviceRGB) else { return }
                                model.setRGB(
                                    red: Int(color.redComponent * 255),
                                    green: Int(color.greenComponent * 255),
                                    blue: Int(color.blueComponent * 255)
                                )
                            }
                    }

                    if device.capabilities.contains(.scene) {
                        HStack {
                            Text("固定场景")
                                .font(.callout)
                                .foregroundStyle(.secondary)
                            Spacer()
                            let maxScene = device.profile == .philipsMoonlight ? 6 : 4
                            ForEach(1...maxScene, id: \.self) { scene in
                                Button("场景\(scene)") {
                                    model.setScene(scene)
                                }
                                .buttonStyle(.bordered)
                            }
                        }
                    }

                    LightExtraControls(device: device, status: status)
                }
            }
        }
        .disabled(model.isBusy)
    }

    private func lightTemperatureOptions(for device: MiioDevice) -> [(Int, String)] {
        if let range = device.cloudColorTemperatureRange {
            let values = [range.minimum, range.minimum + (range.maximum - range.minimum) / 2, range.maximum]
                .map { Int($0.rounded()) }
            let suffix = range.maximum > 1000 ? "K" : "%"
            return [(values[0], "暖\(suffix)"), (values[1], "自然\(suffix)"), (values[2], "冷\(suffix)")]
        }
        return device.profile == .yeelight
            ? [(2700, "暖白"), (4000, "自然"), (5500, "冷白")]
            : [(20, "暖"), (50, "自然"), (80, "冷")]
    }

    private func isTemperatureSelected(_ option: Int, current: Double, device: MiioDevice) -> Bool {
        if let range = device.cloudColorTemperatureRange {
            return abs(current - Double(option)) < max(12, range.step * 2)
        }
        if device.profile == .yeelight {
            return abs(current - Double(option)) < 150
        }
        return abs(current - Double(option)) < 12
    }
}

private struct LightExtraControls: View {
    @EnvironmentObject private var model: AppModel
    let device: MiioDevice
    let status: DeviceStatus

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if device.capabilities.contains(.ambientLight) {
                DashboardBooleanRow(title: "环境灯", isOn: status.ambientLight == true) {
                    model.setAmbientLight(status.ambientLight != true)
                }
            }
            if device.capabilities.contains(.eyeCare) {
                DashboardBooleanRow(title: "护眼模式", isOn: status.eyeCare == true) {
                    model.setEyeCare(status.eyeCare != true)
                }
            }
            if device.capabilities.contains(.smartNightLight) {
                DashboardBooleanRow(title: "夜灯", isOn: status.smartNightLight == true) {
                    model.setSmartNightLight(status.smartNightLight != true)
                }
            }
            if device.capabilities.contains(.automaticColorTemperature) {
                DashboardBooleanRow(title: "自动色温", isOn: status.automaticColorTemperature == true) {
                    model.setAutomaticColorTemperature(status.automaticColorTemperature != true)
                }
            }
            if device.capabilities.contains(.motionDetection) {
                DashboardBooleanRow(title: "人体感应", isOn: status.motionDetection == true) {
                    model.setMotionDetection(status.motionDetection != true)
                }
            }
            if device.capabilities.contains(.childLock) {
                DashboardBooleanRow(title: "童锁", isOn: status.childLock == true) {
                    model.setChildLock(status.childLock != true)
                }
            }
        }
    }
}

private struct DashboardBooleanRow: View {
    let title: String
    let isOn: Bool
    let action: () -> Void

    var body: some View {
        HStack {
            Text(title)
                .font(.callout)
                .foregroundStyle(.secondary)
            Spacer()
            Button(isOn ? "开启" : "关闭", action: action)
                .buttonStyle(.bordered)
                .tint(isOn ? DashboardTheme.accent : nil)
        }
    }
}

private struct DashboardSpeakerControl: View {
    @EnvironmentObject private var model: AppModel
    let device: MiioDevice

    var body: some View {
        DashboardPanel {
            HStack(spacing: 12) {
                Button("上一首") { model.skipTrack(forward: false) }
                Button(device.status.playing == true ? "暂停/继续" : "播放/暂停") {
                    model.togglePlayback()
                }
                .buttonStyle(.borderedProminent)
                Button("下一首") { model.skipTrack(forward: true) }
                Divider().frame(height: 22)
                Button("音量 −") { model.changeVolume(by: -5) }
                Button("音量 +") { model.changeVolume(by: 5) }
            }
        }
        .disabled(model.isBusy)
    }
}

private struct DashboardSensorStatus: View {
    let device: MiioDevice

    var body: some View {
        DashboardPanel {
            VStack(alignment: .leading, spacing: 14) {
                Text("实时读数")
                    .font(.headline)

                HStack(spacing: 10) {
                    DashboardSensorMetric(
                        title: "温度",
                        value: device.status.temperature.map { String(format: "%.1f℃", $0) } ?? "—",
                        icon: "thermometer.medium"
                    )
                    DashboardSensorMetric(
                        title: "湿度",
                        value: device.status.humidity.map { String(format: "%.1f%%", $0) } ?? "—",
                        icon: "humidity"
                    )
                    if let batteryLevel = device.status.batteryLevel {
                        DashboardSensorMetric(
                            title: "电量",
                            value: "\(Int(batteryLevel.rounded()))%",
                            icon: "battery.100"
                        )
                    }
                }
            }
        }
    }
}

private struct DashboardSensorMetric: View {
    let title: String
    let value: String
    let icon: String

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            Label(title, systemImage: icon)
                .font(.caption)
                .foregroundStyle(.secondary)
            Text(value)
                .font(.title3.weight(.semibold).monospacedDigit())
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 12)
        .padding(.vertical, 11)
        .background(Color.primary.opacity(0.035), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }
}

private struct DashboardGenericControl: View {
    @EnvironmentObject private var model: AppModel
    let device: MiioDevice

    var body: some View {
        DashboardPanel {
            HStack {
                Image(systemName: "info.circle")
                    .foregroundStyle(DashboardTheme.accent)
                Text(device.profile.hint)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                Spacer()
                if device.capabilities.contains(.power) {
                    Button(device.status.power == true ? "关闭" : "开启") {
                        model.togglePower()
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(device.status.power == nil || model.isBusy)
                }
            }
        }
    }
}

private struct DashboardCapabilityHint: View {
    let device: MiioDevice

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "info.circle")
                .foregroundStyle(.secondary)
            Text("根据设备型号显示可用控制项")
                .font(.callout)
                .foregroundStyle(.secondary)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 12)
        .background(Color.primary.opacity(0.018), in: Capsule())
        .overlay {
            Capsule()
                .stroke(DashboardTheme.panelStroke, lineWidth: 1)
        }
        .help(device.profile.hint)
    }
}

private struct DashboardLightPreview: View {
    @EnvironmentObject private var model: AppModel
    let light: MiioDevice
    @Binding var selectedID: String?

    private var brightness: Double { light.status.brightness ?? 0 }
    private var modelText: String {
        light.model ?? light.discoveredType ?? "型号未知"
    }
    private var statusText: String {
        light.status.error == nil ? "在线" : "连接失败"
    }
    private var colorTemperatureText: String {
        guard let value = light.status.colorTemperature else { return "色温—" }
        if light.profile == .yeelight || (light.cloudColorTemperatureRange?.maximum ?? 0) > 1000 {
            return "色温 \(Int(value.rounded()))K"
        }
        return "色温档位 \(Int(value.rounded()))%"
    }

    var body: some View {
        HStack(spacing: 16) {
            Button {
                selectedID = light.id
            } label: {
                HStack(spacing: 12) {
                    DeviceGlyph(device: light, size: 28)
                        .frame(width: 54, height: 46)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(light.name)
                            .font(.body)
                        Text("\(modelText) · \(statusText)")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            Spacer(minLength: 8)

            Text("亮度 \(Int(brightness.rounded()))% · \(colorTemperatureText)")
                .font(.callout)
                .foregroundStyle(.secondary)
                .lineLimit(1)

            Slider(
                value: Binding(
                    get: { brightness },
                    set: { value in
                        model.selectedDeviceID = light.id
                        model.setBrightness(Int(value.rounded()))
                    }
                ),
                in: 1...100,
                step: 1
            )
            .frame(width: 190)
            .tint(DashboardTheme.accent)

            Image(systemName: "lightbulb")
                .foregroundStyle(.secondary)
            Text("\(Int(brightness.rounded()))%")
                .font(.callout.monospacedDigit())
                .foregroundStyle(.secondary)
                .frame(width: 36, alignment: .trailing)
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 14)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .stroke(DashboardTheme.panelStroke, lineWidth: 1)
        }
    }
}

private struct DashboardInspector: View {
    @EnvironmentObject private var model: AppModel

    private var device: MiioDevice? { model.selectedDevice }

    var body: some View {
        ScrollView(showsIndicators: false) {
            VStack(alignment: .leading, spacing: 16) {
                Button {
                    model.refresh()
                } label: {
                    Label("刷新", systemImage: "arrow.clockwise")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
                .controlSize(.large)
                .disabled(model.isBusy || device == nil)

                Text(lastUpdatedText)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 6)

                if let device {
                    if let error = device.status.error {
                        DashboardInspectorPanel(title: model.connectionRoute(for: device).rawValue) {
                            VStack(alignment: .leading, spacing: 8) {
                                Label(error, systemImage: "exclamationmark.triangle")
                                    .font(.callout)
                                    .foregroundStyle(.orange)
                                Text("当前设备尚未返回可用状态。")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    } else {
                        DashboardPowerPanel(status: device.status)

                        if isAirConditioner(device) {
                            DashboardInspectorPanel(title: "模式 / 目标") {
                                DashboardInspectorRow(
                                    title: "模式",
                                    value: airConditionModeName(airConditionModeSelection(device.status.mode)),
                                    icon: "snowflake"
                                )
                                Divider()
                                DashboardInspectorRow(
                                    title: "目标温度",
                                    value: device.status.temperature.map { "\(Int($0.rounded()))℃" } ?? "—",
                                    icon: "thermometer.medium"
                                )
                            }

                            DashboardInspectorPanel(title: "风速 / 摆风") {
                                DashboardInspectorRow(
                                    title: "风速",
                                    value: airConditionFanName(selectedFanSpeed(device.status.fanSpeed)),
                                    icon: "fanblades"
                                )
                                Divider()
                                DashboardInspectorRow(
                                    title: "摆风",
                                    value: isAirConditionSwingOn(device.status.swing) ? "开启" : "关闭",
                                    icon: "arrow.up.and.down"
                                )
                            }
                        } else if isLight(device) {
                            DashboardInspectorPanel(title: "灯具状态") {
                                DashboardInspectorRow(
                                    title: "亮度",
                                    value: device.status.brightness.map { "\(Int($0.rounded()))%" } ?? "—",
                                    icon: "sun.max"
                                )
                                Divider()
                                DashboardInspectorRow(
                                    title: device.profile == .yeelight ? "色温" : "色温档位",
                                    value: lightTemperatureText(for: device),
                                    icon: "thermometer.sun"
                                )
                            }
                        } else if device.profile == .wifiSpeaker
                            || device.capabilities.contains(.volume)
                            || device.capabilities.contains(.playback) {
                            DashboardInspectorPanel(title: "音箱状态") {
                                DashboardInspectorRow(
                                    title: "音量",
                                    value: device.status.volume.map { "\(Int($0.rounded()))" } ?? "—",
                                    icon: "speaker.wave.2"
                                )
                            }
                        } else if hasSensorReadings(device) {
                            DashboardInspectorPanel(title: "传感器状态") {
                                DashboardInspectorRow(
                                    title: "温度",
                                    value: device.status.temperature.map { String(format: "%.1f℃", $0) } ?? "—",
                                    icon: "thermometer.medium"
                                )
                                Divider()
                                DashboardInspectorRow(
                                    title: "湿度",
                                    value: device.status.humidity.map { String(format: "%.1f%%", $0) } ?? "—",
                                    icon: "humidity"
                                )
                                if let batteryLevel = device.status.batteryLevel {
                                    Divider()
                                    DashboardInspectorRow(
                                        title: "电量",
                                        value: "\(Int(batteryLevel.rounded()))%",
                                        icon: "battery.100"
                                    )
                                }
                            }
                        }
                    }
                }

                Spacer(minLength: 18)

                VStack(alignment: .leading, spacing: 4) {
                    Text(connectionSummary.title)
                    Text(connectionSummary.subtitle)
                }
                .font(.caption)
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .center)
                .multilineTextAlignment(.center)
                .padding(.bottom, 18)
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 22)
        }
        .background(Color.primary.opacity(0.018))
    }

    private var lastUpdatedText: String {
        guard let updatedAt = device?.status.updatedAt else { return "尚未更新设备状态" }
        return "最后更新 " + DashboardDateFormatter.string(from: updatedAt)
    }

    private var connectionSummary: (title: String, subtitle: String) {
        guard let device else {
            return ("尚未连接设备", "请先选择米家账号设备")
        }
        switch model.connectionRoute(for: device) {
        case .cloudMIoT:
            return ("当前通过米家云端控制", "无需本地 token · 请保持二维码登录会话有效")
        case .localMIoT:
            return ("本地连接已停用", "当前版本只使用米家云端")
        case .legacyMiio:
            return ("本地连接已停用", "当前版本只使用米家云端")
        case .unavailable:
            return ("当前没有可用连接", "请手动刷新或重新登录米家账号")
        }
    }

    private func isAirConditioner(_ device: MiioDevice) -> Bool {
        [.airCompanion, .airCompanionV3, .airCompanionMCN02].contains(device.profile)
            || (device.capabilities.contains(.mode) && device.capabilities.contains(.targetTemperature))
    }

    private func isLight(_ device: MiioDevice) -> Bool {
        device.capabilities.contains(.brightness)
            || device.capabilities.contains(.colorTemperature)
            || device.capabilities.contains(.color)
            || device.capabilities.contains(.scene)
            || device.capabilities.contains(.ambientLight)
            || device.capabilities.contains(.eyeCare)
            || device.capabilities.contains(.motionDetection)
            || device.capabilities.contains(.childLock)
    }

    private func selectedFanSpeed(_ value: String?) -> String {
        airConditionFanSelection(value)
    }

    private func lightTemperatureText(for device: MiioDevice) -> String {
        guard let value = device.status.colorTemperature else { return "—" }
        if device.profile == .yeelight || (device.cloudColorTemperatureRange?.maximum ?? 0) > 1000 {
            return "\(Int(value.rounded()))K"
        }
        return "\(Int(value.rounded()))%"
    }
}

private func hasSensorReadings(_ device: MiioDevice) -> Bool {
    device.status.temperature != nil
        || device.status.humidity != nil
        || device.status.batteryLevel != nil
}

private struct DashboardPowerPanel: View {
    let status: DeviceStatus

    var body: some View {
        DashboardInspectorPanel(title: "实时功率") {
            HStack(alignment: .firstTextBaseline, spacing: 9) {
                Image(systemName: "bolt.fill")
                    .font(.title2)
                    .foregroundStyle(DashboardTheme.power)
                Text(status.loadPower.map { String(format: "%.1f W", $0) } ?? "— W")
                    .font(.system(size: 30, weight: .semibold, design: .rounded))
                    .monospacedDigit()
            }
        }
    }
}

private struct DashboardInspectorPanel<Content: View>: View {
    let title: String
    let content: Content

    init(title: String, @ViewBuilder content: () -> Content) {
        self.title = title
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(title)
                .font(.headline)
            content
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 17, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 17, style: .continuous)
                .stroke(DashboardTheme.panelStroke, lineWidth: 1)
        }
    }
}

private struct DashboardInspectorRow: View {
    let title: String
    let value: String
    let icon: String

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: icon)
                .foregroundStyle(DashboardTheme.accent)
                .frame(width: 20)
            Text(title)
                .font(.callout)
            Spacer(minLength: 4)
            Text(value)
                .font(.callout.weight(.semibold))
                .foregroundStyle(DashboardTheme.accent)
                .lineLimit(1)
        }
    }
}

private struct DashboardDeviceChecking: View {
    var body: some View {
        DashboardPanel {
            HStack(spacing: 10) {
                ProgressView()
                    .controlSize(.small)
                Text("正在自动确认米家云端状态；无需逐台点击设备。")
                    .foregroundStyle(.secondary)
            }
        }
    }
}

private struct DashboardDeviceError: View {
    @EnvironmentObject private var model: AppModel
    let device: MiioDevice
    let message: String
    let openCloudLogin: () -> Void

    var body: some View {
        DashboardPanel {
            VStack(alignment: .leading, spacing: 10) {
                Label(message, systemImage: "exclamationmark.triangle")
                    .foregroundStyle(.orange)
                if model.cloudNeedsRelogin {
                    Button("重新扫码登录米家账号") {
                        openCloudLogin()
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(model.isBusy)
                } else if device.accountConnectionState == .unsupported {
                    Text("该型号没有公开可用的 MIoT 实例，当前版本不会发送猜测命令。")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                } else if device.accountCanImport {
                    Button("重新读取米家云端状态") {
                        model.refresh()
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(model.isBusy)
                } else {
                    Text("米家云端没有返回设备型号，应用不会发送猜测命令。")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Text(model.cloudNeedsRelogin
                    ? "当前二维码会话已失效；请重新扫码，并在米家 App 内点击“确认登录”。"
                    : "设备状态和控制只通过米家云端执行；请保持二维码登录会话有效。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }
}

private struct DashboardEmptyState: View {
    var body: some View {
        VStack(spacing: 14) {
            Image(systemName: "rectangle.3.group")
                .font(.system(size: 38))
                .foregroundStyle(DashboardTheme.accent)
            Text("尚未选择设备")
                .font(.title3.weight(.semibold))
            Text("登录米家账号后，主界面只显示该账号返回的设备。")
                .font(.callout)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(80)
    }
}

private struct DashboardPanel<Content: View>: View {
    let content: Content

    init(@ViewBuilder content: () -> Content) {
        self.content = content()
    }

    var body: some View {
        content
            .padding(18)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .stroke(DashboardTheme.panelStroke, lineWidth: 1)
            }
    }
}

private struct DeviceGlyph: View {
    let device: MiioDevice
    let size: CGFloat

    var body: some View {
        Image(systemName: dashboardIconName(for: device))
            .font(.system(size: size, weight: .regular))
            .foregroundStyle(DashboardTheme.accent.opacity(0.88))
    }
}

private func dashboardIconName(for device: MiioDevice) -> String {
    if device.capabilities.contains(.mode) && device.capabilities.contains(.targetTemperature) {
        return "fanblades.fill"
    }
    if device.capabilities.contains(.brightness)
        || device.capabilities.contains(.colorTemperature)
        || device.capabilities.contains(.color) {
        return "lamp.desk.fill"
    }
    if device.capabilities.contains(.volume) || device.capabilities.contains(.playback) {
        return "hifispeaker.fill"
    }
    if hasSensorReadings(device) {
        return "thermometer.medium"
    }
    switch device.profile {
    case .airCompanion, .airCompanionV3, .airCompanionMCN02:
        return "fanblades.fill"
    case .smartPlug, .powerStrip:
        return "powerplug.fill"
    case .yeelight, .philipsBulb, .philipsWhiteBulb, .philipsMoonlight, .philipsCeiling,
         .philipsEyecare, .philipsRWRead:
        return "lamp.desk.fill"
    case .wifiSpeaker:
        return "hifispeaker.fill"
    case .automatic, .genericMiot:
        return "questionmark.square.dashed"
    }
}

private enum DashboardDateFormatter {
    static let formatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.dateFormat = "HH:mm:ss"
        return formatter
    }()

    static func string(from date: Date) -> String {
        formatter.string(from: date)
    }
}

private func isAirConditionSwingOn(_ swing: String?) -> Bool {
    switch swing?.lowercased() {
    case "on", "1", "true", "c", "chigoon", "开启": return true
    default: return false
    }
}

private func airConditionModeSelection(_ mode: String?) -> String {
    switch mode?.lowercased() {
    case "heat": return "heat"
    case "cool": return "cool"
    case "dry", "dehumidify": return "dry"
    case "wind", "fan", "ventilate": return "fan"
    default: return "auto"
    }
}

private func airConditionModeName(_ mode: String) -> String {
    switch mode {
    case "cool": return "制冷"
    case "heat": return "制热"
    case "dry": return "除湿"
    case "fan": return "送风"
    default: return "自动"
    }
}

private func airConditionFanSelection(_ speed: String?) -> String {
    switch speed?.lowercased() {
    case "low", "silent", "small", "small_fan": return "low"
    case "medium", "mid", "medium_fan": return "medium"
    case "high", "large", "large_fan": return "high"
    default: return "auto"
    }
}

private func airConditionFanName(_ speed: String) -> String {
    switch speed {
    case "low": return "低"
    case "medium": return "中"
    case "high": return "高"
    default: return "自动"
    }
}
