import Foundation
import NaturalLanguage

struct TTSLanguage: Identifiable, Hashable, Codable {
    let code: String
    let displayName: String
    let nativeName: String
    /// 供手动指定语言时向 Gemini TTS 传递的自然语言指示词
    let promptDescriptor: String

    var id: String { code }
    var isAuto: Bool { code == "auto" }

    static let auto = TTSLanguage(
        code: "auto",
        displayName: "自动识别",
        nativeName: "Auto Detect",
        promptDescriptor: ""
    )

    static let allLanguages: [TTSLanguage] = [
        .auto,
        TTSLanguage(code: "zh-CN", displayName: "中文（普通话）", nativeName: "简体中文", promptDescriptor: "Mandarin Chinese"),
        TTSLanguage(code: "zh-TW", displayName: "中文（台湾国语）", nativeName: "繁體中文", promptDescriptor: "Taiwanese Mandarin Chinese"),
        TTSLanguage(code: "yue-HK", displayName: "中文（粤语）", nativeName: "廣東話", promptDescriptor: "Cantonese"),
        TTSLanguage(code: "en-US", displayName: "英语（美国）", nativeName: "English (US)", promptDescriptor: "American English"),
        TTSLanguage(code: "en-GB", displayName: "英语（英国）", nativeName: "English (UK)", promptDescriptor: "British English"),
        TTSLanguage(code: "ja-JP", displayName: "日语", nativeName: "日本語", promptDescriptor: "Japanese"),
        TTSLanguage(code: "ko-KR", displayName: "韩语", nativeName: "한국어", promptDescriptor: "Korean"),
        TTSLanguage(code: "fr-FR", displayName: "法语", nativeName: "Français", promptDescriptor: "French"),
        TTSLanguage(code: "de-DE", displayName: "德语", nativeName: "Deutsch", promptDescriptor: "German"),
        TTSLanguage(code: "es-ES", displayName: "西班牙语", nativeName: "Español", promptDescriptor: "Spanish"),
        TTSLanguage(code: "pt-BR", displayName: "葡萄牙语（巴西）", nativeName: "Português", promptDescriptor: "Brazilian Portuguese"),
        TTSLanguage(code: "ru-RU", displayName: "俄语", nativeName: "Русский", promptDescriptor: "Russian"),
        TTSLanguage(code: "it-IT", displayName: "意大利语", nativeName: "Italiano", promptDescriptor: "Italian"),
        TTSLanguage(code: "ar-SA", displayName: "阿拉伯语", nativeName: "العربية", promptDescriptor: "Arabic"),
        TTSLanguage(code: "th-TH", displayName: "泰语", nativeName: "ไทย", promptDescriptor: "Thai"),
        TTSLanguage(code: "vi-VN", displayName: "越南语", nativeName: "Tiếng Việt", promptDescriptor: "Vietnamese"),
        TTSLanguage(code: "id-ID", displayName: "印度尼西亚语", nativeName: "Bahasa Indonesia", promptDescriptor: "Indonesian"),
        TTSLanguage(code: "hi-IN", displayName: "印地语", nativeName: "हिन्दी", promptDescriptor: "Hindi"),
        TTSLanguage(code: "tr-TR", displayName: "土耳其语", nativeName: "Türkçe", promptDescriptor: "Turkish"),
        TTSLanguage(code: "nl-NL", displayName: "荷兰语", nativeName: "Nederlands", promptDescriptor: "Dutch"),
        TTSLanguage(code: "pl-PL", displayName: "波兰语", nativeName: "Polski", promptDescriptor: "Polish"),
        TTSLanguage(code: "uk-UA", displayName: "乌克兰语", nativeName: "Українська", promptDescriptor: "Ukrainian"),
        TTSLanguage(code: "ms-MY", displayName: "马来语", nativeName: "Bahasa Melayu", promptDescriptor: "Malay"),
        TTSLanguage(code: "fil-PH", displayName: "菲律宾语", nativeName: "Filipino", promptDescriptor: "Filipino"),
        TTSLanguage(code: "sv-SE", displayName: "瑞典语", nativeName: "Svenska", promptDescriptor: "Swedish"),
        TTSLanguage(code: "el-GR", displayName: "希腊语", nativeName: "Ελληνικά", promptDescriptor: "Greek"),
        TTSLanguage(code: "bn-IN", displayName: "孟加拉语", nativeName: "বাংলা", promptDescriptor: "Bengali"),
    ]

    static func language(forCode code: String) -> TTSLanguage {
        allLanguages.first(where: { $0.code == code }) ?? .auto
    }

    /// 本地轻量语种识别，用于在“自动识别”模式下给用户即时反馈
    static func detectDisplayName(for text: String) -> String? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count >= 2 else { return nil }
        let recognizer = NLLanguageRecognizer()
        recognizer.processString(trimmed)
        guard let dominant = recognizer.dominantLanguage else { return nil }
        switch dominant {
        case .simplifiedChinese: return "简体中文"
        case .traditionalChinese: return "繁体中文"
        case .english: return "英语"
        case .japanese: return "日语"
        case .korean: return "韩语"
        case .french: return "法语"
        case .german: return "德语"
        case .spanish: return "西班牙语"
        case .portuguese: return "葡萄牙语"
        case .russian: return "俄语"
        case .italian: return "意大利语"
        case .arabic: return "阿拉伯语"
        case .thai: return "泰语"
        case .vietnamese: return "越南语"
        case .indonesian: return "印尼语"
        case .hindi: return "印地语"
        case .turkish: return "土耳其语"
        case .dutch: return "荷兰语"
        case .polish: return "波兰语"
        case .ukrainian: return "乌克兰语"
        default:
            return Locale(identifier: "zh-Hans").localizedString(forLanguageCode: dominant.rawValue)
        }
    }
}
