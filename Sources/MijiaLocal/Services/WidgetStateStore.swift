import Foundation

struct WidgetStateStore {
    private static let writeQueue = DispatchQueue(label: "com.codex.MijiaLocal.widget-state-write", qos: .utility)
    private static let stateFilename = "widget-state.json"

    /// Clears a previously published status after the user removes or
    /// replaces a token. This is deliberately explicit: discovery alone must
    /// not touch the protected App Group before widget setup is complete.
    func clear() {
        writeState([
            "deviceName": "米家空调插座",
            "subtitle": "请打开本地面板配置",
            "power": "—",
            "actionTitle": "打开本地面板"
        ])
    }

    func write(device: MiioDevice?) {
        // Do not touch the protected App Group merely because LAN discovery
        // found a device with no usable token. Wait until a real status or a
        // concrete device error exists; this avoids an unnecessary macOS
        // "access other App data" prompt before local setup is complete.
        if let device {
            guard device.status.power != nil || device.status.error != nil else {
                return
            }
        } else {
            return
        }

        // CFPreferences can wait for cfprefsd indefinitely on some macOS
        // versions. Use an atomic file in the same App Group instead; it is
        // shared with the widget but contains display state only.
        let state: [String: String]
        if let device {
            let subtitle: String
            if let error = device.status.error {
                subtitle = error
            } else if device.status.power == nil {
                subtitle = "已发现，等待本地 token"
            } else {
                subtitle = "局域网状态已更新"
            }
            let actionTitle: String
            if let power = device.status.power {
                actionTitle = power ? device.profile.powerOffTitle : device.profile.powerOnTitle
            } else {
                actionTitle = "打开本地面板"
            }
            state = [
                "deviceName": device.name,
                "subtitle": subtitle,
                "power": device.status.power.map { $0 ? "开启" : "关闭" } ?? "—",
                "actionTitle": actionTitle
            ]
        } else {
            state = [
                "deviceName": "米家空调插座",
                "subtitle": "等待局域网设备",
                "power": "—",
                "actionTitle": "打开本地面板"
            ]
        }
        writeState(state)
    }

    private func writeState(_ state: [String: String]) {
        Self.writeQueue.async {
            guard let url = Self.stateURL() else {
                return
            }
            guard JSONSerialization.isValidJSONObject(state),
                  let data = try? JSONSerialization.data(withJSONObject: state, options: []) else {
                return
            }
            try? data.write(to: url, options: .atomic)
        }
    }

    private static func stateURL() -> URL? {
        let groupIdentifier = Bundle.main.object(forInfoDictionaryKey: "MijiaAppGroupIdentifier") as? String
        if let groupIdentifier,
           !groupIdentifier.isEmpty,
           let container = FileManager.default.containerURL(
               forSecurityApplicationGroupIdentifier: groupIdentifier
           ) {
            return container.appendingPathComponent(stateFilename, isDirectory: false)
        }

        // An ad-hoc build has no Apple Team ID, so macOS rejects an App Group
        // entitlement. Keep the local widget useful by sharing display-only
        // state in the user's Application Support folder instead.
        guard let applicationSupport = FileManager.default.urls(
            for: .applicationSupportDirectory,
            in: .userDomainMask
        ).first else {
            return nil
        }
        let directory = applicationSupport.appendingPathComponent("MijiaLocal", isDirectory: true)
        try? FileManager.default.createDirectory(
            at: directory,
            withIntermediateDirectories: true,
            attributes: nil
        )
        return directory.appendingPathComponent(stateFilename, isDirectory: false)
    }
}
