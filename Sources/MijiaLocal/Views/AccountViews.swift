import AppKit
import SwiftUI

struct DeviceConfigurationSheet: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                HStack(alignment: .top) {
                    VStack(alignment: .leading, spacing: 5) {
                        Text("设备设置")
                            .font(.title2.weight(.semibold))
                        Text(model.selectedDevice?.name ?? "尚未选择设备")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button("关闭") { dismiss() }
                }

                GroupBox("米家云端连接") {
                    VStack(alignment: .leading, spacing: 12) {
                        Label("本版本只使用米家云端", systemImage: "cloud.fill")
                            .font(.headline)
                        Text("不读取局域网 IP，不使用本地 token，也不会调用旧版本地协议。请在“账号登录”中用二维码登录，设备会自动出现在设备栏。")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Text("登录后会自动逐台按每个型号的公开 MIoT 实例核对属性、值域和动作；找不到真实定义时不会发送猜测命令。")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    .padding(.vertical, 4)
                }

                if let device = model.selectedDevice {
                    GroupBox("当前状态") {
                        VStack(alignment: .leading, spacing: 8) {
                            if let error = device.status.error {
                                Label(error, systemImage: "exclamationmark.triangle")
                                    .foregroundStyle(.orange)
                            } else if device.status.updatedAt != nil {
                                Label("已读取到最近一次米家云端状态", systemImage: "checkmark.circle")
                                    .foregroundStyle(.green)
                            } else {
                                Label("设备尚未返回状态", systemImage: "questionmark.circle")
                                    .foregroundStyle(.secondary)
                            }
                            Text("运行方式：米家云端唯一连接。登录记忆只保存二维码会话到 macOS 钥匙串，不保存密码或本地 token。")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        .padding(.vertical, 4)
                    }
                }
            }
            .padding(24)
        }
        .frame(width: 700, height: 560)
    }
}

struct CloudLoginView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @State private var locale = "cn"
    @State private var rememberLogin = true

    private let localeOptions = [
        ("all", "全部地区"),
        ("cn", "中国大陆"),
        ("sg", "新加坡"),
        ("us", "美国"),
        ("de", "德国"),
        ("ru", "俄罗斯"),
        ("i2", "其他地区")
    ]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                HStack {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("米家账号登录")
                            .font(.title2.weight(.semibold))
                        Text("只通过米家云端读取设备和下发已核对的 MIoT 控制命令。")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                        if let summary = model.storedCloudAccountSummary {
                            Text("本机已记录：\(summary)")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                    Spacer()
                    Button("关闭") { dismiss() }
                }

                qrLoginPanel

                if model.hasRememberedCloudSession {
                    GroupBox("登录记忆") {
                        HStack(alignment: .top, spacing: 12) {
                            Label("已记住米家二维码登录会话", systemImage: "key.fill")
                                .foregroundStyle(.green)
                            Spacer(minLength: 12)
                            Button("重新读取设备") {
                                model.reloadRememberedCloudDevices()
                            }
                            .disabled(model.isCloudBusy || model.isCloudQRBusy)
                            Button("清除登录记忆") {
                                model.clearCloudSession()
                            }
                            .foregroundStyle(.red)
                            .disabled(model.isCloudBusy || model.isCloudQRBusy)
                        }
                        Text("会话失效时会自动清除；清除后需要再次用米家 App 扫码确认。")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }

                Text(model.cloudNotice)
                    .font(.caption)
                    .foregroundStyle(.secondary)

                if !model.cloudDevices.isEmpty {
                    Text("账号设备（主界面也会显示全部账号设备）")
                        .font(.headline)
                    List(model.cloudDevices) { device in
                        HStack(spacing: 12) {
                            Image(systemName: "powerplug.fill")
                                .foregroundStyle(device.supportsCloudControl ? Color.accentColor : Color.secondary)
                            VStack(alignment: .leading, spacing: 3) {
                                Text(device.name)
                                Text(device.model.isEmpty ? "型号未知" : device.model)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                Text(model.accountDevice(for: device.id)?.accountAvailability ?? device.cloudAvailabilityDescription)
                                    .font(.caption2)
                                    .foregroundStyle(device.supportsCloudControl ? Color.secondary : Color.orange)
                            }
                            Spacer()
                            if let current = model.accountDevice(for: device.id) {
                                Text(current.accountConnectionState.rawValue)
                                    .font(.caption.weight(.medium))
                                    .foregroundStyle(connectionStateColor(current.accountConnectionState))
                            } else {
                                Text(device.supportsCloudControl ? "待确认" : "缺少型号")
                                    .font(.caption.weight(.medium))
                                    .foregroundStyle(device.supportsCloudControl ? Color.accentColor : Color.orange)
                            }
                        }
                        .padding(.vertical, 4)
                    }
                    .frame(minHeight: 100, maxHeight: 190)
                    .listStyle(.inset)
                }

                Text("主界面只显示该账号返回的设备；未完成接口核对的设备不会发送控制命令。登录记忆只保存二维码会话，不保存账号密码。")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(24)
        .frame(width: 700, height: 680)
        .onAppear {
            locale = model.storedCloudRegion
        }
    }

    private var qrLoginPanel: some View {
        GroupBox("推荐：二维码免密登录") {
            VStack(alignment: .leading, spacing: 12) {
                Text("不用在本应用输入小米账号密码。点击后显示二维码，用手机米家 App 扫描并确认；确认完成后，应用会读取设备列表。")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)

                Picker("设备地区", selection: $locale) {
                    ForEach(localeOptions, id: \.0) { option in
                        Text(option.1).tag(option.0)
                    }
                }

                Toggle("记住本次登录（仅保存二维码会话到 macOS 钥匙串）", isOn: $rememberLogin)
                    .toggleStyle(.checkbox)

                HStack(alignment: .top, spacing: 18) {
                    if let data = model.cloudQRImageData, let image = NSImage(data: data) {
                        Image(nsImage: image)
                            .resizable()
                            .interpolation(.none)
                            .aspectRatio(contentMode: .fit)
                            .frame(width: 240, height: 240)
                            .background(.white)
                            .clipShape(RoundedRectangle(cornerRadius: 8))
                            .overlay {
                                RoundedRectangle(cornerRadius: 8)
                                    .stroke(.quaternary, lineWidth: 1)
                            }
                    } else {
                        RoundedRectangle(cornerRadius: 8)
                            .fill(.quaternary.opacity(0.35))
                            .frame(width: 240, height: 240)
                            .overlay {
                                VStack(spacing: 8) {
                                    Image(systemName: "qrcode")
                                        .font(.system(size: 42))
                                        .foregroundStyle(.secondary)
                                    Text("点击右侧获取二维码")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                            }
                    }

                    VStack(alignment: .leading, spacing: 10) {
                        Button("获取二维码并登录") {
                            model.startCloudQRLogin(locale: locale, rememberSession: rememberLogin)
                        }
                        .buttonStyle(.borderedProminent)
                        .disabled(model.isCloudQRBusy || model.isCloudBusy)

                        if model.isRestoringCloudSession {
                            ProgressView("恢复登录记忆…")
                                .controlSize(.small)
                        } else if model.isCloudQRBusy {
                            ProgressView("等待扫码确认…")
                                .controlSize(.small)
                        }

                        Text("二维码由小米账号服务生成；本应用不保存账号密码。登录完成后，应用只通过米家云端读取账号设备列表和已核对的 MIoT 控制项。")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)

                        if model.isCloudQRBusy {
                            Button("取消本次登录") {
                                model.cancelCloudQRLogin()
                            }
                        }
                    }
                    .frame(maxWidth: 260, alignment: .leading)
                }
            }
            .padding(.vertical, 4)
        }
    }

    private func connectionStateColor(_ state: DeviceAccountConnectionState) -> Color {
        switch state {
        case .online: return .green
        case .checking: return .accentColor
        case .pending, .unsupported, .failed: return .orange
        }
    }

}
