import XCTest
@testable import MijiaLocal

final class KeychainStoreTests: XCTestCase {
    func testSaveAndReadUsesCurrentKeychainItem() {
        let ip = "__mijia-local-keychain-test__"
        let token = "0123456789abcdef0123456789abcdef"
        let store = KeychainStore()
        defer { store.deleteToken(for: ip) }

        XCTAssertTrue(store.saveToken(token, for: ip))
        guard case .token(let readToken) = store.readTokenResult(for: ip) else {
            XCTFail("freshly saved test token should be readable")
            return
        }
        XCTAssertEqual(readToken, token)
    }

    func testSaveNormalizesHexToken() {
        let ip = "__mijia-local-keychain-test-normalize__"
        let token = "  ABCDEF0123456789ABCDEF0123456789  "
        let store = KeychainStore()
        defer { store.deleteToken(for: ip) }

        XCTAssertTrue(store.saveToken(token, for: ip))
        XCTAssertEqual(
            store.readToken(for: ip),
            token.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        )
    }

    func testCloudSessionRoundTripsWithoutUsingTheDeviceTokenItem() {
        let store = KeychainStore()
        store.deleteCloudSession()
        defer { store.deleteCloudSession() }

        let session = CloudQRSession(
            userID: "6978058",
            ssecurity: "test-ssecurity",
            serviceToken: "test-service-token"
        )

        XCTAssertTrue(store.saveCloudSession(session))
        XCTAssertEqual(store.readCloudSession(), session)
    }

    func testCloudSessionRejectsEmptySecrets() {
        let store = KeychainStore()
        store.deleteCloudSession()

        let invalidSession = CloudQRSession(userID: "6978058", ssecurity: "", serviceToken: "token")
        XCTAssertFalse(store.saveCloudSession(invalidSession))
        XCTAssertNil(store.readCloudSession())
    }
}
