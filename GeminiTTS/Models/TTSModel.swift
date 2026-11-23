import Foundation

/// 官方文档中的 5 个 Gemini TTS 模型
enum GeminiTTSModel: String, CaseIterable, Identifiable, Codable, Hashable {
    case flash38 = "gemini-3.8-flash-tts"
    case flashLite38 = "gemini-3.8-flash-lite-tts"
    case flashPreview31 = "gemini-3.1-flash-tts-preview"
    case pro25 = "gemini-2.5-pro-preview-tts"
    case flash25 = "gemini-2.5-flash-preview-tts"

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .flash38: return "Gemini 3.8 Flash TTS"
        case .flashLite38: return "Gemini 3.8 Flash-Lite TTS"
        case .flashPreview31: return "Gemini 3.1 Flash TTS"
        case .pro25: return "Gemini 2.5 Pro TTS"
        case .flash25: return "Gemini 2.5 Flash TTS"
        }
    }

    var shortName: String {
        switch self {
        case .flash38: return "3.8 Flash"
        case .flashLite38: return "3.8 Flash-Lite"
        case .flashPreview31: return "3.1 Flash"
        case .pro25: return "2.5 Pro"
        case .flash25: return "2.5 Flash"
        }
    }

    var badgeText: String {
        switch self {
        case .flash38: return "旗舰推荐"
        case .flashLite38: return "高速经济"
        case .flashPreview31: return "预览版"
        case .pro25: return "Pro 质感"
        case .flash25: return "经典快速"
        }
    }

    var summary: String {
        switch self {
        case .flash38:
            return "132 种语言 · 录音室级声学保真度、方言口音与长篇叙事稳定性最佳"
        case .flashLite38:
            return "103 种语言 · 低延迟高吞吐，适合日常朗读与大批量合成"
        case .flashPreview31:
            return "支持细腻节奏与表达控制的 3.1 预览版 TTS 模型"
        case .pro25:
            return "Gemini 2.5 Pro 语音合成，播客与旁白质感沉稳自然"
        case .flash25:
            return "Gemini 2.5 Flash 语音合成，响应迅速，兼顾成本与自然度"
        }
    }

    /// 是否属于 Gemini 3.8 架构（使用 Interactions API 与 speech_metadata.style）
    var isGemini38: Bool {
        switch self {
        case .flash38, .flashLite38:
            return true
        case .flashPreview31, .pro25, .flash25:
            return false
        }
    }

    /// 当主 ID 在某些端点返回 404 时可尝试的备用官方 ID（如 Vertex/Cloud 别名）
    var fallbackModelID: String? {
        switch self {
        case .pro25: return "gemini-2.5-pro-tts"
        case .flash25: return "gemini-2.5-flash-tts"
        default: return nil
        }
    }

    /// 单次请求建议的最大字符数（超过后自动按自然句切分并无缝拼接 WAV）
    var recommendedChunkLimit: Int {
        switch self {
        case .flash38, .flashLite38:
            return 900
        case .flashPreview31, .pro25, .flash25:
            return 600
        }
    }
}
