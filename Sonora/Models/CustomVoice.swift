import Foundation

/// 定制音色的创建来源技术（图标与「我的定制音色」创作卡片严格一一对应）
enum CustomVoiceSourceKind: String, Codable, CaseIterable, Hashable, Identifiable {
    case designed
    case remixed
    case imported
    case replicated

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .designed: return "音色设计"
        case .remixed: return "音色混音"
        case .imported: return "导入 Voice ID"
        case .replicated: return "声音复刻"
        }
    }

    /// 统一的 SF Symbol：与创作入口卡片和音色卡片右下角角标保持 100% 一致
    var symbolName: String {
        switch self {
        case .designed: return "wand.and.stars"
        case .remixed: return "tuningfork"
        case .imported: return "square.and.arrow.down"
        case .replicated: return "mic.badge.plus"
        }
    }

    var accessibilityDescription: String {
        switch self {
        case .designed: return "来自音色设计"
        case .remixed: return "来自音色混音"
        case .imported: return "来自导入 Voice ID"
        case .replicated: return "来自声音复刻"
        }
    }
}

/// 音色性别提示（对应 Voices API voice.gender 字段）
enum CustomVoiceGenderHint: String, Codable, CaseIterable, Identifiable, Hashable {
    case unspecified = ""
    case female = "female"
    case male = "male"
    case neutral = "neutral"

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .unspecified: return "自动"
        case .female: return "女声"
        case .male: return "男声"
        case .neutral: return "中性"
        }
    }

    var apiValue: String? {
        rawValue.isEmpty ? nil : rawValue
    }
}

/// 用户创建或导入的自定义音色（对应 Gemini Voices API 的 `voice_...` 持久化资源）
struct CustomVoice: Identifiable, Codable, Hashable {
    let id: UUID
    /// Google Voices API 返回的持久化音色 ID（如 `voice_abc123...`）
    let remoteVoiceID: String
    /// 用户可编辑的展示名称
    var displayName: String
    /// 创建来源（设计 / 混音 / 导入 / 复刻）
    let sourceKind: CustomVoiceSourceKind
    /// 自然语言音色描述或混音指令
    let prompt: String?
    /// 混音基底音色的名称或 ID（如 `"Kore"` 或另一个 `voice_...`）
    let baseVoiceID: String?
    /// 混音基底音色的人类可读名称（如 `"Kore"` 或定制音色名）
    let baseVoiceDisplayName: String?
    /// 可选性别提示（female / male / neutral）
    let genderHint: String?
    /// 可选 BCP-47 语言代码（如 `zh-CN`、`en-GB`）
    let languageCode: String?
    /// 创建时使用的模型 ID（默认 `gemini-3.8-flash-tts`）
    let modelID: String
    /// 本地缓存的试听样例 WAV 文件名（位于 CustomVoices/samples/）
    var sampleAudioFileName: String?
    /// 试听样例对应的台词文本
    var sampleScript: String?
    /// 创建该音色时使用的 API Key ID（合成时优先路由至此 Key 对应的项目）
    let boundKeyID: UUID?
    /// 创建该音色时使用的 API Key 备注名
    let boundKeyLabel: String?
    let createdAt: Date
    var lastUsedAt: Date?
    /// 服务端返回的过期时间（每次用于合成或混音会自动续期 1 年）
    let expireTime: Date?

    var shortRemoteID: String {
        let trimmed = remoteVoiceID.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count > 18 else { return trimmed }
        return "\(trimmed.prefix(12))…\(trimmed.suffix(4))"
    }

    /// 供音色卡片与工作台展示的精简描述行
    var summaryLine: String {
        if let prompt = prompt?.trimmingCharacters(in: .whitespacesAndNewlines), !prompt.isEmpty {
            return prompt
        }
        if let base = baseVoiceDisplayName?.trimmingCharacters(in: .whitespacesAndNewlines), !base.isEmpty {
            return "基于 \(base) 微调"
        }
        if let base = baseVoiceID?.trimmingCharacters(in: .whitespacesAndNewlines), !base.isEmpty {
            return "基于 \(base) 微调"
        }
        return shortRemoteID
    }

    var genderDisplayName: String? {
        guard let genderHint else { return nil }
        switch genderHint.lowercased() {
        case "female": return "女声"
        case "male": return "男声"
        case "neutral": return "中性"
        default: return nil
        }
    }

    /// 工作台卡片副标题
    var workspaceSubtitle: String {
        if let base = baseVoiceDisplayName, !base.isEmpty {
            return "基于 \(base) · \(summaryLine)"
        }
        if let gender = genderDisplayName {
            return "\(gender) · \(summaryLine)"
        }
        return summaryLine
    }
}

/// 统一的音色选择模型：无缝兼容官方 30 种预构建音色与用户定制音色
enum VoiceSelection: Identifiable, Hashable {
    case prebuilt(TTSVoice)
    case custom(CustomVoice)

    static let customStoragePrefix = "custom:"

    var id: String {
        switch self {
        case .prebuilt(let voice):
            return "prebuilt:\(voice.name)"
        case .custom(let voice):
            return "custom:\(voice.id.uuidString)"
        }
    }

    /// 持久化到 UserDefaults 的标识：预构建音色保留原名（向后兼容），定制音色存 `custom:<UUID>`
    var storageToken: String {
        switch self {
        case .prebuilt(let voice):
            return voice.name
        case .custom(let voice):
            return "\(Self.customStoragePrefix)\(voice.id.uuidString)"
        }
    }

    /// 传给 Gemini Interactions / GenerateContent API 的 `voice` 字段值
    var apiVoiceIdentifier: String {
        switch self {
        case .prebuilt(let voice):
            return voice.name
        case .custom(let voice):
            return voice.remoteVoiceID
        }
    }

    var displayName: String {
        switch self {
        case .prebuilt(let voice):
            return voice.name
        case .custom(let voice):
            return voice.displayName
        }
    }

    var subtitle: String {
        switch self {
        case .prebuilt(let voice):
            return "\(voice.styleCN) · \(voice.gender.rawValue)"
        case .custom(let voice):
            return voice.workspaceSubtitle
        }
    }

    var shortMetaLine: String {
        switch self {
        case .prebuilt(let voice):
            return "\(voice.gender.rawValue) · \(voice.styleCN)"
        case .custom(let voice):
            return voice.summaryLine
        }
    }

    var isCustom: Bool {
        if case .custom = self { return true }
        return false
    }

    /// 定制音色（Voice Design / Remixing / Replication）仅支持 Gemini 3.8 系列模型
    var requiresGemini38: Bool {
        isCustom
    }

    var preferredKeyID: UUID? {
        switch self {
        case .prebuilt:
            return nil
        case .custom(let voice):
            return voice.boundKeyID
        }
    }

    var sourceKind: CustomVoiceSourceKind? {
        switch self {
        case .prebuilt:
            return nil
        case .custom(let voice):
            return voice.sourceKind
        }
    }

    var prebuiltVoice: TTSVoice? {
        if case .prebuilt(let voice) = self { return voice }
        return nil
    }

    var customVoice: CustomVoice? {
        if case .custom(let voice) = self { return voice }
        return nil
    }

    var samplePlaybackKey: String {
        switch self {
        case .prebuilt(let voice):
            return voice.name
        case .custom(let voice):
            return "custom:\(voice.id.uuidString)"
        }
    }
}

/// 音色设计与音色混音的快捷属性词条
struct VoicePromptChip: Identifiable, Hashable {
    let id: String
    let label: String
    let fragment: String

    static let designChips: [VoicePromptChip] = [
        VoicePromptChip(id: "d_male_mid", label: "低沉男声", fragment: "沉稳低沉的中年男声"),
        VoicePromptChip(id: "d_female_warm", label: "温柔女声", fragment: "温暖柔和的青年女声"),
        VoicePromptChip(id: "d_radio", label: "电台磁性", fragment: "带轻微沙哑与磁性共鸣的深夜电台质感"),
        VoicePromptChip(id: "d_clear", label: "清亮清晰", fragment: "咬字清晰、通透明亮的播音腔"),
        VoicePromptChip(id: "d_breathy", label: "贴耳气息感", fragment: "语速从容、带细腻气声的贴耳陪伴感"),
        VoicePromptChip(id: "d_story", label: "叙事沉静", fragment: "节奏平稳、适合长篇有声书和纪录片旁白"),
        VoicePromptChip(id: "d_uk", label: "英式优雅", fragment: "带柔和英式口音的学者气质"),
        VoicePromptChip(id: "d_youth", label: "元气轻快", fragment: "充满活力、语调自然上扬的年轻声线"),
    ]

    static let remixChips: [VoicePromptChip] = [
        VoicePromptChip(id: "r_lower", label: "音调更低", fragment: "音调更低沉浑厚"),
        VoicePromptChip(id: "r_higher", label: "声线更清亮", fragment: "音调略微提高、听感更清亮通透"),
        VoicePromptChip(id: "r_older", label: "更成熟稳重", fragment: "听起来更年长成熟、稳重克制"),
        VoicePromptChip(id: "r_younger", label: "更年轻轻盈", fragment: "声线更年轻轻盈、更有活力"),
        VoicePromptChip(id: "r_slower", label: "语速放慢", fragment: "放慢基础语速、停顿更从容"),
        VoicePromptChip(id: "r_warmer", label: "更温暖亲和", fragment: "音色更柔和温暖、富有亲和力"),
        VoicePromptChip(id: "r_husky", label: "轻微沙哑感", fragment: "加入轻微沙哑与气息质感"),
        VoicePromptChip(id: "r_narrator", label: "有声书旁白感", fragment: "调整为克制平稳的有声书叙事节奏"),
    ]
}
