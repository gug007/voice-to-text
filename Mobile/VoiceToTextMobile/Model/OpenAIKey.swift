import Foundation
import Observation
import Security

nonisolated enum OpenAIKeychain {
    private static let service = "voice-to-text-ai.VoiceToText.iOS"
    private static let account = "openai-api-key"

    private static var baseQuery: [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
        ]
    }

    static func read() -> String? {
        var query = baseQuery
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var item: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &item) == errSecSuccess,
              let data = item as? Data,
              let key = String(data: data, encoding: .utf8),
              !key.isEmpty else { return nil }
        return key
    }

    @discardableResult
    static func write(_ key: String) -> Bool {
        SecItemDelete(baseQuery as CFDictionary)
        var query = baseQuery
        query[kSecValueData as String] = Data(key.utf8)
        query[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
        return SecItemAdd(query as CFDictionary, nil) == errSecSuccess
    }

    static func clear() {
        SecItemDelete(baseQuery as CFDictionary)
    }
}

@Observable
final class OpenAIKeyStore {
    static let shared = OpenAIKeyStore()

    private(set) var suffix: String?
    private(set) var isChecking = false
    /// What the last check said about the saved key. Nil until one has run
    /// since launch, or for a key saved before checks existed.
    private(set) var check: OpenAIChat.KeyCheck?
    var hasKey: Bool { suffix != nil }

    private init() {
        suffix = Self.suffix(of: OpenAIKeychain.read())
    }

    /// Checks `raw` with OpenAI, then saves it unless OpenAI turned it down.
    /// Returns why it wasn't saved, or nil once it is.
    func save(_ raw: String) async -> String? {
        let key = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty, !isChecking else { return nil }
        isChecking = true
        defer { isChecking = false }
        let result = await OpenAIChat.checkKey(key)
        if case .rejected(let message) = result { return message }
        guard OpenAIKeychain.write(key) else { return "The key couldn't be saved to the Keychain." }
        suffix = Self.suffix(of: key)
        check = result
        return nil
    }

    /// Checks the saved key again, for one saved before checks existed or
    /// after fixing something on OpenAI's side.
    func recheck() async {
        guard !isChecking, let key = OpenAIKeychain.read() else { return }
        isChecking = true
        defer { isChecking = false }
        check = await OpenAIChat.checkKey(key)
    }

    func clear() {
        OpenAIKeychain.clear()
        suffix = nil
        check = nil
    }

    private static func suffix(of key: String?) -> String? {
        key.map { String($0.suffix(4)) }
    }
}
