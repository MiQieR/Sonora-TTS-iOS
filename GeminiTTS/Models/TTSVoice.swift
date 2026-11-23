import Foundation

enum VoiceGender: String, CaseIterable, Identifiable, Codable {
    case all = "全部"
    case female = "女声"
    case male = "男声"

    var id: String { rawValue }
}

struct TTSVoice: Identifiable, Hashable, Codable {
    let name: String
    let gender: VoiceGender
    let styleCN: String
    let styleEN: String
    let pitchCN: String
    let descriptionCN: String
    /// Google Cloud 官方试听文件名标识（注意 Aoede 在官方文档中为 aoeda）
    let officialAudioSlug: String

    var id: String { name }

    /// 主试听地址：Google Cloud 官方预构建音色示例（不消耗任何 API 额度）
    var officialSampleURL: URL {
        URL(string: "https://docs.cloud.google.com/static/text-to-speech/docs/audio/chirp3-hd-\(officialAudioSlug).wav")!
    }

    /// 备用试听地址：gemini-tts.com 官方音色镜像示例
    var fallbackSampleURL: URL {
        URL(string: "https://gemini-tts.com/voice-samples/\(name).wav")!
    }

    var sampleURLs: [URL] {
        [officialSampleURL, fallbackSampleURL]
    }

    static let defaultVoice = allVoices.first(where: { $0.name == "Kore" })!

    static func voice(named name: String) -> TTSVoice {
        allVoices.first(where: { $0.name.caseInsensitiveCompare(name) == .orderedSame }) ?? defaultVoice
    }

    /// Gemini 官方 30 种预构建音色
    static let allVoices: [TTSVoice] = [
        TTSVoice(name: "Kore", gender: .female, styleCN: "坚定", styleEN: "Firm", pitchCN: "中等", descriptionCN: "坚定有力的女声", officialAudioSlug: "kore"),
        TTSVoice(name: "Zephyr", gender: .female, styleCN: "明亮", styleEN: "Bright", pitchCN: "较高", descriptionCN: "明亮清晰的女声", officialAudioSlug: "zephyr"),
        TTSVoice(name: "Puck", gender: .male, styleCN: "欢快", styleEN: "Upbeat", pitchCN: "中等", descriptionCN: "欢快活泼的男声", officialAudioSlug: "puck"),
        TTSVoice(name: "Charon", gender: .male, styleCN: "知性", styleEN: "Informative", pitchCN: "较低", descriptionCN: "沉稳专业的男声", officialAudioSlug: "charon"),
        TTSVoice(name: "Aoede", gender: .female, styleCN: "轻松", styleEN: "Breezy", pitchCN: "中等", descriptionCN: "轻松自然的女声", officialAudioSlug: "aoeda"),
        TTSVoice(name: "Fenrir", gender: .male, styleCN: "热情", styleEN: "Excitable", pitchCN: "中低", descriptionCN: "热情充沛的男声", officialAudioSlug: "fenrir"),
        TTSVoice(name: "Leda", gender: .female, styleCN: "年轻", styleEN: "Youthful", pitchCN: "较高", descriptionCN: "年轻活力的女声", officialAudioSlug: "leda"),
        TTSVoice(name: "Orus", gender: .male, styleCN: "坚定", styleEN: "Firm", pitchCN: "中低", descriptionCN: "沉稳坚定的男声", officialAudioSlug: "orus"),
        TTSVoice(name: "Sulafat", gender: .female, styleCN: "温暖", styleEN: "Warm", pitchCN: "中等", descriptionCN: "温暖亲切的女声", officialAudioSlug: "sulafat"),
        TTSVoice(name: "Callirrhoe", gender: .female, styleCN: "随和", styleEN: "Easy-going", pitchCN: "中等", descriptionCN: "友好随和的女声", officialAudioSlug: "callirrhoe"),
        TTSVoice(name: "Autonoe", gender: .female, styleCN: "明亮", styleEN: "Bright", pitchCN: "中等", descriptionCN: "明亮开朗的女声", officialAudioSlug: "autonoe"),
        TTSVoice(name: "Enceladus", gender: .male, styleCN: "气息感", styleEN: "Breathy", pitchCN: "较低", descriptionCN: "柔和气息感的男声", officialAudioSlug: "enceladus"),
        TTSVoice(name: "Iapetus", gender: .male, styleCN: "清晰", styleEN: "Clear", pitchCN: "中低", descriptionCN: "清晰干净的男声", officialAudioSlug: "iapetus"),
        TTSVoice(name: "Umbriel", gender: .male, styleCN: "随和", styleEN: "Easy-going", pitchCN: "中低", descriptionCN: "轻松随和的男声", officialAudioSlug: "umbriel"),
        TTSVoice(name: "Algieba", gender: .male, styleCN: "流畅", styleEN: "Smooth", pitchCN: "较低", descriptionCN: "流畅圆润的男声", officialAudioSlug: "algieba"),
        TTSVoice(name: "Despina", gender: .female, styleCN: "流畅", styleEN: "Smooth", pitchCN: "中等", descriptionCN: "流畅温柔的女声", officialAudioSlug: "despina"),
        TTSVoice(name: "Erinome", gender: .female, styleCN: "清晰", styleEN: "Clear", pitchCN: "中等", descriptionCN: "清晰动听的女声", officialAudioSlug: "erinome"),
        TTSVoice(name: "Algenib", gender: .male, styleCN: "沙哑", styleEN: "Gravelly", pitchCN: "较低", descriptionCN: "沙哑有质感的男声", officialAudioSlug: "algenib"),
        TTSVoice(name: "Rasalgethi", gender: .male, styleCN: "知性", styleEN: "Informative", pitchCN: "中等", descriptionCN: "专业播音的男声", officialAudioSlug: "rasalgethi"),
        TTSVoice(name: "Laomedeia", gender: .female, styleCN: "欢快", styleEN: "Upbeat", pitchCN: "较高", descriptionCN: "积极欢快的女声", officialAudioSlug: "laomedeia"),
        TTSVoice(name: "Achernar", gender: .female, styleCN: "柔和", styleEN: "Soft", pitchCN: "较高", descriptionCN: "柔和温暖的女声", officialAudioSlug: "achernar"),
        TTSVoice(name: "Alnilam", gender: .male, styleCN: "坚定", styleEN: "Firm", pitchCN: "中低", descriptionCN: "自信坚定的男声", officialAudioSlug: "alnilam"),
        TTSVoice(name: "Schedar", gender: .male, styleCN: "平稳", styleEN: "Even", pitchCN: "中低", descriptionCN: "平稳沉着的男声", officialAudioSlug: "schedar"),
        TTSVoice(name: "Gacrux", gender: .female, styleCN: "成熟", styleEN: "Mature", pitchCN: "中等", descriptionCN: "成熟稳重的女声", officialAudioSlug: "gacrux"),
        TTSVoice(name: "Pulcherrima", gender: .male, styleCN: "进取", styleEN: "Forward", pitchCN: "中等", descriptionCN: "进取开拓的男声", officialAudioSlug: "pulcherrima"),
        TTSVoice(name: "Achird", gender: .male, styleCN: "友好", styleEN: "Friendly", pitchCN: "中低", descriptionCN: "友好亲切的男声", officialAudioSlug: "achird"),
        TTSVoice(name: "Zubenelgenubi", gender: .male, styleCN: "休闲", styleEN: "Casual", pitchCN: "中低", descriptionCN: "休闲放松的男声", officialAudioSlug: "zubenelgenubi"),
        TTSVoice(name: "Vindemiatrix", gender: .female, styleCN: "温柔", styleEN: "Gentle", pitchCN: "中等", descriptionCN: "温柔细腻的女声", officialAudioSlug: "vindemiatrix"),
        TTSVoice(name: "Sadachbia", gender: .male, styleCN: "活泼", styleEN: "Lively", pitchCN: "较低", descriptionCN: "活泼生动的男声", officialAudioSlug: "sadachbia"),
        TTSVoice(name: "Sadaltager", gender: .male, styleCN: "博学", styleEN: "Knowledgeable", pitchCN: "中等", descriptionCN: "博学睿智的男声", officialAudioSlug: "sadaltager"),
    ]
}
