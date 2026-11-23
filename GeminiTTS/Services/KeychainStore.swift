import Foundation
import Security

enum KeychainStore {
    private static let service = "com.geminitts.studio.apikeys"

    static func save(key: String, for id: UUID) throws {
        let data = Data(key.utf8)
        let account = id.uuidString

        let deleteQuery: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
        ]
        SecItemDelete(deleteQuery as CFDictionary)

        let addQuery: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecValueData as String: data,
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly,
        ]
        let status = SecItemAdd(addQuery as CFDictionary, nil)
        guard status == errSecSuccess else {
            throw KeychainError.unhandledError(status)
        }
    }

    static func load(for id: UUID) -> String? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: id.uuidString,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne,
        ]
        var item: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &item)
        guard status == errSecSuccess, let data = item as? Data else {
            return nil
        }
        return String(data: data, encoding: .utf8)
    }

    static func delete(for id: UUID) {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: id.uuidString,
        ]
        SecItemDelete(query as CFDictionary)
    }

    enum KeychainError: LocalizedError {
        case unhandledError(OSStatus)
        var errorDescription: String? {
            switch self {
            case .unhandledError(let status):
                return "密钥安全存储失败（状态码 \(status)）"
            }
        }
    }
}

@MainActor
final class APIKeyStore: ObservableObject {
    @Published private(set) var keys: [APIKeyItem] = []

    private let metadataKey = "gemini_tts_api_key_metadata_v1"

    init() {
        loadMetadata()
    }

    var enabledKeysWithSecrets: [(item: APIKeyItem, secret: String)] {
        keys.compactMap { item in
            guard item.isEnabled, let secret = KeychainStore.load(for: item.id), !secret.isEmpty else {
                return nil
            }
            return (item, secret)
        }
    }

    var hasUsableKey: Bool {
        !enabledKeysWithSecrets.isEmpty
    }

    func secret(for id: UUID) -> String? {
        KeychainStore.load(for: id)
    }

    @discardableResult
    func addKey(label: String, rawKey: String) throws -> APIKeyItem {
        let trimmed = rawKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            throw NSError(domain: "APIKeyStore", code: 1, userInfo: [NSLocalizedDescriptionKey: "API Key 不能为空"])
        }
        let finalLabel = label.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? "Key \(keys.count + 1)"
            : label.trimmingCharacters(in: .whitespacesAndNewlines)
        let item = APIKeyItem(label: finalLabel, rawKey: trimmed)
        try KeychainStore.save(key: trimmed, for: item.id)
        keys.append(item)
        saveMetadata()
        return item
    }

    func addBatchKeys(from multilineText: String) throws -> Int {
        let lines = multilineText
            .components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        var added = 0
        for line in lines {
            // 支持 "备注: AIza..." 或纯 "AIza..."
            let parts = line.split(separator: ":", maxSplits: 1).map { String($0).trimmingCharacters(in: .whitespaces) }
            if parts.count == 2, parts[1].count >= 16, !parts[0].hasPrefix("AIza") {
                try addKey(label: parts[0], rawKey: parts[1])
            } else {
                try addKey(label: "Key \(keys.count + 1)", rawKey: line)
            }
            added += 1
        }
        return added
    }

    func updateKey(id: UUID, label: String, newRawKey: String?) throws {
        guard let index = keys.firstIndex(where: { $0.id == id }) else { return }
        let trimmedLabel = label.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedLabel.isEmpty {
            keys[index].label = trimmedLabel
        }
        if let raw = newRawKey?.trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty {
            try KeychainStore.save(key: raw, for: id)
            keys[index].maskedKey = APIKeyItem.mask(raw)
            keys[index].lastStatus = .untested
            keys[index].lastErrorMessage = nil
        }
        saveMetadata()
    }

    func toggleEnabled(id: UUID) {
        guard let index = keys.firstIndex(where: { $0.id == id }) else { return }
        keys[index].isEnabled.toggle()
        saveMetadata()
    }

    func delete(id: UUID) {
        KeychainStore.delete(for: id)
        keys.removeAll(where: { $0.id == id })
        saveMetadata()
    }

    func move(from source: IndexSet, to destination: Int) {
        keys.move(fromOffsets: source, toOffset: destination)
        saveMetadata()
    }

    func moveUp(id: UUID) {
        guard let index = keys.firstIndex(where: { $0.id == id }), index > 0 else { return }
        keys.swapAt(index, index - 1)
        saveMetadata()
    }

    func recordResult(id: UUID, status: APIKeyStatus, errorMessage: String?) {
        guard let index = keys.firstIndex(where: { $0.id == id }) else { return }
        keys[index].lastStatus = status
        keys[index].lastErrorMessage = errorMessage
        keys[index].lastUsedAt = Date()
        saveMetadata()
    }

    private func loadMetadata() {
        guard let data = UserDefaults.standard.data(forKey: metadataKey),
              let decoded = try? JSONDecoder().decode([APIKeyItem].self, from: data) else {
            return
        }
        keys = decoded
    }

    private func saveMetadata() {
        if let data = try? JSONEncoder().encode(keys) {
            UserDefaults.standard.set(data, forKey: metadataKey)
        }
    }
}
