import Foundation
import Security

enum KeychainStore {
    private static let service = "com.sonora.tts.apikeys"

    static func save(key: String, for id: UUID) throws {
        let data = Data(key.utf8)
        let account = id.uuidString

        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
        ]
        let updateStatus = SecItemUpdate(query as CFDictionary, [kSecValueData as String: data] as CFDictionary)
        if updateStatus == errSecSuccess { return }
        guard updateStatus == errSecItemNotFound else {
            throw KeychainError.unhandledError(updateStatus)
        }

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

    static func delete(for id: UUID) throws {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: id.uuidString,
        ]
        let status = SecItemDelete(query as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else {
            throw KeychainError.unhandledError(status)
        }
    }

    enum KeychainError: LocalizedError {
        case unhandledError(OSStatus)
        var errorDescription: String? {
            switch self {
            case .unhandledError(errSecMissingEntitlement):
                return "当前安装包没有钥匙串权限，请使用保留应用标识的签名重新安装。"
            case .unhandledError(let status):
                return "密钥安全存储失败（状态码 \(status)）"
            }
        }
    }
}

@MainActor
final class APIKeyStore: ObservableObject {
    @Published private(set) var keys: [APIKeyItem] = []

    private let metadataKey = SonoraDefaultsKey.apiKeyMetadata
    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        SonoraDefaultsMigration.migrateIfNeeded(defaults: defaults)
        self.defaults = defaults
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

    var hasEnabledKey: Bool {
        keys.contains(where: \.isEnabled)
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
        try checkDuplicate(trimmed)
        let name = label.trimmingCharacters(in: .whitespacesAndNewlines)
        let finalLabel = name.isEmpty ? "Key \(keys.count + 1)" : name
        let item = APIKeyItem(label: finalLabel, rawKey: trimmed)
        try KeychainStore.save(key: trimmed, for: item.id)
        keys.append(item)
        saveMetadata()
        return item
    }

    func addBatchKeys(from multilineText: String) throws -> (added: Int, duplicates: Int) {
        let lines = multilineText
            .components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        var seen = Set(keys.compactMap { secret(for: $0.id) })
        var added: [APIKeyItem] = []
        do {
            for line in lines {
                let parts = line.split(maxSplits: 1, omittingEmptySubsequences: false, whereSeparator: { $0 == "|" || $0 == "｜" })
                let rawKey = String(parts.first ?? "").trimmingCharacters(in: .whitespaces)
                guard !rawKey.isEmpty else {
                    throw NSError(domain: "APIKeyStore", code: 1, userInfo: [NSLocalizedDescriptionKey: "有一行缺少密钥，未导入任何条目。"])
                }
                guard seen.insert(rawKey).inserted else { continue }
                let name = parts.count == 2 ? String(parts[1]).trimmingCharacters(in: .whitespaces) : ""
                let item = APIKeyItem(label: name.isEmpty ? "Key \(keys.count + added.count + 1)" : name, rawKey: rawKey)
                try KeychainStore.save(key: rawKey, for: item.id)
                added.append(item)
            }
        } catch {
            for item in added { try? KeychainStore.delete(for: item.id) }
            throw error
        }
        keys.append(contentsOf: added)
        saveMetadata()
        return (added.count, lines.count - added.count)
    }

    func updateKey(id: UUID, label: String, newRawKey: String?) throws {
        guard let index = keys.firstIndex(where: { $0.id == id }) else { return }
        let trimmedLabel = label.trimmingCharacters(in: .whitespacesAndNewlines)
        if let raw = newRawKey?.trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty {
            try checkDuplicate(raw, excluding: id)
            try KeychainStore.save(key: raw, for: id)
            keys[index].maskedKey = APIKeyItem.mask(raw)
            keys[index].lastStatus = .untested
            keys[index].lastErrorMessage = nil
            keys[index].lastUsedAt = nil
        }
        if !trimmedLabel.isEmpty {
            keys[index].label = trimmedLabel
        }
        saveMetadata()
    }

    func toggleEnabled(id: UUID) {
        guard let index = keys.firstIndex(where: { $0.id == id }) else { return }
        keys[index].isEnabled.toggle()
        saveMetadata()
    }

    func delete(id: UUID) throws {
        try KeychainStore.delete(for: id)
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

    struct BackupKeyRecord {
        let id: UUID
        let label: String
        let rawKey: String
        let isEnabled: Bool
        let createdAt: Date
    }

    /// 从备份恢复 API 密钥；replaceExisting 为 true 时替换现有列表，否则按密钥值去重合并
    func restoreBackupKeys(_ incoming: [BackupKeyRecord], replaceExisting: Bool) throws -> (imported: Int, skipped: Int) {
        var existingIDs = Set(keys.map(\.id))
        var seenSecrets: Set<String> = replaceExisting ? [] : Set(keys.compactMap { secret(for: $0.id) })
        var addedItems: [APIKeyItem] = []
        var skipped = 0

        do {
            for record in incoming {
                let raw = record.rawKey.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !raw.isEmpty else {
                    skipped += 1
                    continue
                }
                guard seenSecrets.insert(raw).inserted else {
                    skipped += 1
                    continue
                }

                // 避免与现有或其他条目的 Keychain account UUID 冲突
                var targetID = record.id
                if existingIDs.contains(targetID) || addedItems.contains(where: { $0.id == targetID }) {
                    targetID = UUID()
                }
                existingIDs.insert(targetID)

                let trimmedLabel = record.label.trimmingCharacters(in: .whitespacesAndNewlines)
                let fallbackIndex = (replaceExisting ? 0 : keys.count) + addedItems.count + 1
                let item = APIKeyItem(
                    id: targetID,
                    label: trimmedLabel.isEmpty ? "Key \(fallbackIndex)" : trimmedLabel,
                    rawKey: raw,
                    isEnabled: record.isEnabled,
                    lastStatus: .untested,
                    lastErrorMessage: nil,
                    lastUsedAt: nil,
                    createdAt: record.createdAt
                )
                try KeychainStore.save(key: raw, for: item.id)
                addedItems.append(item)
            }
        } catch {
            for item in addedItems {
                try? KeychainStore.delete(for: item.id)
            }
            throw error
        }

        if replaceExisting {
            let oldIDs = keys.map(\.id)
            let newIDs = Set(addedItems.map(\.id))
            keys = addedItems
            saveMetadata()
            for oldID in oldIDs where !newIDs.contains(oldID) {
                try? KeychainStore.delete(for: oldID)
            }
        } else {
            keys.append(contentsOf: addedItems)
            saveMetadata()
        }

        return (addedItems.count, skipped)
    }

    private func loadMetadata() {
        guard let data = defaults.data(forKey: metadataKey),
              let decoded = try? JSONDecoder().decode([APIKeyItem].self, from: data) else {
            return
        }
        keys = decoded
    }

    private func saveMetadata() {
        if let data = try? JSONEncoder().encode(keys) {
            defaults.set(data, forKey: metadataKey)
        }
    }

    private func checkDuplicate(_ raw: String, excluding id: UUID? = nil) throws {
        if keys.contains(where: { $0.id != id && secret(for: $0.id) == raw }) {
            throw NSError(domain: "APIKeyStore", code: 2, userInfo: [NSLocalizedDescriptionKey: "这条密钥已在密钥池中。"])
        }
    }
}
