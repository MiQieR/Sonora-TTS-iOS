import Foundation

/// Sonora 统一的 UserDefaults 键名
enum SonoraDefaultsKey {
    static let appearanceMode = "sonora_appearance_mode"
    static let appTheme = "sonora_app_theme"
    static let customBaseURL = "sonora_custom_base_url"
    static let exportFormat = "sonora_export_format"
    static let autoSaveToLibrary = "sonora_auto_save_library"
    static let playbackRate = "sonora_playback_rate"
    static let readerFontSize = "sonora_reader_font_size"
    static let selectedModel = "sonora_selected_model"
    static let selectedVoice = "sonora_selected_voice"
    static let recentVoices = "sonora_recent_voices"
    static let selectedLanguage = "sonora_selected_language"
    static let stylePresets = "sonora_style_presets_v1"
    static let apiKeyMetadata = "sonora_api_key_metadata_v1"
}

/// 将早期版本的旧存储键无损迁移到 Sonora 键名，保证存量用户升级后设置、样板和密钥列表不丢失
enum SonoraDefaultsMigration {
    static let legacyKeyMap: [(legacy: String, current: String)] = [
        ("gemini_tts_appearance_mode", SonoraDefaultsKey.appearanceMode),
        ("gemini_tts_custom_base_url", SonoraDefaultsKey.customBaseURL),
        ("gemini_tts_export_format", SonoraDefaultsKey.exportFormat),
        ("gemini_tts_auto_save_library", SonoraDefaultsKey.autoSaveToLibrary),
        ("gemini_tts_playback_rate", SonoraDefaultsKey.playbackRate),
        ("gemini_tts_reader_font_size", SonoraDefaultsKey.readerFontSize),
        ("gemini_tts_selected_model", SonoraDefaultsKey.selectedModel),
        ("gemini_tts_selected_voice", SonoraDefaultsKey.selectedVoice),
        ("gemini_tts_recent_voices", SonoraDefaultsKey.recentVoices),
        ("gemini_tts_selected_language", SonoraDefaultsKey.selectedLanguage),
        ("gemini_tts_style_presets_v1", SonoraDefaultsKey.stylePresets),
        ("gemini_tts_api_key_metadata_v1", SonoraDefaultsKey.apiKeyMetadata),
    ]

    static func migrateIfNeeded(defaults: UserDefaults = .standard) {
        for mapping in legacyKeyMap {
            if defaults.object(forKey: mapping.current) == nil,
               let legacyValue = defaults.object(forKey: mapping.legacy) {
                defaults.set(legacyValue, forKey: mapping.current)
            }
        }
    }
}
