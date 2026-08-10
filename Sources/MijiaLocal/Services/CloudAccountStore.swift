import Foundation

/// Stores only non-secret context about the last cloud login.
/// Passwords and cloud session secrets are never written to UserDefaults.
/// The optional QR session is stored separately in macOS Keychain.
struct CloudAccountStore {
    private let defaults = UserDefaults.standard

    private let accountIDKey = "mijia.cloud.accountID"
    private let accountLabelKey = "mijia.cloud.accountLabel"
    private let regionKey = "mijia.cloud.region"
    private let lastLoginAtKey = "mijia.cloud.lastLoginAt"

    var lastRegion: String {
        let region = defaults.string(forKey: regionKey) ?? "cn"
        return region.isEmpty ? "cn" : region
    }

    func record(accountID: String, accountLabel: String? = nil, region: String) {
        let trimmedID = accountID.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedID.isEmpty else { return }

        defaults.set(trimmedID, forKey: accountIDKey)
        if let accountLabel {
            let trimmedLabel = accountLabel.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmedLabel.isEmpty {
                defaults.set(trimmedLabel, forKey: accountLabelKey)
            }
        }
        defaults.set(region, forKey: regionKey)
        defaults.set(Date(), forKey: lastLoginAtKey)
    }

    var summary: String? {
        guard let accountID = defaults.string(forKey: accountIDKey), !accountID.isEmpty else {
            return nil
        }

        let label = defaults.string(forKey: accountLabelKey)
        let region = defaults.string(forKey: regionKey) ?? "未知地区"
        let accountText = label.map { "\($0)（ID \(accountID)）" } ?? "ID \(accountID)"
        return "\(accountText)，地区：\(regionName(region))"
    }

    func clear() {
        defaults.removeObject(forKey: accountIDKey)
        defaults.removeObject(forKey: accountLabelKey)
        defaults.removeObject(forKey: regionKey)
        defaults.removeObject(forKey: lastLoginAtKey)
    }

    private func regionName(_ region: String) -> String {
        switch region {
        case "cn": return "中国大陆"
        case "sg": return "新加坡"
        case "us": return "美国"
        case "de": return "德国"
        case "ru": return "俄罗斯"
        case "i2": return "其他地区"
        case "all": return "全部地区"
        default: return region
        }
    }
}
