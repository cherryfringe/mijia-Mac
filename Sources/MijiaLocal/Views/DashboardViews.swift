import AppKit
import SwiftUI
import WebKit

enum DashboardTheme {
    // Use the system text background as the page surface: white in light mode,
    // and the user's system dark surface in dark mode. This avoids the gray
    // window background that previously made every detail page look disabled.
    static let canvas = Color(nsColor: .textBackgroundColor)
    static let surface = Color(nsColor: .textBackgroundColor)
    static let accent = Color(red: 0.17, green: 0.38, blue: 0.96)
    static let accentSoft = Color(red: 0.17, green: 0.38, blue: 0.96).opacity(0.10)
    static let online = Color(red: 0.16, green: 0.72, blue: 0.31)
    static let power = Color(red: 0.98, green: 0.64, blue: 0.10)
    static let sensorTemperature = Color(red: 0.20, green: 0.47, blue: 0.96)
    static let sensorHumidity = Color(red: 0.17, green: 0.55, blue: 0.94)
    static let panelStroke = Color.primary.opacity(0.12)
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
        .background(DashboardTheme.surface)
    }

    private var accountTitle: String {
        if let summary = model.storedCloudAccountSummary, !summary.isEmpty {
            return summary
        }
        return model.isAccountScoped ? "米家账号已登录" : "尚未登录米家账号"
    }

    private var accountSubtitle: String {
        if model.isRestoringCloudSession {
            return "正在恢复米家登录…"
        }
        if model.isCloudBusy {
            return "正在读取米家设备…"
        }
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
    @State private var isHovered = false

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
            .frame(maxWidth: .infinity, minHeight: 78, alignment: .leading)
            .background(
                isSelected
                    ? DashboardTheme.accentSoft
                    : (isHovered ? Color.primary.opacity(0.045) : Color.clear)
            )
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(alignment: .leading) {
                if isSelected {
                    RoundedRectangle(cornerRadius: 3, style: .continuous)
                        .fill(DashboardTheme.accent)
                        .frame(width: 4, height: 54)
                        .offset(x: 0)
                }
            }
            // Make the entire visual row—including its empty trailing and
            // vertical padding—one forgiving hit target, not just the text
            // and icon bounds.
            .contentShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
        .buttonStyle(.plain)
        .frame(maxWidth: .infinity, minHeight: 78, alignment: .leading)
        .contentShape(Rectangle())
        .onHover { isHovered = $0 }
        .accessibilityLabel(device.name)
        .accessibilityValue(statusText)
        .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : [.isButton])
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
        GeometryReader { proxy in
            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 18) {
                    if let device {
                        let embedsHeader = device.status.error == nil
                            && (isAirConditioner(device) || isLight(device) || hasSensorReadings(device))
                        if !embedsHeader {
                            DashboardDeviceHeader(device: device)
                        }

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
                    } else {
                        DashboardEmptyState()
                    }
                }
                .frame(
                    maxWidth: .infinity,
                    minHeight: max(560, proxy.size.height - 36),
                    alignment: .topLeading
                )
                .padding(18)
            }
            .id(selectedID)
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
        DashboardPanel(fillsHeight: true) {
            VStack(alignment: .leading, spacing: 20) {
                DashboardDeviceHeader(device: device)

                HStack(spacing: 20) {
                    VStack(spacing: 16) {
                        HStack(alignment: .center, spacing: 6) {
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
                                range: temperatureRange ?? 16...30,
                                modeName: airConditionModeName(selectedMode)
                            )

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
                        .frame(maxWidth: .infinity, maxHeight: .infinity)

                        Label("调整后立即通过米家云端发送", systemImage: "cloud")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)

                    VStack(alignment: .leading, spacing: 18) {
                        DashboardAirOptionSection(
                            title: "运行模式",
                            systemImage: "snowflake",
                            options: modeOptions,
                            selectedID: selectedMode,
                            enabled: status.mode != nil && !model.isBusy
                        ) { mode in
                            model.setAirConditionMode(mode)
                        }

                        DashboardAirOptionSection(
                            title: "风速",
                            systemImage: "fanblades",
                            options: fanOptions,
                            selectedID: selectedFanSpeed,
                            enabled: status.fanSpeed != nil && !model.isBusy
                        ) { fanSpeed in
                            model.setAirConditionFanSpeed(fanSpeed)
                        }

                        DashboardAirSwingSection(
                            isOn: swingOn,
                            enabled: status.swing != nil && !model.isBusy
                        ) {
                            model.setAirConditionSwing(!swingOn)
                        }
                    }
                    .frame(width: 260, alignment: .leading)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}

private struct DashboardTemperatureDial: View {
    let temperature: Int
    let range: ClosedRange<Int>
    let modeName: String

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
                    AngularGradient(
                        colors: [
                            DashboardTheme.sensorHumidity.opacity(0.48),
                            DashboardTheme.accent,
                            DashboardTheme.sensorHumidity.opacity(0.48)
                        ],
                        center: .center
                    ),
                    style: StrokeStyle(lineWidth: 13, lineCap: .round)
                )
                .rotationEffect(.degrees(-40))
                .padding(12)

            VStack(spacing: 7) {
                Text("目标温度")
                    .font(.callout.weight(.semibold))
                    .foregroundStyle(.secondary)
                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    Text("\(temperature)")
                        .font(.system(size: 68, weight: .light, design: .rounded))
                        .monospacedDigit()
                    Text("℃")
                        .font(.title2)
                        .foregroundStyle(.secondary)
                }
                Label(modeName, systemImage: "wind")
                    .font(.callout.weight(.medium))
                    .foregroundStyle(DashboardTheme.accent)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .background(DashboardTheme.accentSoft, in: Capsule())
            }
        }
        .frame(width: 250, height: 250)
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
                .font(.system(size: 21, weight: .medium))
                .foregroundStyle(DashboardTheme.accent)
                .frame(width: 50, height: 50)
                .background(DashboardTheme.accentSoft, in: Circle())
        }
        .buttonStyle(.plain)
    }
}

private struct DashboardAirOptionSection: View {
    let title: String
    let systemImage: String
    let options: [AirConditionOption]
    let selectedID: String
    let enabled: Bool
    let choose: (String) -> Void

    private let columns = [
        GridItem(.flexible(), spacing: 9),
        GridItem(.flexible(), spacing: 9)
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label(title, systemImage: systemImage)
                .font(.headline)

            if options.isEmpty {
                Text("该型号未公开可用选项")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else {
                LazyVGrid(columns: columns, alignment: .leading, spacing: 9) {
                    ForEach(options) { option in
                        Button {
                            choose(option.id)
                        } label: {
                            HStack(spacing: 6) {
                                Image(systemName: option.id == selectedID ? "checkmark.circle.fill" : "circle")
                                    .font(.caption)
                                Text(option.title)
                                    .lineLimit(1)
                            }
                            .font(.callout.weight(.medium))
                            .foregroundStyle(option.id == selectedID ? DashboardTheme.accent : .primary)
                            .frame(maxWidth: .infinity)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 10)
                            .background(
                                option.id == selectedID ? DashboardTheme.accentSoft : Color.clear,
                                in: RoundedRectangle(cornerRadius: 12, style: .continuous)
                            )
                            .overlay {
                                RoundedRectangle(cornerRadius: 12, style: .continuous)
                                    .stroke(
                                        option.id == selectedID
                                            ? DashboardTheme.accent.opacity(0.28)
                                            : DashboardTheme.panelStroke,
                                        lineWidth: 1
                                    )
                            }
                        }
                        .buttonStyle(.plain)
                        .disabled(!enabled)
                    }
                }
            }
        }
        .opacity(enabled || options.isEmpty ? 1 : 0.52)
    }
}

private struct DashboardAirSwingSection: View {
    let isOn: Bool
    let enabled: Bool
    let action: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label("摆风", systemImage: "arrow.up.and.down")
                .font(.headline)

            Button(action: action) {
                HStack(spacing: 12) {
                    Image(systemName: "wind")
                        .font(.title3)
                        .foregroundStyle(isOn ? DashboardTheme.accent : .secondary)
                        .frame(width: 30)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(isOn ? "摆风已开启" : "摆风已关闭")
                            .font(.callout.weight(.semibold))
                        Text("点击切换垂直摆风")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Image(systemName: isOn ? "checkmark.circle.fill" : "circle")
                        .font(.title3)
                        .foregroundStyle(isOn ? DashboardTheme.accent : .secondary)
                }
                .padding(14)
                .background(
                    isOn ? DashboardTheme.accentSoft : Color.clear,
                    in: RoundedRectangle(cornerRadius: 14, style: .continuous)
                )
                .overlay {
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .stroke(isOn ? DashboardTheme.accent.opacity(0.28) : DashboardTheme.panelStroke, lineWidth: 1)
                }
            }
            .buttonStyle(.plain)
            .disabled(!enabled)
        }
        .opacity(enabled ? 1 : 0.52)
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
        .background(selected ? DashboardTheme.accentSoft : Color.clear)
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
    @State private var draftBrightness: Double?
    @State private var draftColorTemperature: Double?
    @State private var draftAmbientBrightness: Double?
    @State private var pendingBrightness: Double?
    @State private var pendingColorTemperature: Double?
    @State private var pendingAmbientBrightness: Double?
    @State private var ambientInteractionValue: Double?

    private var status: DeviceStatus { device.status }
    private var brightness: Double { draftBrightness ?? status.brightness ?? 50 }
    private var colorTemperature: Double {
        draftColorTemperature ?? status.colorTemperature ?? defaultColorTemperature
    }
    private var ambientBrightness: Double {
        draftAmbientBrightness ?? status.ambientBrightness ?? 50
    }
    private var temperatureRange: ClosedRange<Double> {
        if let range = device.cloudColorTemperatureRange,
           range.maximum > range.minimum {
            return range.minimum...range.maximum
        }
        return device.profile == .yeelight ? 2700...6500 : 1...100
    }
    private var temperatureStep: Double {
        max(1, device.cloudColorTemperatureRange?.step ?? (temperatureRange.upperBound > 1000 ? 100 : 1))
    }
    private var defaultColorTemperature: Double {
        temperatureRange.upperBound > 1000 ? 4000 : 50
    }
    private var displayColor: Color {
        if device.capabilities.contains(.colorTemperature) {
            return lightTemperatureColor(colorTemperature, range: temperatureRange)
        }
        return colorFromRGB(status.rgb) ?? lightTemperatureColor(colorTemperature, range: temperatureRange)
    }
    private var visualKind: DashboardLightVisualKind {
        dashboardLightVisualKind(for: device)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            DashboardLightHero(
                device: device,
                status: status,
                visualKind: visualKind,
                brightness: brightness,
                colorTemperature: colorTemperature,
                temperatureRange: temperatureRange,
                temperatureStep: temperatureStep,
                temperaturePresets: lightTemperaturePresets,
                displayColor: displayColor,
                toggleEnabled: status.power != nil && !model.isBusy
            ) {
                model.togglePower()
            } onBrightnessChanged: { value in
                draftBrightness = max(1, min(100, value))
            } onBrightnessCommit: { value in
                let committed = max(1, min(100, value))
                draftBrightness = committed
                pendingBrightness = committed
                model.setBrightness(Int(committed.rounded()))
            } onTemperatureChanged: { value in
                draftColorTemperature = min(temperatureRange.upperBound, max(temperatureRange.lowerBound, value))
            } onTemperatureCommit: { value in
                let committed = min(temperatureRange.upperBound, max(temperatureRange.lowerBound, value))
                draftColorTemperature = committed
                pendingColorTemperature = committed
                model.setColorTemperature(Int(committed.rounded()))
            } chooseScene: { scene in
                model.setScene(scene)
            }

            if device.capabilities.contains(.color) {
                DashboardLightColorPanel(
                    color: $selectedColor,
                    currentColor: displayColor
                ) { newValue in
                    guard let color = NSColor(newValue).usingColorSpace(.deviceRGB) else { return }
                    model.setRGB(
                        red: Int(color.redComponent * 255),
                        green: Int(color.greenComponent * 255),
                        blue: Int(color.blueComponent * 255)
                    )
                }
            }

            if status.ambientBrightness != nil && device.capabilities.contains(.ambientLight) {
                DashboardPanel {
                    VStack(alignment: .leading, spacing: 12) {
                        HStack {
                            Label("环境灯亮度", systemImage: "lightbulb.2")
                                .font(.headline)
                            Spacer()
                            Text("\(Int(ambientBrightness.rounded()))%")
                                .font(.callout.weight(.semibold).monospacedDigit())
                                .foregroundStyle(DashboardTheme.accent)
                        }
                        Slider(
                            value: Binding(
                                get: { ambientInteractionValue ?? ambientBrightness },
                                set: {
                                    let value = max(1, min(100, $0.rounded()))
                                    ambientInteractionValue = value
                                    draftAmbientBrightness = value
                                }
                            ),
                            in: 1...100,
                            onEditingChanged: { editing in
                                if editing {
                                    ambientInteractionValue = ambientBrightness
                                } else {
                                    let committed = max(1, min(100, (ambientInteractionValue ?? ambientBrightness).rounded()))
                                    ambientInteractionValue = nil
                                    draftAmbientBrightness = committed
                                    pendingAmbientBrightness = committed
                                    model.setAmbientBrightness(Int(committed.rounded()))
                                }
                            }
                        )
                        .tint(DashboardTheme.power)
                    }
                }
            }

            LightExtraControls(device: device, status: status)
        }
        .disabled(model.isBusy)
        .onAppear {
            selectedColor = colorFromRGB(status.rgb) ?? displayColor
        }
        .onChange(of: device.id) { _, _ in
            draftBrightness = nil
            draftColorTemperature = nil
            draftAmbientBrightness = nil
            pendingBrightness = nil
            pendingColorTemperature = nil
            pendingAmbientBrightness = nil
            ambientInteractionValue = nil
            selectedColor = colorFromRGB(status.rgb) ?? displayColor
        }
        .onChange(of: status.rgb) { _, newValue in
            if let color = colorFromRGB(newValue) {
                selectedColor = color
            }
        }
        .onChange(of: status.brightness) { _, newValue in
            settlePendingBrightness(newValue)
        }
        .onChange(of: status.colorTemperature) { _, newValue in
            settlePendingColorTemperature(newValue)
        }
        .onChange(of: status.ambientBrightness) { _, newValue in
            settlePendingAmbientBrightness(newValue)
        }
        .onChange(of: status.error) { _, newValue in
            if newValue != nil {
                resetPendingLightValues()
            }
        }
        .onChange(of: model.controlFailureRevision) { _, _ in
            guard model.controlFailureDeviceID == device.id else { return }
            resetPendingLightValues()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private func resetPendingLightValues() {
        draftBrightness = nil
        draftColorTemperature = nil
        draftAmbientBrightness = nil
        pendingBrightness = nil
        pendingColorTemperature = nil
        pendingAmbientBrightness = nil
        ambientInteractionValue = nil
    }

    private func settlePendingBrightness(_ actual: Double?) {
        guard let pendingBrightness else { return }
        guard let actual else { return }
        guard abs(actual - pendingBrightness) <= 0.5 else { return }
        draftBrightness = nil
        self.pendingBrightness = nil
    }

    private func settlePendingColorTemperature(_ actual: Double?) {
        guard let pendingColorTemperature else { return }
        guard let actual else { return }
        guard abs(actual - pendingColorTemperature) <= max(1, temperatureStep) else { return }
        draftColorTemperature = nil
        self.pendingColorTemperature = nil
    }

    private func settlePendingAmbientBrightness(_ actual: Double?) {
        guard let pendingAmbientBrightness else { return }
        guard let actual else { return }
        guard abs(actual - pendingAmbientBrightness) <= 0.5 else { return }
        draftAmbientBrightness = nil
        self.pendingAmbientBrightness = nil
    }

    private var lightTemperaturePresets: [(value: Double, title: String, subtitle: String)] {
        let values: [Double]
        if let range = device.cloudColorTemperatureRange {
            values = [range.minimum, range.minimum + (range.maximum - range.minimum) / 2, range.maximum]
        } else if device.profile == .yeelight {
            values = [2700, 4000, 5500]
        } else {
            values = [20, 50, 80]
        }

        let titles = ["暖光", "自然光", "冷光"]
        let subtitles = values.map { formatLightTemperature($0, range: temperatureRange) }
        return zip(values, zip(titles, subtitles)).map { value, labels in
            (value: value, title: labels.0, subtitle: labels.1)
        }
    }
}

private struct DashboardLightHero: View {
    let device: MiioDevice
    let status: DeviceStatus
    let visualKind: DashboardLightVisualKind
    let brightness: Double
    let colorTemperature: Double
    let temperatureRange: ClosedRange<Double>
    let temperatureStep: Double
    let temperaturePresets: [(value: Double, title: String, subtitle: String)]
    let displayColor: Color
    let toggleEnabled: Bool
    let toggle: () -> Void
    let onBrightnessChanged: (Double) -> Void
    let onBrightnessCommit: (Double) -> Void
    let onTemperatureChanged: (Double) -> Void
    let onTemperatureCommit: (Double) -> Void
    let chooseScene: (Int) -> Void

    private var isOn: Bool { status.power == true }
    private var sceneCount: Int {
        device.profile == .philipsMoonlight ? 6 : 4
    }

    var body: some View {
        DashboardPanel(fillsHeight: true) {
            VStack(alignment: .leading, spacing: 18) {
                HStack(alignment: .top, spacing: 14) {
                    DeviceGlyph(device: device, size: 34)
                        .frame(width: 58, height: 52)

                    VStack(alignment: .leading, spacing: 4) {
                        Text(device.name)
                            .font(.system(size: 27, weight: .semibold, design: .rounded))
                            .lineLimit(1)
                        Text(device.model ?? device.status.model ?? device.discoveredType ?? "型号未知")
                            .font(.callout)
                            .foregroundStyle(.secondary)
                        HStack(spacing: 7) {
                            Circle()
                                .fill(statusColor)
                                .frame(width: 8, height: 8)
                            Text(statusLabel)
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                        }
                    }

                    Spacer(minLength: 10)

                    HStack(spacing: 12) {
                        Text("设备形态：\(visualKind.title)")
                            .font(.caption.weight(.medium))
                            .foregroundStyle(DashboardTheme.accent)
                            .padding(.horizontal, 11)
                            .padding(.vertical, 7)
                            .background(DashboardTheme.accentSoft, in: Capsule())

                        DashboardPowerToggle(isOn: isOn, enabled: toggleEnabled, action: toggle)
                    }
                }

                HStack(alignment: .center, spacing: 22) {
                    DashboardLightProductVisual(
                        kind: visualKind,
                        isOn: isOn,
                        brightness: brightness,
                        displayColor: displayColor
                    )
                    .frame(
                        minWidth: 280,
                        maxWidth: .infinity,
                        minHeight: 330,
                        maxHeight: .infinity
                    )

                    VStack(alignment: .leading, spacing: 18) {
                        if device.capabilities.contains(.brightness) {
                            DashboardLightSliderSection(
                                title: "亮度",
                                valueText: "\(Int(brightness.rounded()))%",
                                value: brightness,
                                range: 1...100,
                                step: 1,
                                enabled: status.brightness != nil,
                                leadingIcon: "sun.min",
                                trailingIcon: "sun.max.fill",
                                tint: DashboardTheme.accent,
                                onChanged: onBrightnessChanged,
                                onCommit: onBrightnessCommit
                            )
                        }

                        if device.capabilities.contains(.colorTemperature) {
                            DashboardLightSliderSection(
                                title: "色温",
                                valueText: formatLightTemperature(colorTemperature, range: temperatureRange),
                                value: colorTemperature,
                                range: temperatureRange,
                                step: temperatureStep,
                                enabled: status.colorTemperature != nil,
                                leadingIcon: "sun.min.fill",
                                trailingIcon: "sun.max.fill",
                                tint: LinearGradient(
                                    colors: [DashboardTheme.power, Color(red: 0.98, green: 0.91, blue: 0.76), DashboardTheme.accent],
                                    startPoint: .leading,
                                    endPoint: .trailing
                                ),
                                onChanged: onTemperatureChanged,
                                onCommit: onTemperatureCommit
                            )
                        }

                        if device.capabilities.contains(.scene) {
                            VStack(alignment: .leading, spacing: 9) {
                                Text("场景")
                                    .font(.headline)
                                HStack(spacing: 8) {
                                    ForEach(1...sceneCount, id: \.self) { scene in
                                        Button {
                                            chooseScene(scene)
                                        } label: {
                                            HStack(spacing: 5) {
                                                Image(systemName: sceneIcon(scene))
                                                Text(sceneTitle(scene))
                                            }
                                            .font(.callout)
                                            .foregroundStyle(status.scene == scene ? DashboardTheme.accent : .primary)
                                            .padding(.horizontal, 11)
                                            .padding(.vertical, 9)
                                            .background(
                                                status.scene == scene
                                                    ? DashboardTheme.accentSoft
                                                    : Color.clear,
                                                in: Capsule()
                                            )
                                            .overlay {
                                                Capsule()
                                                    .stroke(
                                                        status.scene == scene
                                                            ? DashboardTheme.accent.opacity(0.25)
                                                            : DashboardTheme.panelStroke,
                                                        lineWidth: 1
                                                    )
                                            }
                                        }
                                        .buttonStyle(.plain)
                                    }
                                }
                            }
                        }
                    }
                    .frame(minWidth: 300, idealWidth: 360, maxWidth: 380, alignment: .leading)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var statusColor: Color {
        guard device.isAccountDevice else {
            let hasStatus = status.updatedAt != nil
                && (status.power != nil || status.brightness != nil || status.colorTemperature != nil)
            return status.error == nil && hasStatus ? DashboardTheme.online : .orange
        }
        switch device.accountConnectionState {
        case .online: return DashboardTheme.online
        case .checking: return DashboardTheme.accent
        case .pending, .unsupported, .failed: return .orange
        }
    }

    private var statusLabel: String {
        if device.isAccountDevice {
            return device.accountConnectionState.rawValue
        }
        return status.error == nil ? "在线" : "等待状态"
    }

    private func sceneTitle(_ scene: Int) -> String {
        ["专注", "阅读", "休闲", "夜灯", "睡眠", "彩光"][(scene - 1) % 6]
    }

    private func sceneIcon(_ scene: Int) -> String {
        ["sun.max", "book", "cup.and.saucer", "moon.stars", "bed.double", "sparkles"][(scene - 1) % 6]
    }
}

private struct DashboardLightSliderSection<Tint: ShapeStyle>: View {
    let title: String
    let valueText: String
    let value: Double
    let range: ClosedRange<Double>
    let step: Double
    let enabled: Bool
    let leadingIcon: String
    let trailingIcon: String
    let tint: Tint
    let onChanged: (Double) -> Void
    let onCommit: (Double) -> Void
    @State private var interactionValue: Double?

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack(alignment: .firstTextBaseline) {
                Text(title)
                    .font(.headline)
                Spacer()
                Text(valueText)
                    .font(.title3.weight(.semibold).monospacedDigit())
                    .foregroundStyle(DashboardTheme.accent)
            }

            HStack(spacing: 10) {
                Image(systemName: leadingIcon)
                    .foregroundStyle(.secondary)
                Slider(
                    value: Binding(
                        get: { interactionValue ?? value },
                        set: {
                            let adjusted = quantized($0)
                            interactionValue = adjusted
                            onChanged(adjusted)
                        }
                    ),
                    in: range,
                    onEditingChanged: { editing in
                        if editing {
                            interactionValue = value
                        } else {
                            let committed = quantized(interactionValue ?? value)
                            interactionValue = nil
                            onCommit(committed)
                        }
                    }
                )
                .tint(tint)
                Image(systemName: trailingIcon)
                    .foregroundStyle(DashboardTheme.accent)
            }
        }
        .disabled(!enabled)
        .opacity(enabled ? 1 : 0.48)
    }

    private func quantized(_ rawValue: Double) -> Double {
        let interval = max(step, Double.ulpOfOne)
        let steps = ((rawValue - range.lowerBound) / interval).rounded()
        let value = range.lowerBound + steps * interval
        return min(range.upperBound, max(range.lowerBound, value))
    }
}

private enum DashboardLightVisualKind: Hashable {
    case bulb
    case deskLamp

    var title: String {
        switch self {
        case .bulb: return "灯泡"
        case .deskLamp: return "台灯"
        }
    }

    var fallbackSymbol: String {
        switch self {
        case .bulb: return "lightbulb.fill"
        case .deskLamp: return "lamp.desk.fill"
        }
    }
}

private struct DashboardLightProductVisual: View {
    let kind: DashboardLightVisualKind
    let isOn: Bool
    let brightness: Double
    let displayColor: Color

    var body: some View {
        GitHubLightEffectView(
            kind: kind,
            isOn: isOn,
            brightness: brightness,
            displayColor: displayColor
        )
        .id(kind)
        .animation(.easeInOut(duration: 0.18), value: brightness)
        .animation(.easeInOut(duration: 0.18), value: displayColor)
        .animation(.easeInOut(duration: 0.18), value: isOn)
    }
}

private struct GitHubLightEffectView: NSViewRepresentable {
    let kind: DashboardLightVisualKind
    let isOn: Bool
    let brightness: Double
    let displayColor: Color

    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    func makeNSView(context: Context) -> WKWebView {
        let configuration = WKWebViewConfiguration()
        configuration.defaultWebpagePreferences.allowsContentJavaScript = true
        let webView = WKWebView(frame: .zero, configuration: configuration)
        webView.navigationDelegate = context.coordinator
        webView.setValue(false, forKey: "drawsBackground")
        webView.allowsMagnification = false
        webView.wantsLayer = true
        webView.layer?.backgroundColor = NSColor.clear.cgColor

        if let htmlURL = Bundle.main.url(
            forResource: kind == .bulb ? "github-bulb" : "github-desk-lamp",
            withExtension: "html",
            subdirectory: "LightEffects"
        ), let resourceURL = Bundle.main.resourceURL {
            webView.loadFileURL(htmlURL, allowingReadAccessTo: resourceURL)
        }

        return webView
    }

    func updateNSView(_ webView: WKWebView, context: Context) {
        context.coordinator.update(webView, script: stateScript)
    }

    private var stateScript: String {
        let nsColor = NSColor(displayColor).usingColorSpace(.deviceRGB)
            ?? NSColor(calibratedWhite: 1, alpha: 1)
        let red = Int((nsColor.redComponent * 255).rounded())
        let green = Int((nsColor.greenComponent * 255).rounded())
        let blue = Int((nsColor.blueComponent * 255).rounded())
        let normalizedBrightness = max(0, min(1, brightness / 100))
        return "window.setLightState && window.setLightState(\(isOn ? "true" : "false"), \(normalizedBrightness), \(red), \(green), \(blue));"
    }

    final class Coordinator: NSObject, WKNavigationDelegate {
        private var isReady = false
        private var pendingScript: String?

        func update(_ webView: WKWebView, script: String) {
            pendingScript = script
            guard isReady else { return }
            webView.evaluateJavaScript(script, completionHandler: nil)
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            isReady = true
            guard let pendingScript else { return }
            webView.evaluateJavaScript(pendingScript, completionHandler: nil)
        }
    }
}

private struct DashboardLightTemperaturePanel: View {
    let value: Double
    let range: ClosedRange<Double>
    let step: Double
    let presets: [(value: Double, title: String, subtitle: String)]
    let update: (Double) -> Void
    let commit: (Double) -> Void
    @State private var interactionValue: Double?

    var body: some View {
        DashboardPanel {
            VStack(alignment: .leading, spacing: 14) {
                HStack(alignment: .firstTextBaseline) {
                    VStack(alignment: .leading, spacing: 3) {
                        Label("色温", systemImage: "thermometer.sun")
                            .font(.headline)
                        Text("从暖光到冷光连续调节")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Text(formatLightTemperature(value, range: range))
                        .font(.title3.weight(.semibold).monospacedDigit())
                        .foregroundStyle(DashboardTheme.accent)
                }

                HStack(spacing: 12) {
                    Image(systemName: "sun.min.fill")
                        .foregroundStyle(DashboardTheme.power)
                    Slider(
                        value: Binding(
                            get: { interactionValue ?? value },
                            set: {
                                let adjusted = quantized($0)
                                interactionValue = adjusted
                                update(adjusted)
                            }
                        ),
                        in: range,
                        onEditingChanged: { editing in
                            if editing {
                                interactionValue = value
                            } else {
                                let committed = quantized(interactionValue ?? value)
                                interactionValue = nil
                                commit(committed)
                            }
                        }
                    )
                    .tint(
                        LinearGradient(
                            colors: [DashboardTheme.power, DashboardTheme.accent],
                            startPoint: .leading,
                            endPoint: .trailing
                        )
                    )
                    Image(systemName: "sun.max.fill")
                        .foregroundStyle(DashboardTheme.accent)
                }

                HStack(spacing: 10) {
                    ForEach(Array(presets.enumerated()), id: \.offset) { _, preset in
                        Button {
                            commit(preset.value)
                        } label: {
                            VStack(spacing: 4) {
                                Text(preset.title)
                                    .font(.callout.weight(.medium))
                                Text(preset.subtitle)
                                    .font(.caption.monospacedDigit())
                                    .foregroundStyle(.secondary)
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 9)
                            .background(
                                isSelected(preset.value)
                                    ? DashboardTheme.accentSoft
                                    : Color.clear,
                                in: RoundedRectangle(cornerRadius: 12, style: .continuous)
                            )
                            .overlay {
                                RoundedRectangle(cornerRadius: 12, style: .continuous)
                                    .stroke(
                                        isSelected(preset.value)
                                            ? DashboardTheme.accent.opacity(0.28)
                                            : DashboardTheme.panelStroke,
                                        lineWidth: 1
                                    )
                            }
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
    }

    private func isSelected(_ preset: Double) -> Bool {
        abs(value - preset) <= max(step * 2, range.upperBound > 1000 ? 150 : 5)
    }

    private func quantized(_ rawValue: Double) -> Double {
        let interval = max(step, Double.ulpOfOne)
        let steps = ((rawValue - range.lowerBound) / interval).rounded()
        let value = range.lowerBound + steps * interval
        return min(range.upperBound, max(range.lowerBound, value))
    }
}

private struct DashboardLightColorPanel: View {
    @Binding var color: Color
    let currentColor: Color
    let onChange: (Color) -> Void

    var body: some View {
        DashboardPanel {
            HStack(spacing: 14) {
                Circle()
                    .fill(currentColor)
                    .frame(width: 42, height: 42)
                    .overlay {
                        Circle().stroke(Color.white.opacity(0.8), lineWidth: 2)
                    }

                VStack(alignment: .leading, spacing: 3) {
                    Text("颜色")
                        .font(.headline)
                    Text("选择颜色后立即发送云端设置")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                Spacer()

                ColorPicker("", selection: $color, supportsOpacity: false)
                    .labelsHidden()
                    .frame(width: 44, height: 32)
                    .onChange(of: color) { _, newValue in
                        onChange(newValue)
                    }
            }
        }
    }
}

private struct DashboardLightScenePanel: View {
    let selectedScene: Int?
    let count: Int
    let choose: (Int) -> Void

    var body: some View {
        DashboardPanel {
            VStack(alignment: .leading, spacing: 12) {
                Label("快捷场景", systemImage: "sparkles")
                    .font(.headline)
                HStack(spacing: 8) {
                    ForEach(1...count, id: \.self) { scene in
                        Button {
                            choose(scene)
                        } label: {
                            VStack(spacing: 5) {
                                Image(systemName: sceneIcon(scene))
                                    .font(.system(size: 16, weight: .medium))
                                Text("场景 \(scene)")
                                    .font(.caption)
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 10)
                            .background(
                                selectedScene == scene
                                    ? DashboardTheme.accentSoft
                                    : Color.clear,
                                in: RoundedRectangle(cornerRadius: 12, style: .continuous)
                            )
                            .foregroundStyle(selectedScene == scene ? DashboardTheme.accent : .primary)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
    }

    private func sceneIcon(_ scene: Int) -> String {
        ["sunrise.fill", "book.fill", "moon.fill", "sparkles", "party.popper.fill", "leaf.fill"][(scene - 1) % 6]
    }
}

private struct LightExtraControls: View {
    @EnvironmentObject private var model: AppModel
    let device: MiioDevice
    let status: DeviceStatus

    var body: some View {
        LazyVGrid(
            columns: [GridItem(.adaptive(minimum: 145), spacing: 10)],
            spacing: 10
        ) {
            if device.capabilities.contains(.ambientLight) {
                DashboardLightFeatureButton(title: "环境灯", icon: "lightbulb.2", isOn: status.ambientLight) {
                    guard let value = status.ambientLight else { return }
                    model.setAmbientLight(!value)
                }
            }
            if device.capabilities.contains(.eyeCare) {
                DashboardLightFeatureButton(title: "护眼模式", icon: "eye", isOn: status.eyeCare) {
                    guard let value = status.eyeCare else { return }
                    model.setEyeCare(!value)
                }
            }
            if device.capabilities.contains(.smartNightLight) {
                DashboardLightFeatureButton(title: "夜灯", icon: "moon.stars", isOn: status.smartNightLight) {
                    guard let value = status.smartNightLight else { return }
                    model.setSmartNightLight(!value)
                }
            }
            if device.capabilities.contains(.automaticColorTemperature) {
                DashboardLightFeatureButton(title: "自动色温", icon: "wand.and.stars", isOn: status.automaticColorTemperature) {
                    guard let value = status.automaticColorTemperature else { return }
                    model.setAutomaticColorTemperature(!value)
                }
            }
            if device.capabilities.contains(.motionDetection) {
                DashboardLightFeatureButton(title: "人体感应", icon: "figure.wave", isOn: status.motionDetection) {
                    guard let value = status.motionDetection else { return }
                    model.setMotionDetection(!value)
                }
            }
            if device.capabilities.contains(.childLock) {
                DashboardLightFeatureButton(title: "童锁", icon: "lock", isOn: status.childLock) {
                    guard let value = status.childLock else { return }
                    model.setChildLock(!value)
                }
            }
        }
    }
}

private struct DashboardLightFeatureButton: View {
    let title: String
    let icon: String
    let isOn: Bool?
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 9) {
                HStack {
                    Image(systemName: icon)
                        .font(.system(size: 17, weight: .medium))
                        .foregroundStyle(isOn == true ? DashboardTheme.accent : .secondary)
                    Spacer()
                    Image(systemName: isOn == true ? "checkmark.circle.fill" : "circle")
                        .font(.system(size: 15, weight: .medium))
                        .foregroundStyle(isOn == true ? DashboardTheme.accent : .secondary.opacity(0.7))
                }
                Text(title)
                    .font(.callout.weight(.medium))
                Text(featureStateLabel)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, minHeight: 72, alignment: .leading)
            .padding(12)
            .background(
                isOn == true ? DashboardTheme.accentSoft : Color.clear,
                in: RoundedRectangle(cornerRadius: 14, style: .continuous)
            )
            .overlay {
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .stroke(
                        isOn == true ? DashboardTheme.accent.opacity(0.25) : DashboardTheme.panelStroke,
                        lineWidth: 1
                    )
            }
        }
        .buttonStyle(.plain)
        .disabled(isOn == nil)
        .opacity(isOn == nil ? 0.55 : 1)
    }

    private var featureStateLabel: String {
        switch isOn {
        case true: return "已开启"
        case false: return "已关闭"
        case nil: return "等待状态"
        }
    }
}

private struct DashboardSpeakerControl: View {
    @EnvironmentObject private var model: AppModel
    let device: MiioDevice

    var body: some View {
        DashboardPanel(fillsHeight: true) {
            VStack(spacing: 28) {
                Spacer(minLength: 0)

                ZStack {
                    Circle()
                        .fill(DashboardTheme.accentSoft)
                        .frame(width: 156, height: 156)
                    Circle()
                        .stroke(DashboardTheme.accent.opacity(0.12), lineWidth: 1)
                        .frame(width: 184, height: 184)
                    Image(systemName: device.status.playing == true ? "waveform.circle.fill" : "hifispeaker.fill")
                        .font(.system(size: 76, weight: .light))
                        .foregroundStyle(DashboardTheme.accent)
                }

                VStack(spacing: 5) {
                    Text(device.status.playing == true ? "正在播放" : "已暂停")
                        .font(.title2.weight(.semibold))
                    Text(device.status.volume.map { "音量 \(Int($0.rounded()))%" } ?? "等待音量状态")
                        .font(.callout.monospacedDigit())
                        .foregroundStyle(.secondary)
                }

                HStack(spacing: 22) {
                    DashboardMediaButton(systemName: "backward.end.fill", size: 54) {
                        model.skipTrack(forward: false)
                    }
                    DashboardMediaButton(
                        systemName: device.status.playing == true ? "pause.fill" : "play.fill",
                        size: 76,
                        prominent: true
                    ) {
                        model.togglePlayback()
                    }
                    DashboardMediaButton(systemName: "forward.end.fill", size: 54) {
                        model.skipTrack(forward: true)
                    }
                }

                HStack(spacing: 18) {
                    DashboardMediaButton(systemName: "speaker.minus.fill", size: 46) {
                        model.changeVolume(by: -5)
                    }
                    VStack(spacing: 7) {
                        Text("音量")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Text(device.status.volume.map { "\(Int($0.rounded()))%" } ?? "—")
                            .font(.title3.weight(.semibold).monospacedDigit())
                    }
                    .frame(width: 104)
                    DashboardMediaButton(systemName: "speaker.plus.fill", size: 46) {
                        model.changeVolume(by: 5)
                    }
                }

                Spacer(minLength: 0)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .disabled(model.isBusy)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

private struct DashboardMediaButton: View {
    let systemName: String
    let size: CGFloat
    var prominent = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: size * 0.34, weight: .semibold))
                .foregroundStyle(prominent ? Color.white : DashboardTheme.accent)
                .frame(width: size, height: size)
                .background(prominent ? DashboardTheme.accent : DashboardTheme.accentSoft, in: Circle())
                .overlay {
                    if !prominent {
                        Circle().stroke(DashboardTheme.accent.opacity(0.16), lineWidth: 1)
                    }
                }
        }
        .buttonStyle(.plain)
    }
}

private struct DashboardSensorStatus: View {
    @EnvironmentObject private var model: AppModel
    let device: MiioDevice

    var body: some View {
        DashboardPanel(fillsHeight: true) {
            VStack(alignment: .leading, spacing: 20) {
                HStack(alignment: .top, spacing: 14) {
                    DeviceGlyph(device: device, size: 34)
                        .frame(width: 58, height: 52)

                    VStack(alignment: .leading, spacing: 4) {
                        Text(device.name)
                            .font(.system(size: 27, weight: .semibold, design: .rounded))
                            .lineLimit(1)
                        Text(device.model ?? device.status.model ?? device.discoveredType ?? "型号未知")
                            .font(.callout)
                            .foregroundStyle(.secondary)
                        HStack(spacing: 7) {
                            Circle()
                                .fill(DashboardTheme.online)
                                .frame(width: 8, height: 8)
                            Text(device.isAccountDevice ? device.accountConnectionState.rawValue : "在线")
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                        }
                    }

                    Spacer(minLength: 10)

                    if let power = device.status.power {
                        DashboardPowerToggle(
                            isOn: power,
                            enabled: !model.isBusy
                        ) {
                            model.togglePower()
                        }
                    }
                }

                HStack(spacing: 10) {
                    Image(systemName: comfortColor == DashboardTheme.online ? "face.smiling" : "exclamationmark.circle")
                        .font(.title3)
                    Text(comfortSummary)
                        .font(.callout.weight(.semibold))
                    Spacer()
                }
                .foregroundStyle(comfortColor)
                .padding(.horizontal, 15)
                .padding(.vertical, 12)
                .background(comfortColor.opacity(0.09), in: RoundedRectangle(cornerRadius: 14, style: .continuous))

                HStack(spacing: 18) {
                    DashboardSensorReadout(
                        title: "温度",
                        value: device.status.temperature,
                        unit: "°C",
                        icon: "thermometer.medium",
                        tint: DashboardTheme.sensorTemperature,
                        range: 0...40,
                        scaleLabels: ("0°", "40°")
                    )
                    DashboardSensorReadout(
                        title: "湿度",
                        value: device.status.humidity,
                        unit: "%",
                        icon: "humidity",
                        tint: DashboardTheme.sensorHumidity,
                        range: 0...100,
                        scaleLabels: ("干燥", "潮湿")
                    )
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)

                HStack(spacing: 0) {
                    DashboardSensorStatusMetric(
                        title: "电池电量",
                        value: device.status.batteryLevel.map { "\(Int($0.rounded()))%" } ?? "—",
                        icon: device.status.batteryLevel.map(batteryIcon(for:)) ?? "battery.100",
                        tint: DashboardTheme.online
                    )
                    Divider()
                        .frame(height: 42)
                        .padding(.horizontal, 16)
                    DashboardSensorStatusMetric(
                        title: "连接方式",
                        value: model.connectionRoute(for: device) == .cloudMIoT ? "米家云端" : model.connectionRoute(for: device).rawValue,
                        icon: "antenna.radiowaves.left.and.right",
                        tint: DashboardTheme.accent
                    )
                    Divider()
                        .frame(height: 42)
                        .padding(.horizontal, 16)
                    DashboardSensorStatusMetric(
                        title: "最后更新",
                        value: device.status.updatedAt.map(DashboardDateFormatter.string(from:)) ?? "—",
                        icon: "clock",
                        tint: DashboardTheme.accent
                    )
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 12)
                .padding(.vertical, 11)
                .background(DashboardTheme.accent.opacity(0.035), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var comfortSummary: String {
        guard let temperature = device.status.temperature,
              let humidity = device.status.humidity else {
            return "等待完整环境数据"
        }
        if humidity < 30 { return "空气偏干 · 建议适度补湿" }
        if humidity > 70 { return "空气偏湿 · 建议加强通风" }
        if temperature < 18 { return "室内偏冷 · 注意保暖" }
        if temperature > 28 { return "室内偏热 · 可适度降温" }
        return "体感舒适 · 温湿度处于宜居范围"
    }

    private var comfortColor: Color {
        guard let temperature = device.status.temperature,
              let humidity = device.status.humidity else {
            return .secondary
        }
        if humidity < 30 || humidity > 70 || temperature < 18 || temperature > 28 {
            return .orange
        }
        return DashboardTheme.online
    }

    private func batteryIcon(for value: Double) -> String {
        switch value {
        case ..<10: return "battery.0"
        case ..<35: return "battery.25"
        case ..<65: return "battery.50"
        case ..<90: return "battery.75"
        default: return "battery.100"
        }
    }
}

private struct DashboardSensorStatusMetric: View {
    let title: String
    let value: String
    let icon: String
    let tint: Color

    var body: some View {
        HStack(spacing: 9) {
            Image(systemName: icon)
                .font(.system(size: 19, weight: .medium))
                .foregroundStyle(tint)
                .frame(width: 26)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Text(value)
                    .font(.callout.weight(.semibold).monospacedDigit())
                    .lineLimit(1)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct DashboardSensorReadout: View {
    let title: String
    let value: Double?
    let unit: String
    let icon: String
    let tint: Color
    let range: ClosedRange<Double>
    let scaleLabels: (String, String)

    private var progress: CGFloat {
        guard let value else { return 0 }
        let span = max(0.001, range.upperBound - range.lowerBound)
        let normalized = (value - range.lowerBound) / span
        return CGFloat(min(1, max(0, normalized)))
    }

    var body: some View {
        VStack(spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: icon)
                    .foregroundStyle(tint)
                Text(title)
                    .font(.callout.weight(.medium))
                    .foregroundStyle(.secondary)
                Circle()
                    .fill(tint.opacity(value == nil ? 0.25 : 0.9))
                    .frame(width: 6, height: 6)
            }

            ZStack {
                Circle()
                    .trim(from: 0.18, to: 0.82)
                    .stroke(tint.opacity(0.14), style: StrokeStyle(lineWidth: 8, lineCap: .round))
                    .rotationEffect(.degrees(90))
                Circle()
                    .trim(from: 0.18, to: max(0.19, 0.18 + 0.64 * progress))
                    .stroke(
                        LinearGradient(
                            colors: [tint.opacity(0.62), tint],
                            startPoint: .bottomLeading,
                            endPoint: .topTrailing
                        ),
                        style: StrokeStyle(lineWidth: 8, lineCap: .round)
                    )
                    .rotationEffect(.degrees(90))

                GeometryReader { proxy in
                    Circle()
                        .fill(Color.white)
                        .frame(width: 16, height: 16)
                        .shadow(color: .black.opacity(0.13), radius: 3, y: 1)
                        .position(knobPosition(in: proxy.size))
                        .opacity(value == nil ? 0 : 1)
                }

                VStack(spacing: 2) {
                    Text(value.map { String(format: "%.1f", $0) } ?? "—")
                        .font(.system(size: 37, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                    Text(unit)
                        .font(.callout.weight(.medium))
                        .foregroundStyle(.secondary)
                }
            }
            .frame(width: 216, height: 216)

            Text(comfortLabel)
                .font(.caption.weight(.medium))
                .foregroundStyle(comfortColor)
                .padding(.horizontal, 11)
                .padding(.vertical, 5)
                .background(comfortColor.opacity(0.10), in: Capsule())

            HStack {
                Text(scaleLabels.0)
                Spacer()
                Text(scaleLabels.1)
            }
            .font(.caption2)
            .foregroundStyle(.tertiary)
            .frame(width: 216)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(.vertical, 8)
    }

    private var comfortLabel: String {
        guard let value else { return "等待状态" }
        if title == "湿度" {
            if value < 30 { return "偏干" }
            if value > 70 { return "偏湿" }
        } else {
            if value < 18 { return "偏冷" }
            if value > 28 { return "偏热" }
        }
        return "体感舒适"
    }

    private var comfortColor: Color {
        comfortLabel == "体感舒适" ? DashboardTheme.online : .orange
    }

    private func knobPosition(in size: CGSize) -> CGPoint {
        let radius = min(size.width, size.height) / 2 - 8
        let angle = (0.18 + 0.64 * Double(progress)) * Double.pi * 2 + Double.pi / 2
        return CGPoint(
            x: size.width / 2 + CGFloat(cos(angle)) * radius,
            y: size.height / 2 + CGFloat(sin(angle)) * radius
        )
    }
}

private struct DashboardGenericControl: View {
    @EnvironmentObject private var model: AppModel
    let device: MiioDevice

    var body: some View {
        DashboardPanel(fillsHeight: true) {
            VStack(spacing: 20) {
                Spacer(minLength: 0)
                ZStack {
                    Circle()
                        .fill(DashboardTheme.accentSoft)
                        .frame(width: 132, height: 132)
                    Image(systemName: dashboardIconName(for: device))
                        .font(.system(size: 58, weight: .light))
                        .foregroundStyle(DashboardTheme.accent)
                }
                Text(device.profile.hint)
                    .font(.title2.weight(.semibold))
                    .multilineTextAlignment(.center)
                Label(
                    model.connectionRoute(for: device) == .cloudMIoT ? "米家云端连接" : model.connectionRoute(for: device).rawValue,
                    systemImage: "cloud"
                )
                .font(.callout)
                .foregroundStyle(.secondary)

                if device.capabilities.contains(.power) {
                    Button {
                        model.togglePower()
                    } label: {
                        Label(device.status.power == true ? "关闭设备" : "开启设备", systemImage: "power")
                            .font(.headline)
                            .frame(minWidth: 150)
                            .padding(.vertical, 8)
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
                    .disabled(device.status.power == nil || model.isBusy)
                } else {
                    Label("该设备当前没有可写控制项", systemImage: "info.circle")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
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
                        if let power = device.status.loadPower, power.isFinite {
                            DashboardPowerPanel(power: power)
                        }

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
                            DashboardInspectorPanel(title: "灯具摘要") {
                                HStack(spacing: 12) {
                                    Circle()
                                        .fill(lightColor(for: device))
                                        .frame(width: 34, height: 34)
                                        .overlay {
                                            Image(systemName: dashboardLightVisualKind(for: device).fallbackSymbol)
                                                .font(.system(size: 14, weight: .medium))
                                                .foregroundStyle(.white.opacity(0.9))
                                        }
                                    VStack(alignment: .leading, spacing: 3) {
                                        Text(device.status.power == true ? "正在发光" : "灯具已关闭")
                                            .font(.callout.weight(.medium))
                                        Text(device.status.brightness.map { "亮度 \(Int($0.rounded()))%" } ?? "亮度—")
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                    }
                                    Spacer(minLength: 0)
                                    Text(lightTemperatureText(for: device))
                                        .font(.callout.weight(.semibold).monospacedDigit())
                                        .foregroundStyle(DashboardTheme.accent)
                                }
                                if device.status.scene != nil {
                                    Divider()
                                    DashboardInspectorRow(
                                        title: "当前场景",
                                        value: "场景 \(device.status.scene ?? 0)",
                                        icon: "sparkles"
                                    )
                                }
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
                            DashboardInspectorPanel(title: "环境摘要") {
                                HStack(spacing: 10) {
                                    DashboardInspectorMetric(
                                        title: "温度",
                                        value: device.status.temperature.map { String(format: "%.1f℃", $0) } ?? "—",
                                        icon: "thermometer.medium",
                                        tint: DashboardTheme.sensorTemperature
                                    )
                                    DashboardInspectorMetric(
                                        title: "湿度",
                                        value: device.status.humidity.map { String(format: "%.1f%%", $0) } ?? "—",
                                        icon: "humidity",
                                        tint: DashboardTheme.sensorHumidity
                                    )
                                }
                                if let batteryLevel = device.status.batteryLevel {
                                    Divider()
                                    HStack(spacing: 8) {
                                        Image(systemName: "battery.100")
                                            .foregroundStyle(DashboardTheme.online)
                                        Text("电池")
                                            .font(.callout)
                                        Spacer()
                                        Text("\(Int(batteryLevel.rounded()))%")
                                            .font(.callout.weight(.semibold).monospacedDigit())
                                            .foregroundStyle(DashboardTheme.online)
                                    }
                                }
                            }
                        }
                    }

                    DashboardInspectorConnectionPanel(
                        device: device,
                        route: model.connectionRoute(for: device)
                    )
                    DashboardInspectorDeviceInfoPanel(device: device)
                }
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 22)
        }
        .background(DashboardTheme.canvas)
    }

    private var lastUpdatedText: String {
        guard let updatedAt = device?.status.updatedAt else { return "尚未更新设备状态" }
        return "最后更新 " + DashboardDateFormatter.string(from: updatedAt)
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

    private func lightColor(for device: MiioDevice) -> Color {
        if let color = colorFromRGB(device.status.rgb) {
            return color
        }
        let range = device.cloudColorTemperatureRange.map {
            $0.minimum...$0.maximum
        } ?? (device.profile == .yeelight ? 2700...6500 : 1...100)
        let value = device.status.colorTemperature ?? (range.upperBound > 1000 ? 4000 : 50)
        return lightTemperatureColor(value, range: range)
    }
}

private func hasSensorReadings(_ device: MiioDevice) -> Bool {
    device.status.temperature != nil
        || device.status.humidity != nil
        || device.status.batteryLevel != nil
}

private func dashboardLightVisualKind(for device: MiioDevice) -> DashboardLightVisualKind {
    let identifiers = [
        device.model,
        device.status.model,
        device.discoveredType,
        device.name
    ]
    .compactMap { $0?.lowercased() }
    .joined(separator: " ")

    if device.profile == .philipsBulb || device.profile == .philipsWhiteBulb {
        return .bulb
    }
    if device.profile == .philipsEyecare || device.profile == .philipsRWRead {
        return .deskLamp
    }
    if ["bulb", "mbulb", "hbulb", "candle", "light-bulb", "light.bulb", "灯泡", "球泡"].contains(where: { identifiers.contains($0) }) {
        return .bulb
    }
    return .deskLamp
}

private func formatLightTemperature(_ value: Double, range: ClosedRange<Double>) -> String {
    range.upperBound > 1000
        ? "\(Int(value.rounded()))K"
        : "\(Int(value.rounded()))%"
}

private func colorFromRGB(_ value: String?) -> Color? {
    guard let value else { return nil }
    let hex = value
        .trimmingCharacters(in: .whitespacesAndNewlines)
        .replacingOccurrences(of: "#", with: "")
    guard hex.count == 6, let number = Int(hex, radix: 16) else { return nil }
    return Color(
        nsColor: NSColor(
            calibratedRed: CGFloat((number >> 16) & 0xFF) / 255,
            green: CGFloat((number >> 8) & 0xFF) / 255,
            blue: CGFloat(number & 0xFF) / 255,
            alpha: 1
        )
    )
}

private func lightTemperatureColor(_ value: Double, range: ClosedRange<Double>) -> Color {
    let span = max(0.001, range.upperBound - range.lowerBound)
    let progress = min(1, max(0, (value - range.lowerBound) / span))
    let warm = (red: 1.00, green: 0.66, blue: 0.30)
    let neutral = (red: 1.00, green: 0.94, blue: 0.82)
    let cool = (red: 0.80, green: 0.89, blue: 1.00)

    func mix(
        _ start: (red: Double, green: Double, blue: Double),
        _ end: (red: Double, green: Double, blue: Double),
        amount: Double
    ) -> (red: Double, green: Double, blue: Double) {
        (
            red: start.red + (end.red - start.red) * amount,
            green: start.green + (end.green - start.green) * amount,
            blue: start.blue + (end.blue - start.blue) * amount
        )
    }

    let rgb: (red: Double, green: Double, blue: Double)
    if progress <= 0.5 {
        rgb = mix(warm, neutral, amount: progress * 2)
    } else {
        rgb = mix(neutral, cool, amount: (progress - 0.5) * 2)
    }
    return Color(red: rgb.red, green: rgb.green, blue: rgb.blue)
}

private struct DashboardPowerPanel: View {
    let power: Double

    var body: some View {
        DashboardInspectorPanel(title: "实时功率") {
            HStack(alignment: .firstTextBaseline, spacing: 9) {
                Image(systemName: "bolt.fill")
                    .font(.title2)
                    .foregroundStyle(DashboardTheme.power)
                Text(String(format: "%.1f W", power))
                    .font(.system(size: 30, weight: .semibold, design: .rounded))
                    .monospacedDigit()
            }
        }
    }
}

private struct DashboardInspectorConnectionPanel: View {
    let device: MiioDevice
    let route: DeviceConnectionRoute

    private var statusTitle: String {
        if device.status.error != nil {
            return "状态读取失败"
        }
        if device.isAccountDevice {
            return device.accountConnectionState.rawValue
        }
        return device.status.updatedAt == nil ? "等待状态" : "在线"
    }

    private var detailText: String {
        switch route {
        case .cloudMIoT:
            return "状态和控制均通过米家云端执行"
        case .localMIoT, .legacyMiio:
            return "本地通道当前未启用"
        case .unavailable:
            return device.accountAvailability ?? "请刷新设备状态或重新登录米家账号"
        }
    }

    var body: some View {
        DashboardInspectorPanel(title: "连接状态") {
            DashboardInspectorRow(
                title: "状态",
                value: statusTitle,
                icon: "circle.fill"
            )
            Divider()
            DashboardInspectorRow(
                title: "连接方式",
                value: route.rawValue,
                icon: "network"
            )
            Text(detailText)
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

private struct DashboardInspectorDeviceInfoPanel: View {
    let device: MiioDevice

    private var modelText: String {
        device.model ?? device.status.model ?? device.discoveredType ?? "未知"
    }

    var body: some View {
        DashboardInspectorPanel(title: "设备信息") {
            DashboardInspectorRow(
                title: "型号",
                value: modelText,
                icon: "barcode.viewfinder"
            )
            Divider()
            DashboardInspectorRow(
                title: "设备类型",
                value: device.profile.displayName,
                icon: "cube"
            )
            Divider()
            DashboardInspectorRow(
                title: "已识别控制",
                value: "\(device.capabilities.count) 项",
                icon: "slider.horizontal.3"
            )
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
        .background(DashboardTheme.surface, in: RoundedRectangle(cornerRadius: 17, style: .continuous))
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

private struct DashboardInspectorMetric: View {
    let title: String
    let value: String
    let icon: String
    let tint: Color

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            Image(systemName: icon)
                .foregroundStyle(tint)
            Text(title)
                .font(.caption)
                .foregroundStyle(.secondary)
            Text(value)
                .font(.callout.weight(.semibold).monospacedDigit())
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(10)
        .background(tint.opacity(0.08), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }
}

private struct DashboardDeviceChecking: View {
    var body: some View {
        DashboardPanel(fillsHeight: true) {
            VStack(spacing: 15) {
                ProgressView()
                    .controlSize(.large)
                Text("正在确认米家云端状态")
                    .font(.title3.weight(.semibold))
                Text("无需逐台点击设备")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

private struct DashboardDeviceError: View {
    @EnvironmentObject private var model: AppModel
    let device: MiioDevice
    let message: String
    let openCloudLogin: () -> Void

    var body: some View {
        DashboardPanel(fillsHeight: true) {
            VStack(alignment: .center, spacing: 14) {
                Spacer(minLength: 0)
                Image(systemName: "exclamationmark.triangle")
                    .font(.system(size: 42, weight: .light))
                    .foregroundStyle(.orange)
                Label(message, systemImage: "exclamationmark.triangle")
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(.orange)
                    .multilineTextAlignment(.center)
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
                    .multilineTextAlignment(.center)
                Spacer(minLength: 0)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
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
    let fillsHeight: Bool
    let content: Content

    init(fillsHeight: Bool = false, @ViewBuilder content: () -> Content) {
        self.fillsHeight = fillsHeight
        self.content = content()
    }

    var body: some View {
        content
            .padding(22)
            .frame(
                maxWidth: .infinity,
                maxHeight: fillsHeight ? .infinity : nil,
                alignment: .topLeading
            )
            .background(DashboardTheme.surface, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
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
        || device.capabilities.contains(.color)
        || device.capabilities.contains(.scene)
        || device.capabilities.contains(.ambientLight)
        || device.capabilities.contains(.eyeCare)
        || device.capabilities.contains(.motionDetection)
        || device.capabilities.contains(.childLock) {
        return dashboardLightVisualKind(for: device).fallbackSymbol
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
        return dashboardLightVisualKind(for: device).fallbackSymbol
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
