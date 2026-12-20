import Foundation
import Observation
import PrismKit
import Security

/// Thread-safe mirror of the stored cookie for the network client's `@Sendable` closure.
final class CookieBox: @unchecked Sendable {
    private let lock = NSLock()
    private var storage: String?

    func get() -> String? {
        lock.lock()
        defer { lock.unlock() }
        return storage
    }

    func set(_ value: String?) {
        lock.lock()
        storage = value
        lock.unlock()
    }
}

/// Stores the pasted YouTube Music cookie header in the iOS Keychain. Never logged.
@MainActor
@Observable
final class CookieStore {
    private(set) var cookie: String?
    nonisolated let box = CookieBox()

    private let service = "com.prism.music.ios"
    private let account = "youtube-cookie"

    init() {
        let loaded = Self.load(service: service, account: account)
        cookie = loaded
        box.set(loaded)
    }

    /// Normalizes and saves a pasted Cookie header. Returns false for empty input or a Keychain failure.
    @discardableResult
    func save(_ raw: String) -> Bool {
        guard let normalized = CookieHeader.normalize(raw) else { return false }
        guard Self.store(normalized, service: service, account: account) else { return false }
        cookie = normalized
        box.set(normalized)
        return true
    }

    func clear() {
        Self.delete(service: service, account: account)
        cookie = nil
        box.set(nil)
    }

    private static func load(service: String, account: String) -> String? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        var item: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &item)
        guard status == errSecSuccess, let data = item as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    private static func store(_ value: String, service: String, account: String) -> Bool {
        guard let data = value.data(using: .utf8) else { return false }
        let baseQuery: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account
        ]
        SecItemDelete(baseQuery as CFDictionary)
        var attributes = baseQuery
        attributes[kSecValueData as String] = data
        attributes[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        return SecItemAdd(attributes as CFDictionary, nil) == errSecSuccess
    }

    private static func delete(service: String, account: String) {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account
        ]
        SecItemDelete(query as CFDictionary)
    }
}
