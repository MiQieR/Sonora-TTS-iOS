import Foundation

/// Voice Replication 支持的 API 渠道（两套官方文档的授权声明措辞存在细微差异）
enum VoiceReplicationAPIChannel: String, CaseIterable, Identifiable, Codable {
    case googleCloud = "google_cloud"
    case geminiDeveloperAPI = "gemini_developer_api"

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .googleCloud: return "Google Cloud"
        case .geminiDeveloperAPI: return "Gemini API"
        }
    }

    var detailSubtitle: String {
        switch self {
        case .googleCloud: return "Google Cloud / Vertex AI 官方逐字声明"
        case .geminiDeveloperAPI: return "Google AI Studio / Gemini Developer API 官方逐字声明"
        }
    }
}

/// 声音复刻所需的语言授权声明条目
struct VoiceReplicationConsentStatement: Identifiable, Hashable {
    let languageCode: String
    let languageDisplayName: String
    let statement: String

    var id: String { languageCode }
}

/// 官方 Voice Replication 逐字朗读声明目录及音频规格约束（供未来声音复刻模块直接复用）
enum VoiceReplicationConsentCatalog {
    /// 官方要求的音频采样格式规格
    static let requiredSampleRateHz = 24_000
    static let requiredBitDepth = 16
    static let requiredChannelCount = 1
    static let requiredFormatDescription = "24kHz · 16-bit 线性 PCM 单声道 WAV"

    static func statements(for channel: VoiceReplicationAPIChannel) -> [VoiceReplicationConsentStatement] {
        switch channel {
        case .googleCloud:
            return googleCloudStatements
        case .geminiDeveloperAPI:
            return geminiDeveloperAPIStatements
        }
    }

    static func statement(for languageCode: String, channel: VoiceReplicationAPIChannel = .googleCloud) -> VoiceReplicationConsentStatement {
        let list = statements(for: channel)
        return list.first(where: { $0.languageCode.caseInsensitiveCompare(languageCode) == .orderedSame }) ?? list[0]
    }

    /// 来源：https://docs.cloud.google.com/gemini/platform/models/text-to-speech/voice-replication
    static let googleCloudStatements: [VoiceReplicationConsentStatement] = [
        VoiceReplicationConsentStatement(
            languageCode: "zh-CN",
            languageDisplayName: "简体中文（普通话）",
            statement: "我是这段声音的所有者，并已同意通过 Google Cloud 创建我的声音合成模型。"
        ),
        VoiceReplicationConsentStatement(
            languageCode: "en-US",
            languageDisplayName: "English",
            statement: "I am the owner of this voice and I consent to Google using this voice to create a synthetic voice model."
        ),
        VoiceReplicationConsentStatement(
            languageCode: "ja-JP",
            languageDisplayName: "日本語",
            statement: "私はこの声の所有者であり、Google がこの声を使用して合成音声モデルを作成することに同意します。"
        ),
        VoiceReplicationConsentStatement(
            languageCode: "ko-KR",
            languageDisplayName: "한국어",
            statement: "나는 이 목소리의 소유자이며, Google이 이 목소리를 사용하여 합성 음성 모델을 만드는 것에 동의합니다."
        ),
        VoiceReplicationConsentStatement(
            languageCode: "fr-FR",
            languageDisplayName: "Français",
            statement: "Je suis le propriétaire de cette voix et j'accepte que Google utilise cette voix pour créer un modèle vocal synthétique."
        ),
        VoiceReplicationConsentStatement(
            languageCode: "de-DE",
            languageDisplayName: "Deutsch",
            statement: "Ich bin der Eigentümer dieser Stimme und stimme zu, dass Google diese Stimme verwendet, um ein synthetisches Sprachmodell zu erstellen."
        ),
        VoiceReplicationConsentStatement(
            languageCode: "es-ES",
            languageDisplayName: "Español",
            statement: "Soy el propietario de esta voz y doy mi consentimiento para que Google utilice esta voz para crear un modelo de voz sintética."
        ),
    ]

    /// 来源：https://ai.google.dev/gemini-api/docs/voice-replication
    static let geminiDeveloperAPIStatements: [VoiceReplicationConsentStatement] = [
        VoiceReplicationConsentStatement(
            languageCode: "zh-CN",
            languageDisplayName: "简体中文（普通话）",
            statement: "我是此声音的拥有者并授权谷歌使用此声音创建语音合成模型"
        ),
        VoiceReplicationConsentStatement(
            languageCode: "en-US",
            languageDisplayName: "English",
            statement: "I am the owner of this voice and I consent to Google using this voice to create a synthetic voice model."
        ),
        VoiceReplicationConsentStatement(
            languageCode: "ja-JP",
            languageDisplayName: "日本語",
            statement: "私はこの声の所有者であり、Google がこの声を使用して合成音声モデルを作成することに同意します。"
        ),
        VoiceReplicationConsentStatement(
            languageCode: "ko-KR",
            languageDisplayName: "한국어",
            statement: "나는 이 목소리의 소유자이며, Google이 이 목소리를 사용하여 합성 음성 모델을 만드는 것에 동의합니다."
        ),
    ]
}
