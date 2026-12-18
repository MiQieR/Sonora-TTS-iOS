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

/// 定制音色可选自定义图标与配色预设
struct CustomVoiceIconOption: Identifiable, Hashable {
    let id: String
    let symbolName: String?
    let label: String

    static let presets: [CustomVoiceIconOption] = [
        CustomVoiceIconOption(id: "default", symbolName: nil, label: "默认"),
        CustomVoiceIconOption(id: "mic", symbolName: "mic.fill", label: "麦克风"),
        CustomVoiceIconOption(id: "waveform", symbolName: "waveform", label: "声波"),
        CustomVoiceIconOption(id: "voice", symbolName: "person.wave.2.fill", label: "人声"),
        CustomVoiceIconOption(id: "headphones", symbolName: "headphones", label: "监听"),
        CustomVoiceIconOption(id: "music_mic", symbolName: "music.mic", label: "演唱"),
        CustomVoiceIconOption(id: "radio", symbolName: "radio.fill", label: "电台"),
        CustomVoiceIconOption(id: "book", symbolName: "book.closed.fill", label: "有声书"),
        CustomVoiceIconOption(id: "masks", symbolName: "theatermasks.fill", label: "配音"),
        CustomVoiceIconOption(id: "sparkles", symbolName: "sparkles", label: "灵感"),
        CustomVoiceIconOption(id: "moon", symbolName: "moon.stars.fill", label: "深夜"),
        CustomVoiceIconOption(id: "sun", symbolName: "sun.max.fill", label: "明亮"),
        CustomVoiceIconOption(id: "leaf", symbolName: "leaf.fill", label: "自然"),
        CustomVoiceIconOption(id: "flame", symbolName: "flame.fill", label: "活力"),
        CustomVoiceIconOption(id: "heart", symbolName: "heart.fill", label: "温柔"),
        CustomVoiceIconOption(id: "star", symbolName: "star.fill", label: "精选"),
        CustomVoiceIconOption(id: "bolt", symbolName: "bolt.fill", label: "干练"),
        CustomVoiceIconOption(id: "globe", symbolName: "globe", label: "多语"),
    ]

    static let paletteLabels: [String] = [
        "紫罗兰",
        "森林绿",
        "暖陶橙",
        "湖海蓝",
        "玫瑰粉",
        "墨玉青",
    ]
}

/// 音色标签常用预设（用于声音复刻及定制音色归类检索）
enum CustomVoiceTagPreset {
    static let maxTagCount = 6

    static let defaults: [String] = [
        "本人声线",
        "旁白",
        "播客",
        "有声书",
        "温暖",
        "低沉",
        "清亮",
        "温柔",
        "沉稳",
        "中文",
        "英文",
        "纪录片",
    ]

    static func sanitize(_ rawTags: [String]) -> [String] {
        var seen = Set<String>()
        var result: [String] = []
        for raw in rawTags {
            let trimmed = raw
                .trimmingCharacters(in: .whitespacesAndNewlines)
                .replacingOccurrences(of: "#", with: "")
            guard !trimmed.isEmpty else { continue }
            let clipped = String(trimmed.prefix(12))
            if seen.insert(clipped.lowercased()).inserted {
                result.append(clipped)
                if result.count >= maxTagCount { break }
            }
        }
        return result
    }
}

/// 用户创建或导入的自定义音色（对应 Gemini Voices API 的 `voice_...` 持久化资源或 `voicekey_...` 无状态密钥）
struct CustomVoice: Identifiable, Codable, Hashable {
    let id: UUID
    /// Google Voices API 返回的音色标识（有状态 `voice_...` 或无状态 `voicekey_...`）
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
    /// 服务端返回的过期时间（有状态 1 年活跃续期，无状态固定 7 天）
    let expireTime: Date?
    /// 用户自定义的音色标签（如「本人声线」「旁白」「温暖」）
    var tags: [String]
    /// 用户可选的自定义 SF Symbol 图标（nil 时使用默认声波轮廓/首字印章）
    var customIconSymbol: String?
    /// 用户可选的图标配色序号（0...5）
    var customIconPaletteIndex: Int?

    init(
        id: UUID,
        remoteVoiceID: String,
        displayName: String,
        sourceKind: CustomVoiceSourceKind,
        prompt: String? = nil,
        baseVoiceID: String? = nil,
        baseVoiceDisplayName: String? = nil,
        genderHint: String? = nil,
        languageCode: String? = nil,
        modelID: String = GeminiTTSModel.flash38.rawValue,
        sampleAudioFileName: String? = nil,
        sampleScript: String? = nil,
        boundKeyID: UUID? = nil,
        boundKeyLabel: String? = nil,
        createdAt: Date = Date(),
        lastUsedAt: Date? = nil,
        expireTime: Date? = nil,
        tags: [String] = [],
        customIconSymbol: String? = nil,
        customIconPaletteIndex: Int? = nil
    ) {
        self.id = id
        self.remoteVoiceID = remoteVoiceID
        self.displayName = displayName
        self.sourceKind = sourceKind
        self.prompt = prompt
        self.baseVoiceID = baseVoiceID
        self.baseVoiceDisplayName = baseVoiceDisplayName
        self.genderHint = genderHint
        self.languageCode = languageCode
        self.modelID = modelID
        self.sampleAudioFileName = sampleAudioFileName
        self.sampleScript = sampleScript
        self.boundKeyID = boundKeyID
        self.boundKeyLabel = boundKeyLabel
        self.createdAt = createdAt
        self.lastUsedAt = lastUsedAt
        self.expireTime = expireTime
        self.tags = CustomVoiceTagPreset.sanitize(tags)
        self.customIconSymbol = customIconSymbol
        self.customIconPaletteIndex = customIconPaletteIndex
    }

    enum CodingKeys: String, CodingKey {
        case id, remoteVoiceID, displayName, sourceKind, prompt
        case baseVoiceID, baseVoiceDisplayName, genderHint, languageCode, modelID
        case sampleAudioFileName, sampleScript, boundKeyID, boundKeyLabel
        case createdAt, lastUsedAt, expireTime
        case tags, customIconSymbol, customIconPaletteIndex
    }

    /// 兼容旧版 metadata.json 与备份包（缺失 tags / customIconSymbol 字段时安全默认）
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        remoteVoiceID = try c.decode(String.self, forKey: .remoteVoiceID)
        displayName = try c.decode(String.self, forKey: .displayName)
        sourceKind = try c.decode(CustomVoiceSourceKind.self, forKey: .sourceKind)
        prompt = try c.decodeIfPresent(String.self, forKey: .prompt)
        baseVoiceID = try c.decodeIfPresent(String.self, forKey: .baseVoiceID)
        baseVoiceDisplayName = try c.decodeIfPresent(String.self, forKey: .baseVoiceDisplayName)
        genderHint = try c.decodeIfPresent(String.self, forKey: .genderHint)
        languageCode = try c.decodeIfPresent(String.self, forKey: .languageCode)
        modelID = try c.decodeIfPresent(String.self, forKey: .modelID) ?? GeminiTTSModel.flash38.rawValue
        sampleAudioFileName = try c.decodeIfPresent(String.self, forKey: .sampleAudioFileName)
        sampleScript = try c.decodeIfPresent(String.self, forKey: .sampleScript)
        boundKeyID = try c.decodeIfPresent(UUID.self, forKey: .boundKeyID)
        boundKeyLabel = try c.decodeIfPresent(String.self, forKey: .boundKeyLabel)
        createdAt = try c.decode(Date.self, forKey: .createdAt)
        lastUsedAt = try c.decodeIfPresent(Date.self, forKey: .lastUsedAt)
        expireTime = try c.decodeIfPresent(Date.self, forKey: .expireTime)
        tags = CustomVoiceTagPreset.sanitize(try c.decodeIfPresent([String].self, forKey: .tags) ?? [])
        customIconSymbol = try c.decodeIfPresent(String.self, forKey: .customIconSymbol)
        customIconPaletteIndex = try c.decodeIfPresent(Int.self, forKey: .customIconPaletteIndex)
    }

    /// 是否为 `store=false` 返回的无状态 7 天临时密钥（`voicekey_...`）
    var isStatelessKey: Bool {
        remoteVoiceID.trimmingCharacters(in: .whitespacesAndNewlines).lowercased().hasPrefix("voicekey_")
    }

    var isExpired: Bool {
        guard let expireTime else { return false }
        return expireTime <= Date()
    }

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
        if !tags.isEmpty {
            return tags.joined(separator: " · ")
        }
        if let base = baseVoiceDisplayName?.trimmingCharacters(in: .whitespacesAndNewlines), !base.isEmpty {
            return "基于 \(base) 微调"
        }
        if let base = baseVoiceID?.trimmingCharacters(in: .whitespacesAndNewlines), !base.isEmpty {
            return "基于 \(base) 微调"
        }
        if sourceKind == .replicated {
            return isStatelessKey ? "零云端留存 · 7 天临时密钥" : "高保真声音复刻"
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

    var customIconSymbol: String? {
        switch self {
        case .prebuilt:
            return nil
        case .custom(let voice):
            return voice.customIconSymbol
        }
    }

    var customIconPaletteIndex: Int? {
        switch self {
        case .prebuilt:
            return nil
        case .custom(let voice):
            return voice.customIconPaletteIndex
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
