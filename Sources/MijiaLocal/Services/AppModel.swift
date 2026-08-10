import Combine
import Foundation

private struct CloudStatusFallback {
    let session: CloudQRSession
    let region: String
    let deviceID: String
    let model: String?
    let profile: DeviceProfile
    let spec: CloudMIoTSpec?
}

private struct CloudDeviceConfirmationOutcome {
    let deviceID: String
    let spec: CloudMIoTSpec?
    let status: DeviceStatus?
    let state: DeviceAccountConnectionState
    let message: String?
    let sessionInvalid: Bool
}

@MainActor
final class AppModel: ObservableObject {
    static let shared = AppModel()

    @Published var devices: [MiioDevice] = []
    @Published var selectedDeviceID: String?
    @Published private(set) var connectionRoutes: [String: DeviceConnectionRoute] = [:]
    @Published private(set) var isAccountScoped = false
    @Published private(set) var isRefreshing = false
    @Published private(set) var isControlling = false
    @Published private(set) var controlFailureRevision = 0
    @Published private(set) var controlFailureDeviceID: String?
    @Published var notice = "请使用二维码登录米家账号…"
    @Published var cloudDevices: [CloudDeviceInfo] = []
    @Published var isCloudBusy = false
    @Published var cloudNotice = "登录后从米家账号读取设备列表；账号密码不会保存。"
    @Published var cloudQRImageData: Data?
    @Published var isCloudQRBusy = false
    @Published private(set) var isRestoringCloudSession = false
    @Published private(set) var hasRememberedCloudSession = false
    @Published private(set) var cloudNeedsRelogin = false
    private let cloudAccountStore = CloudAccountStore()
    private let keychainStore = KeychainStore()
    private let widgetState = WidgetStateStore()
    private var refreshGeneration = 0
    private var cloudSessionGeneration = 0
    private var cloudQRClient: XiaomiCloudQRClient?
    private var cloudSession: CloudQRSession?
    private var cloudSpecs: [String: CloudMIoTSpec] = [:]
    private var refreshPendingAfterControl = false

    private init() {
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.restoreRememberedCloudSession()
        }
    }

    /// Kept as a compatibility-facing aggregate for views that need to disable
    /// global actions. Device controls use `isControlling` so a manual status
    /// refresh does not make an explicit command wait indefinitely.
    var isBusy: Bool {
        isRefreshing || isControlling
    }

    var visibleDevices: [MiioDevice] {
        devices.filter { !$0.status.connectionFailed }
    }

    var hiddenConnectionFailureCount: Int {
        devices.count - visibleDevices.count
    }

    var selectedDevice: MiioDevice? {
        let candidates = visibleDevices
        guard let selectedDeviceID else { return candidates.first }
        return candidates.first(where: { $0.id == selectedDeviceID }) ?? candidates.first
    }

    func accountDevice(for cloudDeviceID: String) -> MiioDevice? {
        devices.first { $0.accountDeviceID == cloudDeviceID }
    }

    func connectionRoute(for device: MiioDevice?) -> DeviceConnectionRoute {
        guard let device else { return .unavailable }
        return connectionRoutes[device.id] ?? .unavailable
    }

    var storedCloudAccountSummary: String? {
        cloudAccountStore.summary
    }

    var storedCloudRegion: String {
        cloudAccountStore.lastRegion
    }

    var menuBarTitle: String {
        guard let device = selectedDevice else { return "米家未发现" }
        if let power = device.status.power {
            return power ? device.profile.menuBarTitleOn : device.profile.menuBarTitleOff
        }
        return device.profile == .automatic ? "米家待识别" : "米家待配置"
    }

    func discover() {
        guard !isRefreshing, !isControlling else { return }
        notice = cloudSession == nil
            ? "请先使用二维码登录米家账号；设备列表不会通过局域网探测。"
            : "设备列表来自米家云端；登录后会自动逐台确认状态，也可手动重试。"
        if cloudSession == nil {
            devices = []
            selectedDeviceID = nil
            connectionRoutes = [:]
            widgetState.write(device: nil)
        }
    }

    func refresh(allowingKeychainInteraction _: Bool = false) {
        if isControlling {
            refreshPendingAfterControl = true
            return
        }
        guard let device = selectedDevice else {
            notice = "请先使用二维码登录米家账号并读取设备列表。"
            return
        }
        guard !isRefreshing else { return }
        guard let fallback = cloudStatusFallback(for: device) else {
            let message = device.isAccountDevice
                ? (device.accountAvailability ?? "该型号尚未完成米家云端控制接口适配。")
                : "请先使用二维码登录米家账号；设备状态只通过米家云端读取。"
            var status = device.status
            status.error = message
            status.updatedAt = Date()
            status.connectionFailed = false
            connectionRoutes[device.id] = .unavailable
            notice = message
            updateStatus(status, for: device.id)
            return
        }

        startCloudStatusRefresh(
            fallback: fallback,
            deviceID: device.id,
            previousStatus: device.status,
            previousModel: device.model
        )
    }

    func togglePower() {
        guard let device = selectedDevice,
              let currentPower = device.status.power else {
            return
        }

        if usesMCN02Contract(device) {
            performCloudControl(
                startNotice: currentPower ? "正在通过米家云端关闭空调…" : "正在通过米家云端打开空调…",
                successNotice: "云端空调电源命令已发送，正在读取最新状态…"
            ) { client, fallback in
                try client.cloudSetMCN02Power(
                    session: fallback.session,
                    region: fallback.region,
                    deviceID: fallback.deviceID,
                    on: !currentPower
                )
            }
            return
        }

        guard let context = cloudControlContext(for: .power, title: "设备电源") else { return }
        let value: CloudMIoTScalar
        do {
            value = try context.spec.booleanValue(!currentPower, for: context.property)
        } catch {
            notice = error.localizedDescription
            return
        }

        performCloudControl(
            startNotice: currentPower ? "正在通过米家云端关闭设备…" : "正在通过米家云端打开设备…",
            successNotice: "云端命令已发送，正在读取最新状态…"
        ) { client, fallback in
            _ = try client.cloudSetProperties(
                session: fallback.session,
                region: fallback.region,
                deviceID: fallback.deviceID,
                values: [(siid: context.property.siid, piid: context.property.piid, value: value.jsonValue)]
            )
        }
    }

    func setBrightness(_ value: Int) {
        guard let context = cloudControlContext(for: .brightness, title: "灯具亮度") else {
            recordControlFailure()
            return
        }
        let scalar = CloudMIoTScalar.int(value)
        guard validate(scalar, for: context.property, with: context.spec) else {
            recordControlFailure()
            return
        }
        performCloudControl(
            startNotice: "正在通过米家云端设置灯具亮度…",
            successNotice: "云端亮度命令已发送，正在读取最新状态…"
        ) { client, fallback in
            _ = try client.cloudSetProperties(
                session: fallback.session,
                region: fallback.region,
                deviceID: fallback.deviceID,
                values: [(siid: context.property.siid, piid: context.property.piid, value: scalar.jsonValue)]
            )
        }
    }

    func setColorTemperature(_ value: Int) {
        guard let context = cloudControlContext(for: .colorTemperature, title: "灯具色温") else {
            recordControlFailure()
            return
        }
        let scalar = CloudMIoTScalar.int(value)
        guard validate(scalar, for: context.property, with: context.spec) else {
            recordControlFailure()
            return
        }
        performCloudControl(
            startNotice: "正在通过米家云端设置灯具色温…",
            successNotice: "云端色温命令已发送，正在读取最新状态…"
        ) { client, fallback in
            _ = try client.cloudSetProperties(
                session: fallback.session,
                region: fallback.region,
                deviceID: fallback.deviceID,
                values: [(siid: context.property.siid, piid: context.property.piid, value: scalar.jsonValue)]
            )
        }
    }

    func setAirConditionMode(_ mode: String) {
        setAirConditionConfiguration(
            changedSetting: .mode(mode),
            startNotice: "正在设置空调模式…"
        )
    }

    func setAirConditionTemperature(_ temperature: Int) {
        setAirConditionConfiguration(
            changedSetting: .temperature(temperature),
            startNotice: "正在设置空调目标温度…"
        )
    }

    func setAirConditionFanSpeed(_ fanSpeed: String) {
        setAirConditionConfiguration(
            changedSetting: .fanSpeed(fanSpeed),
            startNotice: "正在设置空调风速…"
        )
    }

    func setAirConditionSwing(_ on: Bool) {
        setAirConditionConfiguration(
            changedSetting: .swing(on ? "on" : "off"),
            startNotice: on ? "正在打开空调摆风…" : "正在关闭空调摆风…"
        )
    }

    private func setAirConditionConfiguration(
        changedSetting: AirConditionSetting,
        startNotice: String
    ) {
        guard let device = selectedDevice else {
            notice = "请先选择设备。"
            return
        }

        if usesMCN02Contract(device) {
            performCloudControl(
                startNotice: startNotice.replacingOccurrences(of: "正在", with: "正在通过米家云端", options: .anchored),
                successNotice: "云端空调设置已发送，正在读取最新状态…"
            ) { client, fallback in
                try client.cloudSetMCN02Setting(
                    session: fallback.session,
                    region: fallback.region,
                    deviceID: fallback.deviceID,
                    setting: changedSetting
                )
            }
            return
        }

        guard let spec = cloudSpecs[device.id] else {
            notice = "请先刷新设备状态，让应用读取该型号的 MIoT 控制定义。"
            return
        }
        let setting: (property: CloudMIoTProperty, value: CloudMIoTScalar)
        do {
            setting = try spec.value(for: changedSetting)
        } catch {
            notice = error.localizedDescription
            return
        }
        performCloudControl(
            startNotice: startNotice.replacingOccurrences(of: "正在", with: "正在通过米家云端", options: .anchored),
            successNotice: "云端空调设置已发送，正在读取最新状态…"
        ) { client, fallback in
            _ = try client.cloudSetProperties(
                session: fallback.session,
                region: fallback.region,
                deviceID: fallback.deviceID,
                values: [(siid: setting.property.siid, piid: setting.property.piid, value: setting.value.jsonValue)]
            )
        }
    }

    func setRGB(red: Int, green: Int, blue: Int) {
        guard let context = cloudControlContext(for: .color, title: "灯具颜色") else { return }
        let rgb = max(0, min(0xFFFFFF, (red << 16) | (green << 8) | blue))
        let scalar = CloudMIoTScalar.int(rgb)
        guard validate(scalar, for: context.property, with: context.spec) else { return }
        performCloudControl(
            startNotice: "正在通过米家云端设置灯具颜色…",
            successNotice: "云端颜色命令已发送，正在读取最新状态…"
        ) { client, fallback in
            _ = try client.cloudSetProperties(
                session: fallback.session,
                region: fallback.region,
                deviceID: fallback.deviceID,
                values: [(siid: context.property.siid, piid: context.property.piid, value: scalar.jsonValue)]
            )
        }
    }

    func togglePlayback() {
        guard let device = selectedDevice,
              let spec = cloudSpecs[device.id] else {
            notice = "请先刷新音箱状态，让应用读取该型号的 MIoT 控制定义。"
            return
        }
        let actionName = device.status.playing == true ? "pause" : "play"
        guard let action = spec.action(named: [actionName]) else {
            let actionTitle = actionName == "pause" ? "暂停" : "播放"
            notice = "该音箱型号没有公开可用的“" + actionTitle + "”云端动作。"
            return
        }
        performCloudControl(
            startNotice: "正在通过米家云端切换音箱播放状态…",
            successNotice: "云端播放命令已发送，正在读取最新状态…"
        ) { client, fallback in
            _ = try client.cloudCallAction(
                session: fallback.session,
                region: fallback.region,
                deviceID: fallback.deviceID,
                siid: action.siid,
                aiid: action.aiid,
                input: []
            )
        }
    }

    func changeVolume(by delta: Int) {
        guard let device = selectedDevice,
              let current = device.status.volume,
              let context = cloudControlContext(for: .volume, title: "音箱音量") else { return }
        let proposed = current + Double(delta)
        let value: CloudMIoTScalar = context.property.format.lowercased() == "float"
            ? .double(proposed)
            : .int(Int(proposed.rounded()))
        guard validate(value, for: context.property, with: context.spec) else { return }
        performCloudControl(
            startNotice: delta >= 0 ? "正在通过米家云端调高音箱音量…" : "正在通过米家云端调低音箱音量…",
            successNotice: "云端音量命令已发送，正在读取最新状态…"
        ) { client, fallback in
            _ = try client.cloudSetProperties(
                session: fallback.session,
                region: fallback.region,
                deviceID: fallback.deviceID,
                values: [(siid: context.property.siid, piid: context.property.piid, value: value.jsonValue)]
            )
        }
    }

    func skipTrack(forward: Bool) {
        guard let device = selectedDevice,
              let spec = cloudSpecs[device.id] else {
            notice = "请先刷新音箱状态，让应用读取该型号的 MIoT 控制定义。"
            return
        }
        let actionName = forward ? "next" : "previous"
        guard let action = spec.action(named: [actionName]) else {
            notice = "该音箱型号没有公开可用的“" + (forward ? "下一首" : "上一首") + "”云端动作。"
            return
        }
        performCloudControl(
            startNotice: forward ? "正在通过米家云端切换下一首…" : "正在通过米家云端切换上一首…",
            successNotice: "云端曲目命令已发送，正在读取最新状态…"
        ) { client, fallback in
            _ = try client.cloudCallAction(
                session: fallback.session,
                region: fallback.region,
                deviceID: fallback.deviceID,
                siid: action.siid,
                aiid: action.aiid,
                input: []
            )
        }
    }

    func setScene(_ scene: Int) {
        guard let context = cloudControlContext(for: .scene, title: "灯具场景") else { return }
        let value = CloudMIoTScalar.int(scene)
        guard validate(value, for: context.property, with: context.spec) else { return }
        performCloudControl(
            startNotice: "正在通过米家云端切换灯具场景…",
            successNotice: "云端场景命令已发送，正在读取最新状态…"
        ) { client, fallback in
            _ = try client.cloudSetProperties(
                session: fallback.session,
                region: fallback.region,
                deviceID: fallback.deviceID,
                values: [(siid: context.property.siid, piid: context.property.piid, value: value.jsonValue)]
            )
        }
    }

    func setAmbientLight(_ on: Bool) {
        setCloudBoolean(.ambientLight, on: on, title: "环境灯")
    }

    func setAmbientBrightness(_ value: Int) {
        guard let device = selectedDevice,
              let spec = cloudSpecs[device.id],
              let property = spec.property(named: ["ambient-brightness"], writable: true) else {
            notice = "该型号没有公开可用的环境灯亮度云端属性。"
            recordControlFailure()
            return
        }
        let scalar = CloudMIoTScalar.int(value)
        guard validate(scalar, for: property, with: spec) else {
            recordControlFailure()
            return
        }
        performCloudControl(
            startNotice: "正在通过米家云端设置环境灯亮度…",
            successNotice: "云端环境灯亮度命令已发送，正在读取最新状态…"
        ) { client, fallback in
            _ = try client.cloudSetProperties(
                session: fallback.session,
                region: fallback.region,
                deviceID: fallback.deviceID,
                values: [(siid: property.siid, piid: property.piid, value: scalar.jsonValue)]
            )
        }
    }

    func setEyeCare(_ on: Bool) {
        setCloudBoolean(.eyeCare, on: on, title: "护眼模式")
    }

    func setMotionDetection(_ on: Bool) {
        setCloudBoolean(.motionDetection, on: on, title: "人体感应")
    }

    func setChildLock(_ on: Bool) {
        setCloudBoolean(.childLock, on: on, title: "童锁")
    }

    func setSmartNightLight(_ on: Bool) {
        setCloudBoolean(.smartNightLight, on: on, title: "夜灯")
    }

    func setAutomaticColorTemperature(_ on: Bool) {
        setCloudBoolean(.automaticColorTemperature, on: on, title: "自动色温")
    }

    private func cloudControlContext(
        for capability: DeviceCapability,
        title: String
    ) -> (spec: CloudMIoTSpec, property: CloudMIoTProperty)? {
        guard let device = selectedDevice,
              let spec = cloudSpecs[device.id] else {
            notice = "请先刷新设备状态，让应用读取该型号的 MIoT 控制定义。"
            return nil
        }
        guard let property = spec.property(for: capability, writable: true) else {
            notice = "该型号没有公开可用的“" + title + "”云端属性。"
            return nil
        }
        return (spec, property)
    }

    private func validate(
        _ value: CloudMIoTScalar,
        for property: CloudMIoTProperty,
        with spec: CloudMIoTSpec
    ) -> Bool {
        do {
            try spec.validate(value, for: property)
            return true
        } catch {
            notice = error.localizedDescription
            return false
        }
    }

    private func setCloudBoolean(_ capability: DeviceCapability, on: Bool, title: String) {
        guard let context = cloudControlContext(for: capability, title: title) else { return }
        let value: CloudMIoTScalar
        do {
            value = try context.spec.booleanValue(on, for: context.property)
        } catch {
            notice = error.localizedDescription
            return
        }
        performCloudControl(
            startNotice: on ? "正在通过米家云端打开" + title + "…" : "正在通过米家云端关闭" + title + "…",
            successNotice: "云端" + title + "命令已发送，正在读取最新状态…"
        ) { client, fallback in
            _ = try client.cloudSetProperties(
                session: fallback.session,
                region: fallback.region,
                deviceID: fallback.deviceID,
                values: [(siid: context.property.siid, piid: context.property.piid, value: value.jsonValue)]
            )
        }
    }

    private func performCloudControl(
        startNotice: String,
        successNotice: String,
        operation: @escaping (XiaomiCloudQRClient, CloudStatusFallback) throws -> Void
    ) {
        guard let device = selectedDevice,
              let fallback = cloudStatusFallback(for: device),
              !isControlling else {
            notice = "当前设备没有可用的米家云端控制会话，请重新二维码登录。"
            recordControlFailure()
            return
        }

        if isRefreshing {
            refreshGeneration += 1
            isRefreshing = false
        }

        isControlling = true
        notice = startNotice
        let deviceID = device.id

        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            do {
                let client = XiaomiCloudQRClient()
                try operation(client, fallback)
                DispatchQueue.main.async {
                    guard let self else { return }
                    self.notice = successNotice
                    self.finishControl(for: deviceID, refreshCurrentDevice: true)
                }
            } catch {
                DispatchQueue.main.async {
                    guard let self else { return }
                    self.notice = error.localizedDescription
                    self.recordControlFailure(for: deviceID)
                    if self.isCloudSessionInvalid(error) {
                        self.forgetCloudSessionMemory()
                        self.cloudNeedsRelogin = true
                        self.cloudNotice = "二维码登录会话已失效，请重新扫码并在米家 App 内点击“确认登录”。"
                    }
                    self.finishControl(for: deviceID, refreshCurrentDevice: false)
                }
            }
        }
    }

    private func finishControl(for deviceID: String, refreshCurrentDevice: Bool) {
        isControlling = false
        let shouldRefresh = refreshPendingAfterControl
            || (refreshCurrentDevice && selectedDeviceID == deviceID)
        refreshPendingAfterControl = false
        if shouldRefresh {
            refresh()
        }
    }

    private func recordControlFailure(for deviceID: String? = nil) {
        controlFailureDeviceID = deviceID ?? selectedDevice?.id
        controlFailureRevision &+= 1
    }

    func hasToken(for device: MiioDevice?) -> Bool {
        false
    }

    func loginToCloud(username: String, password: String, locale: String) {
        _ = username
        _ = password
        _ = locale
        cloudNotice = "云端控制模式只接受二维码免密登录；密码兼容接口已停用，不会用于读取或控制设备。"
    }

    /// Starts a new passwordless QR login. By default only the resulting QR
    /// session is remembered in Keychain; the account password is never
    /// accepted or stored.
    func startCloudQRLogin(locale: String, rememberSession: Bool = true) {
        guard !isCloudQRBusy, !isCloudBusy, !isRefreshing, !isControlling else { return }

        cloudSessionGeneration += 1
        let generation = cloudSessionGeneration
        let client = XiaomiCloudQRClient()
        cloudQRClient = client
        cloudQRImageData = nil
        clearCloudDeviceState()
        cloudSession = nil
        cloudNeedsRelogin = false
        isCloudQRBusy = true
        isCloudBusy = true
        isRestoringCloudSession = false
        if !rememberSession {
            keychainStore.deleteCloudSession()
            hasRememberedCloudSession = false
        }
        cloudNotice = "正在获取米家二维码…"

        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            do {
                let challenge = try client.createChallenge()
                DispatchQueue.main.async {
                    guard let self,
                          self.cloudQRClient === client,
                          self.cloudSessionGeneration == generation else { return }
                    self.cloudQRImageData = challenge.imageData
                    self.cloudNotice = "请用米家 App 扫描二维码并确认；二维码只在本次登录期间有效。"
                }

                let session = try client.waitForApproval(challenge)
                DispatchQueue.main.async {
                    guard let self,
                          self.cloudQRClient === client,
                          self.cloudSessionGeneration == generation else { return }
                    self.cloudSession = session
                    self.cloudNeedsRelogin = false
                    self.cloudAccountStore.record(accountID: session.userID, region: locale)
                    self.cloudNotice = "二维码已确认，正在读取设备列表…"
                    if rememberSession {
                        self.hasRememberedCloudSession = self.keychainStore.saveCloudSession(session)
                    }
                    self.fetchCloudDevices(
                        session: session,
                        locale: locale,
                        client: client,
                        generation: generation,
                        fromQRLogin: true
                    )
                }
            } catch {
                DispatchQueue.main.async {
                    guard let self,
                          self.cloudQRClient === client,
                          self.cloudSessionGeneration == generation else { return }
                    self.isCloudQRBusy = false
                    self.isCloudBusy = false
                    self.cloudQRClient = nil
                    self.cloudNotice = error.localizedDescription
                }
            }
        }
    }

    /// Attempts to restore the last QR session from macOS Keychain and then
    /// reloads the account-scoped device list. A network error keeps the
    /// remembered session available for a later retry; an explicit Xiaomi
    /// session error removes the stale Keychain item.
    func restoreRememberedCloudSession() {
        guard !isCloudQRBusy, !isCloudBusy, !isRefreshing, !isControlling else { return }

        cloudSessionGeneration += 1
        let generation = cloudSessionGeneration
        isRestoringCloudSession = true
        isCloudBusy = true
        cloudNeedsRelogin = false
        cloudNotice = "正在检查 macOS 钥匙串中的米家登录记忆…"
        let store = keychainStore

        DispatchQueue.global(qos: .utility).async { [weak self] in
            let session = store.readCloudSession()
            DispatchQueue.main.async {
                guard let self, self.cloudSessionGeneration == generation else { return }
                guard let session else {
                    self.hasRememberedCloudSession = false
                    self.isRestoringCloudSession = false
                    self.isCloudBusy = false
                    self.discover()
                    return
                }

                self.hasRememberedCloudSession = true
                self.cloudSession = session
                self.clearCloudDeviceState()
                self.cloudNotice = "已恢复记住的二维码会话，正在读取账号设备…"
                self.fetchCloudDevices(
                    session: session,
                    locale: self.cloudAccountStore.lastRegion,
                    client: XiaomiCloudQRClient(),
                    generation: generation,
                    fromQRLogin: false
                )
            }
        }
    }

    /// Manual retry for a session that is still remembered but temporarily
    /// failed to reach Xiaomi's cloud endpoint.
    func reloadRememberedCloudDevices() {
        guard !isCloudQRBusy, !isCloudBusy, !isRefreshing, !isControlling else { return }
        guard let cloudSession else {
            restoreRememberedCloudSession()
            return
        }

        cloudSessionGeneration += 1
        let generation = cloudSessionGeneration
        isCloudBusy = true
        isRestoringCloudSession = true
        clearCloudDeviceState()
        cloudNotice = "正在重新读取已记住的米家账号设备…"
        fetchCloudDevices(
            session: cloudSession,
            locale: cloudAccountStore.lastRegion,
            client: XiaomiCloudQRClient(),
            generation: generation,
            fromQRLogin: false
        )
    }

    private func fetchCloudDevices(
        session: CloudQRSession,
        locale: String,
        client: XiaomiCloudQRClient,
        generation: Int,
        fromQRLogin: Bool
    ) {
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            do {
                let fetchResult = try client.cloudDevices(session: session, locale: locale)
                let devices = fetchResult.devices
                let modelCount = devices.filter(\.supportsCloudControl).count
                DispatchQueue.main.async {
                    guard let self,
                          self.cloudSessionGeneration == generation,
                          self.cloudSession?.userID == session.userID else { return }
                    self.cloudDevices = devices
                    self.activateAccountScope(with: devices)
                    self.isCloudQRBusy = false
                    self.isCloudBusy = false
                    self.isRestoringCloudSession = false
                    if fromQRLogin {
                        self.cloudQRClient = nil
                    }
                    if devices.isEmpty {
                        self.cloudNotice = "登录成功，但所选地区没有读取到云端设备。地区结果：\(fetchResult.regionSummary)。可改选“中国大陆”后重试。"
                    } else {
                        self.cloudNotice = "已读取 \(devices.count) 台账号设备，其中 \(modelCount) 台返回了型号；正在自动逐台确认连接状态和可用控制项。"
                    }
                    self.confirmAllCloudDevices()
                }
            } catch {
                DispatchQueue.main.async {
                    guard let self, self.cloudSessionGeneration == generation else { return }
                    self.isCloudQRBusy = false
                    self.isCloudBusy = false
                    self.isRestoringCloudSession = false
                    if fromQRLogin {
                        self.cloudQRClient = nil
                    }

                    if self.isCloudSessionInvalid(error) {
                        self.forgetCloudSessionMemory()
                        self.clearCloudDeviceState()
                        self.cloudNeedsRelogin = true
                        self.cloudNotice = "米家二维码登录会话已失效，请重新扫码并在米家 App 内点击“确认登录”。"
                    } else {
                        self.cloudNotice = "已找到登录记忆，但暂时无法读取米家云端设备：\(error.localizedDescription)；可以稍后重新读取。"
                    }
                    self.notice = self.cloudNotice
                }
            }
        }
    }

    private func clearCloudDeviceState() {
        cloudDevices = []
        cloudSpecs = [:]
        isAccountScoped = false
        devices = []
        selectedDeviceID = nil
        connectionRoutes = [:]
        widgetState.write(device: nil)
    }

    private func forgetCloudSessionMemory() {
        keychainStore.deleteCloudSession()
        hasRememberedCloudSession = false
        cloudSession = nil
    }

    /// Confirm every account device immediately after QR login. The previous
    /// flow only refreshed the selected row, which made the device list look
    /// connected before any real cloud status had been verified.
    private func confirmAllCloudDevices() {
        guard let cloudSession, !devices.isEmpty, !isRefreshing, !isControlling else { return }

        let targets = devices.filter(\.isAccountDevice)
        guard !targets.isEmpty else { return }

        let regionByDeviceID = Dictionary(
            uniqueKeysWithValues: cloudDevices.map { ($0.id, $0.locale) }
        )
        let cachedSpecs = cloudSpecs
        let generation = refreshGeneration + 1
        refreshGeneration = generation
        isRefreshing = true
        notice = "登录成功，正在自动确认 \(targets.count) 台账号设备…"

        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let client = XiaomiCloudQRClient()
            var outcomes: [CloudDeviceConfirmationOutcome] = []

            for device in targets {
                guard let accountDeviceID = device.accountDeviceID else { continue }
                let model = device.model ?? device.status.model
                let profile = device.profile == .automatic
                    ? (DeviceProfile.detect(from: model) ?? .genericMiot)
                    : device.profile
                let region = regionByDeviceID[accountDeviceID] ?? "cn"
                let exactMCN02 = Self.usesMCN02Contract(model: model, profile: profile)

                do {
                    let spec: CloudMIoTSpec?
                    if let cached = cachedSpecs[device.id] {
                        spec = cached
                    } else if exactMCN02 {
                        spec = nil
                    } else {
                        spec = try CloudMIoTSpecClient().fetch(
                            model: model ?? "",
                            profile: profile
                        )
                    }

                    let status: DeviceStatus
                    if exactMCN02 {
                        status = try client.cloudMCN02Status(
                            session: cloudSession,
                            region: region,
                            deviceID: accountDeviceID,
                            model: model
                        )
                    } else {
                        guard let spec else {
                            throw CloudMIoTSpecError.notFound(model ?? "")
                        }
                        status = try client.cloudMIoTStatus(
                            session: cloudSession,
                            region: region,
                            deviceID: accountDeviceID,
                            spec: spec,
                            model: model
                        )
                    }

                    outcomes.append(CloudDeviceConfirmationOutcome(
                        deviceID: device.id,
                        spec: spec,
                        status: status,
                        state: .online,
                        message: nil,
                        sessionInvalid: false
                    ))
                } catch {
                    let unsupported: Bool
                    if let cloudError = error as? CloudMIoTSpecError {
                        switch cloudError {
                        case .missingModel, .notFound, .noReadableProperties:
                            unsupported = true
                        default:
                            unsupported = false
                        }
                    } else {
                        unsupported = false
                    }
                    let sessionInvalid = Self.isCloudSessionInvalidError(error)
                    let message = unsupported
                        ? "该设备没有可用的公开 MIoT 实例，当前仅显示，不发送猜测命令。"
                        : "登录后自动确认失败：\(error.localizedDescription)"
                    outcomes.append(CloudDeviceConfirmationOutcome(
                        deviceID: device.id,
                        spec: nil,
                        status: nil,
                        state: unsupported ? .unsupported : .failed,
                        message: message,
                        sessionInvalid: sessionInvalid
                    ))
                }
            }

            DispatchQueue.main.async {
                guard let self, generation == self.refreshGeneration else { return }
                var online = 0
                var unsupported = 0
                var failed = 0
                var sessionInvalid = false

                for outcome in outcomes {
                    guard let index = self.devices.firstIndex(where: { $0.id == outcome.deviceID }) else { continue }
                    switch outcome.state {
                    case .online:
                        online += 1
                        if let spec = outcome.spec {
                            self.updateCloudSpec(spec, for: outcome.deviceID)
                        }
                        self.connectionRoutes[outcome.deviceID] = .cloudMIoT
                        self.devices[index].accountConnectionState = .online
                        self.devices[index].accountAvailability = "在线 · 已确认米家云端状态"
                        if var status = outcome.status {
                            status.error = nil
                            self.updateStatus(status, for: outcome.deviceID)
                        }
                    case .unsupported:
                        unsupported += 1
                        self.connectionRoutes[outcome.deviceID] = .unavailable
                        self.devices[index].accountConnectionState = .unsupported
                        self.devices[index].accountAvailability = outcome.message
                        var status = self.devices[index].status
                        status.error = outcome.message
                        status.updatedAt = Date()
                        status.connectionFailed = false
                        self.updateStatus(status, for: outcome.deviceID)
                    case .failed:
                        failed += 1
                        self.connectionRoutes[outcome.deviceID] = .unavailable
                        self.devices[index].accountConnectionState = .failed
                        self.devices[index].accountAvailability = outcome.message
                        var status = self.devices[index].status
                        status.error = outcome.message
                        status.updatedAt = Date()
                        status.connectionFailed = false
                        self.updateStatus(status, for: outcome.deviceID)
                    case .pending, .checking:
                        break
                    }

                    if outcome.sessionInvalid {
                        sessionInvalid = true
                    }
                }

                self.isRefreshing = false
                self.notice = "登录后自动确认完成：在线 \(online) 台 · 无 MIoT 实例 \(unsupported) 台 · 云端失败 \(failed) 台"
                if sessionInvalid {
                    self.forgetCloudSessionMemory()
                    self.cloudNeedsRelogin = true
                    self.cloudNotice = "二维码登录会话已失效，请重新扫码并在米家 App 内点击“确认登录”。"
                }
            }
        }
    }

    func cancelCloudQRLogin() {
        cloudSessionGeneration += 1
        cloudQRClient?.cancel()
        cloudQRClient = nil
        cloudQRImageData = nil
        isCloudQRBusy = false
        isCloudBusy = false
        isRestoringCloudSession = false
        cloudNeedsRelogin = false
    }

    func clearCloudSession() {
        cloudSessionGeneration += 1
        cancelCloudQRLogin()
        cloudSession = nil
        keychainStore.deleteCloudSession()
        hasRememberedCloudSession = false
        cloudAccountStore.clear()
        cloudNeedsRelogin = false
        refreshGeneration += 1
        clearCloudDeviceState()
        if !isCloudBusy {
            cloudNotice = "请使用二维码登录米家账号；本版本不保存密码，也不使用本地 token。"
        }
        notice = "米家云端会话已清除；请重新使用二维码登录。"
    }

    private func cloudStatusFallback(for device: MiioDevice) -> CloudStatusFallback? {
        let profile = device.profile == .automatic
            ? (DeviceProfile.detect(from: device.model ?? device.status.model) ?? .genericMiot)
            : device.profile
        guard let cloudSession,
              let deviceID = device.accountDeviceID else {
            return nil
        }

        let region = cloudDevices.first(where: { cloudDevice in
            cloudDevice.id == deviceID
        })?.locale ?? "cn"
        return CloudStatusFallback(
            session: cloudSession,
            region: region,
            deviceID: deviceID,
            model: device.model ?? device.status.model,
            profile: profile,
            spec: cloudSpecs[device.id]
        )
    }

    func airConditionTemperatureRange(for device: MiioDevice) -> ClosedRange<Int>? {
        if let range = cloudSpecs[device.id]?.property(for: .targetTemperature)?.valueRange {
            let minimum = Int(ceil(range.minimum))
            let maximum = Int(floor(range.maximum))
            guard minimum <= maximum else { return nil }
            return minimum...maximum
        }
        if usesMCN02Contract(device) {
            return Int(MCN02CloudSpec.minimumTemperature)...Int(MCN02CloudSpec.maximumTemperature)
        }
        return nil
    }

    func airConditionModeOptions(for device: MiioDevice) -> [AirConditionOption] {
        if let options = cloudSpecs[device.id]?.airConditionModeOptions, !options.isEmpty {
            return options
        }
        if usesMCN02Contract(device) {
            return [
                AirConditionOption(id: "auto", title: "自动"),
                AirConditionOption(id: "cool", title: "制冷"),
                AirConditionOption(id: "dry", title: "除湿"),
                AirConditionOption(id: "heat", title: "制热"),
                AirConditionOption(id: "fan", title: "送风")
            ]
        }
        return []
    }

    func airConditionFanOptions(for device: MiioDevice) -> [AirConditionOption] {
        if let options = cloudSpecs[device.id]?.airConditionFanOptions, !options.isEmpty {
            return options
        }
        if usesMCN02Contract(device) {
            return [
                AirConditionOption(id: "auto", title: "自动"),
                AirConditionOption(id: "low", title: "低"),
                AirConditionOption(id: "medium", title: "中"),
                AirConditionOption(id: "high", title: "高")
            ]
        }
        return []
    }

    private func usesMCN02Contract(_ device: MiioDevice) -> Bool {
        Self.usesMCN02Contract(model: device.model ?? device.status.model, profile: device.profile)
    }

    private nonisolated static func usesMCN02Contract(model: String?, profile: DeviceProfile) -> Bool {
        if profile == .airCompanionMCN02 { return true }
        return model?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() == MCN02CloudSpec.model
    }

    private func startCloudStatusRefresh(
        fallback: CloudStatusFallback,
        deviceID: String,
        previousStatus: DeviceStatus,
        previousModel: String?
    ) {
        guard !isControlling else {
            refreshPendingAfterControl = true
            return
        }

        let generation = refreshGeneration + 1
        refreshGeneration = generation
        isRefreshing = true
        notice = "正在通过米家云端读取状态…"

        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            do {
                let client = XiaomiCloudQRClient()
                let spec: CloudMIoTSpec?
                if let cachedSpec = fallback.spec {
                    spec = cachedSpec
                } else if Self.usesMCN02Contract(model: fallback.model, profile: fallback.profile) {
                    // MCN02 has a verified local contract in the app. Public
                    // metadata is optional and must not block a known-good
                    // cloud status read when the metadata service is slow or
                    // temporarily unavailable.
                    spec = nil
                } else {
                    spec = try CloudMIoTSpecClient().fetch(
                        model: fallback.model ?? previousModel ?? "",
                        profile: fallback.profile
                    )
                }
                let status: DeviceStatus
                if Self.usesMCN02Contract(model: fallback.model, profile: fallback.profile) {
                    status = try client.cloudMCN02Status(
                        session: fallback.session,
                        region: fallback.region,
                        deviceID: fallback.deviceID,
                        model: fallback.model
                    )
                } else {
                    guard let spec else {
                        throw CloudMIoTSpecError.notFound(fallback.model ?? previousModel ?? "")
                    }
                    status = try client.cloudMIoTStatus(
                        session: fallback.session,
                        region: fallback.region,
                        deviceID: fallback.deviceID,
                        spec: spec,
                        model: fallback.model ?? previousModel
                    )
                }
                DispatchQueue.main.async {
                    guard let self, generation == self.refreshGeneration else { return }
                    if let spec {
                        self.updateCloudSpec(spec, for: deviceID)
                    }
                    self.connectionRoutes[deviceID] = .cloudMIoT
                    if let index = self.devices.firstIndex(where: { $0.id == deviceID }),
                       self.devices[index].isAccountDevice {
                        self.devices[index].accountConnectionState = .online
                    }
                    self.updateStatus(status, for: deviceID)
                    self.cloudNeedsRelogin = false
                    self.notice = "已通过米家云端更新 · \(Self.timeString(status.updatedAt))"
                    self.isRefreshing = false
                }
            } catch {
                DispatchQueue.main.async {
                    guard let self, generation == self.refreshGeneration else { return }
                    let isUnsupported: Bool
                    if let cloudError = error as? CloudMIoTSpecError {
                        switch cloudError {
                        case .missingModel, .notFound, .noReadableProperties:
                            isUnsupported = true
                        default:
                            isUnsupported = false
                        }
                    } else {
                        isUnsupported = false
                    }
                    let message = isUnsupported
                        ? "该设备没有可用的公开 MIoT 实例，当前仅显示，不发送猜测命令。"
                        : "米家云端暂时无法读取设备状态：\(error.localizedDescription)"
                    var failedStatus = previousStatus
                    failedStatus.error = message
                    failedStatus.updatedAt = Date()
                    // Keep the account row visible so the user can retry or
                    // re-login. A cloud/API failure is recoverable and must
                    // not be mistaken for a permanently missing device.
                    failedStatus.connectionFailed = false
                    self.connectionRoutes[deviceID] = .unavailable
                    if let index = self.devices.firstIndex(where: { $0.id == deviceID }),
                       self.devices[index].isAccountDevice {
                        self.devices[index].accountConnectionState = isUnsupported ? .unsupported : .failed
                        self.devices[index].accountAvailability = message
                    }
                    self.notice = message
                    if self.isCloudSessionInvalid(error) {
                        self.forgetCloudSessionMemory()
                        self.cloudNeedsRelogin = true
                        self.cloudNotice = "二维码登录会话已失效或未完成确认，请重新扫码并在米家 App 内点击“确认登录”。"
                    }
                    self.updateStatus(failedStatus, for: deviceID)
                    self.isRefreshing = false
                }
            }
        }
    }

    private func isCloudSessionInvalid(_ error: Error) -> Bool {
        Self.isCloudSessionInvalidError(error)
    }

    private nonisolated static func isCloudSessionInvalidError(_ error: Error) -> Bool {
        guard let cloudError = error as? XiaomiCloudQRClientError else { return false }
        switch cloudError {
        case .cloudSessionInvalid:
            return true
        case .cloudRequestFailed(let message):
            // The MIoT cloud endpoints used by the QR session commonly return
            // HTTP 400 when the Xiaomi app has not confirmed or has already
            // expired the session. Other cloud errors remain ordinary failures.
            return message.localizedCaseInsensitiveContains("云端 HTTP 状态码 400")
        default:
            return false
        }
    }

    private func applyDiscovery(_ found: [DiscoveredDevice]) -> Bool {
        let previousIP = UserDefaults.standard.string(forKey: "selectedDeviceIP")

        for item in found {
            let storedProfile = storedProfile(for: item.ip)
            if let index = devices.firstIndex(where: { $0.ip == item.ip }) {
                devices[index].discoveredType = item.type
                if storedProfile != nil {
                    devices[index].profile = storedProfile ?? .automatic
                }
                continue
            }

            if isAccountScoped {
                // After account login, LAN discovery can only enrich an
                // account-owned row. It must never add an unrelated device.
                continue
            }

            let profile = storedProfile ?? .automatic
            devices.append(MiioDevice(
                id: item.ip,
                name: profile.deviceName,
                ip: item.ip,
                type: profile.rawValue,
                discoveredType: item.type,
                model: nil
            ))
        }

        if let previousIP, let matching = devices.first(where: { $0.ip == previousIP }) {
            selectedDeviceID = matching.id
        } else if selectedDeviceID == nil {
            selectedDeviceID = devices.first?.id
        }

        guard !devices.isEmpty else {
            notice = "局域网暂未发现米家设备；可以直接填写设备 IP。"
            widgetState.write(device: nil)
            return false
        }

        notice = isAccountScoped
            ? "已按米家账号保留 \(devices.count) 台设备；局域网只用于更新本地状态。"
            : "已发现 \(devices.count) 个局域网候选；保存 token 后会自动识别类型。"
        widgetState.write(device: selectedDevice)
        return true
    }

    private func activateAccountScope(with cloudDevices: [CloudDeviceInfo]) {
        isAccountScoped = true
        connectionRoutes = [:]
        cloudSpecs = [:]
        let previousDevices = devices
        var refreshed: [MiioDevice] = []

        for cloudDevice in cloudDevices {
            let existing = previousDevices.first {
                $0.accountDeviceID == cloudDevice.id
                    || (!cloudDevice.ip.isEmpty && $0.ip == cloudDevice.ip)
            }
            let detectedProfile = DeviceProfile.detect(from: cloudDevice.model) ?? .automatic
            var device = existing ?? MiioDevice(
                id: "account:\(cloudDevice.id)",
                name: cloudDevice.name,
                ip: cloudDevice.ip,
                type: detectedProfile.rawValue,
                discoveredType: nil,
                model: cloudDevice.model.isEmpty ? nil : cloudDevice.model
            )
            device.name = cloudDevice.name
            device.ip = cloudDevice.ip
            device.accountDeviceID = cloudDevice.id
            device.accountDescription = cloudDevice.description
            device.accountAvailability = cloudDevice.cloudAvailabilityDescription
            device.accountCanImport = cloudDevice.supportsCloudControl
            device.accountConnectionState = .checking
            device.cloudCapabilities = nil
            device.cloudTargetTemperatureRange = nil
            device.cloudColorTemperatureRange = nil
            device.model = cloudDevice.model.isEmpty ? device.model : cloudDevice.model
            if detectedProfile != .automatic {
                device.type = detectedProfile.rawValue
            }
            device.status = DeviceStatus(
                model: device.model,
                power: nil,
                mode: nil,
                temperature: nil,
                humidity: nil,
                filterRemaining: nil,
                updatedAt: nil,
                error: "正在登录后自动确认米家云端状态…",
                raw: nil,
                connectionFailed: false
            )
            refreshed.append(device)
        }

        devices = refreshed
        if let selectedDeviceID,
           devices.contains(where: { $0.id == selectedDeviceID }) {
            self.selectedDeviceID = selectedDeviceID
        } else {
            self.selectedDeviceID = devices.first?.id
        }
        widgetState.clear()
    }

    private func updateStatus(_ status: DeviceStatus, for id: String) {
        guard let index = devices.firstIndex(where: { $0.id == id }) else { return }
        devices[index].status = status
        widgetState.write(device: devices[index])
    }

    private func updateCloudSpec(_ spec: CloudMIoTSpec, for id: String) {
        cloudSpecs[id] = spec
        guard let index = devices.firstIndex(where: { $0.id == id }) else { return }
        devices[index].cloudCapabilities = spec.capabilities
        devices[index].cloudTargetTemperatureRange = spec.property(for: .targetTemperature)?.valueRange
        devices[index].cloudColorTemperatureRange = spec.property(for: .colorTemperature)?.valueRange
        devices[index].accountCanImport = true
        devices[index].accountConnectionState = .online
        devices[index].accountAvailability = "已按 MIoT 实例核对 "
            + String(spec.capabilities.count)
            + " 项可用控制 · "
            + spec.model
    }

    private func updateDeviceMetadata(model: String?, for id: String) {
        guard let index = devices.firstIndex(where: { $0.id == id }) else { return }
        devices[index].model = model
        widgetState.write(device: devices[index])
    }

    private func setDeviceProfile(_ profile: DeviceProfile, model: String?, for id: String) {
        guard let index = devices.firstIndex(where: { $0.id == id }) else { return }
        devices[index].profile = profile
        devices[index].model = model
        UserDefaults.standard.set(profile.rawValue, forKey: profileKey(for: devices[index].ip))
        widgetState.write(device: devices[index])
    }

    private func storedProfile(for ip: String) -> DeviceProfile? {
        guard let raw = UserDefaults.standard.string(forKey: profileKey(for: ip)) else { return nil }
        return DeviceProfile(rawValue: raw)
    }

    private func profileKey(for ip: String) -> String {
        "mijia.local.profile.\(ip)"
    }

    private static func timeString(_ date: Date?) -> String {
        guard let date else { return "刚刚" }
        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm:ss"
        return formatter.string(from: date)
    }
}
