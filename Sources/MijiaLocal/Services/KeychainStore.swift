import Foundation
import LocalAuthentication
import Security

enum TokenReadResult {
    case token(String)
    case missing
    case invalid
    case unavailable
}

final class KeychainStore: @unchecked Sendable {
    private final class ReadResult: @unchecked Sendable {
        private let lock = NSLock()
        private var result: TokenReadResult?

        func set(_ result: TokenReadResult) {
            lock.lock()
            self.result = result
            lock.unlock()
        }

        func get() -> TokenReadResult? {
            lock.lock()
            let result = self.result
            lock.unlock()
            return result
        }
    }

    private let service = "com.codex.MijiaLocal"
    private let cloudSessionService = "com.codex.MijiaLocal.cloud-session"
    private let cloudSessionAccount = "default"
    private static let readQueue = DispatchQueue(label: "com.codex.MijiaLocal.keychain-read", qos: .utility)

    func readToken(for ip: String, allowingInteraction: Bool = false) -> String? {
        guard case .token(let token) = readTokenResult(for: ip, allowingInteraction: allowingInteraction) else {
            return nil
        }
        return token
    }

    func readTokenResult(for ip: String, allowingInteraction: Bool = false) -> TokenReadResult {
        let result = ReadResult()
        let signal = DispatchSemaphore(value: 0)
        let service = self.service
        Self.readQueue.async {
            var query: [String: Any] = [
                kSecClass as String: kSecClassGenericPassword,
                kSecAttrService as String: service,
                kSecAttrAccount as String: ip,
                kSecReturnData as String: true,
                kSecMatchLimit as String: kSecMatchLimitOne
            ]
            if allowingInteraction {
                let authenticationContext = LAContext()
                authenticationContext.interactionNotAllowed = false
                authenticationContext.localizedReason = "读取米家设备本地 token"
                query[kSecUseAuthenticationContext as String] = authenticationContext
            } else {
                // The legacy item may have an ACL. This value tells Security
                // to fail instead of presenting a password sheet during an
                // automatic refresh; the explicit retry path can still show
                // the system authorization UI.
                query[kSecUseAuthenticationUI as String] = "u_AuthUIF" as NSString
            }

            var value: CFTypeRef?
            let status = SecItemCopyMatching(query as CFDictionary, &value)
            if status == errSecSuccess,
               let data = value as? Data,
               let token = String(data: data, encoding: .utf8),
               MiioToken.isUsable(token) {
                result.set(.token(token))
            } else if status == errSecSuccess {
                // Do not let stale/placeholder keychain data look like a
                // usable miIO token. The UI can then ask the user to import
                // the device again instead of failing later in miio.
                result.set(.invalid)
            } else if status == errSecItemNotFound {
                result.set(.missing)
            } else {
                result.set(.unavailable)
            }
            signal.signal()
        }

        let timeout: DispatchTime = .now() + (allowingInteraction ? 30 : 3)
        guard signal.wait(timeout: timeout) == .success,
              let readResult = result.get() else {
            return .unavailable
        }
        return readResult
    }

    @discardableResult
    func saveToken(_ token: String, for ip: String) -> Bool {
        let normalizedToken = token.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !ip.isEmpty,
              MiioToken.isUsable(normalizedToken) else {
            return false
        }
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: ip
        ]
        // Replace the item so tokens created by an older ad-hoc build do not
        // retain an obsolete access-control list.
        SecItemDelete(query as CFDictionary)
        var addQuery = query
        addQuery[kSecValueData as String] = Data(normalizedToken.utf8)
        addQuery[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
        return SecItemAdd(addQuery as CFDictionary, nil) == errSecSuccess
    }

    func deleteToken(for ip: String) {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: ip
        ]
        SecItemDelete(query as CFDictionary)
    }

    /// Stores only the short-lived QR login session, never the Xiaomi account
    /// password. Keeping this in a separate Keychain service prevents the
    /// remembered cloud session from being confused with a device miIO token.
    @discardableResult
    func saveCloudSession(_ session: CloudQRSession) -> Bool {
        guard session.isUsable,
              let data = try? JSONEncoder().encode(session) else {
            return false
        }

        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: cloudSessionService,
            kSecAttrAccount as String: cloudSessionAccount
        ]
        SecItemDelete(query as CFDictionary)

        var addQuery = query
        addQuery[kSecValueData as String] = data
        addQuery[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
        return SecItemAdd(addQuery as CFDictionary, nil) == errSecSuccess
    }

    func readCloudSession() -> CloudQRSession? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: cloudSessionService,
            kSecAttrAccount as String: cloudSessionAccount,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne,
            // Automatic restore must never present a Keychain authorization
            // sheet while the app is launching.
            kSecUseAuthenticationUI as String: "u_AuthUIF" as NSString
        ]

        var value: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &value) == errSecSuccess else {
            return nil
        }
        guard let data = value as? Data,
              let session = try? JSONDecoder().decode(CloudQRSession.self, from: data),
              session.isUsable else {
            deleteCloudSession()
            return nil
        }
        return session
    }

    func deleteCloudSession() {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: cloudSessionService,
            kSecAttrAccount as String: cloudSessionAccount
        ]
        SecItemDelete(query as CFDictionary)
    }
}
