import Foundation

enum APIKeyStatus: String, Codable {
    case untested
    case healthy
    case rateLimited
    case invalid
    case failed

    var label: String {
        switch self {
        case .untested: return "待验证"
        case .healthy: return "正常"
        case .rateLimited: return "配额受限"
        case .invalid: return "密钥无效"
        case .failed: return "最近失败"
        }
    }
}

struct APIKeyItem: Identifiable, Codable, Hashable {
    let id: UUID
    var label: String
    var maskedKey: String
    var isEnabled: Bool
    var lastStatus: APIKeyStatus
    var lastErrorMessage: String?
    var lastUsedAt: Date?
    var createdAt: Date

    init(
        id: UUID = UUID(),
        label: String,
        rawKey: String,
        isEnabled: Bool = true,
        lastStatus: APIKeyStatus = .untested,
        lastErrorMessage: String? = nil,
        lastUsedAt: Date? = nil,
        createdAt: Date = Date()
    ) {
        self.id = id
        self.label = label
        self.maskedKey = Self.mask(rawKey)
        self.isEnabled = isEnabled
        self.lastStatus = lastStatus
        self.lastErrorMessage = lastErrorMessage
        self.lastUsedAt = lastUsedAt
        self.createdAt = createdAt
    }

    static func mask(_ raw: String) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count > 10 else {
            return String(repeating: "•", count: max(4, trimmed.count))
        }
        let prefix = trimmed.prefix(6)
        let suffix = trimmed.suffix(4)
        return "\(prefix)…\(suffix)"
    }
}

enum ExportAudioFormat: String, CaseIterable, Identifiable, Codable {
    case wav = "wav"
    case m4a = "m4a"

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .wav: return "WAV 无损"
        case .m4a: return "M4A 轻量"
        }
    }

    var detailText: String {
        switch self {
        case .wav: return "24kHz 16-bit 原始无损音质"
        case .m4a: return "AAC 压缩，体积更小便于分享"
        }
    }
}
