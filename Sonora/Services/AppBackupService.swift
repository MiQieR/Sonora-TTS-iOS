import Foundation

// MARK: - Extensible JSON Value

/// 通用的可扩展 JSON 值，用于备份 manifest 扩展字段与未来新增偏好设置
enum BackupJSONValue: Codable, Equatable, Hashable {
    case string(String)
    case int(Int)
    case double(Double)
    case bool(Bool)
    case array([BackupJSONValue])
    case object([String: BackupJSONValue])
    case null

    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if container.decodeNil() {
            self = .null
        } else if let value = try? container.decode(Bool.self) {
            self = .bool(value)
        } else if let value = try? container.decode(Int.self) {
            self = .int(value)
        } else if let value = try? container.decode(Double.self) {
            self = .double(value)
        } else if let value = try? container.decode(String.self) {
            self = .string(value)
        } else if let value = try? container.decode([BackupJSONValue].self) {
            self = .array(value)
        } else if let value = try? container.decode([String: BackupJSONValue].self) {
            self = .object(value)
        } else {
            throw DecodingError.dataCorruptedError(in: container, debugDescription: "Unsupported JSON value")
        }
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        switch self {
        case .string(let v): try container.encode(v)
        case .int(let v): try container.encode(v)
        case .double(let v): try container.encode(v)
        case .bool(let v): try container.encode(v)
        case .array(let v): try container.encode(v)
        case .object(let v): try container.encode(v)
        case .null: try container.encodeNil()
        }
    }
}

// MARK: - Manifest & Core Backup Contracts

struct BackupManifest: Codable, Equatable {
    static let currentSchemaVersion = 1

    struct ModuleEntry: Codable, Equatable, Identifiable {
        let id: String
        let schemaVersion: Int
        let displayName: String
        let relativePath: String
        let itemCount: Int
        let byteCount: Int64
        let isSensitive: Bool
        let metadata: [String: BackupJSONValue]?
    }

    let schemaVersion: Int
    let appName: String
    let bundleIdentifier: String
    let appVersion: String
    let appBuild: String
    let exportedAt: Date
    let modules: [ModuleEntry]
    let extensions: [String: BackupJSONValue]?
}

enum BackupImportStrategy: String, CaseIterable, Identifiable {
    case merge
    case replace

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .merge: return "合并"
        case .replace: return "覆盖"
        }
    }
}

struct BackupModuleExportResult: Equatable {
    let itemCount: Int
    let byteCount: Int64
    let metadata: [String: BackupJSONValue]?

    init(itemCount: Int, byteCount: Int64, metadata: [String: BackupJSONValue]? = nil) {
        self.itemCount = itemCount
        self.byteCount = byteCount
        self.metadata = metadata
    }
}

struct BackupModuleInspection: Identifiable, Equatable {
    let id: String
    let displayName: String
    let symbolName: String
    let summary: String
    let itemCount: Int
    let byteCount: Int64
    let isSensitive: Bool
}

struct BackupModuleImportResult: Equatable {
    let moduleID: String
    let displayName: String
    let summary: String
}

enum AppBackupError: LocalizedError, Equatable {
    case noModulesSelected
    case manifestNotFound
    case unsupportedManifestVersion(Int)
    case invalidModulePath(String)
    case missingModulePayload(String)
    case corruptedModulePayload(String)

    var errorDescription: String? {
        switch self {
        case .noModulesSelected:
            return "请至少选择一项要处理的数据。"
        case .manifestNotFound:
            return "未在备份包中找到清单文件，请确认选择的是 Sonora 备份文件。"
        case .unsupportedManifestVersion(let version):
            return "该备份格式版本（v\(version)）高于当前应用支持范围，请更新 Sonora 后重试。"
        case .invalidModulePath(let path):
            return "备份清单包含无效模块路径：\(path)"
        case .missingModulePayload(let name):
            return "备份包缺少「\(name)」的数据文件。"
        case .corruptedModulePayload(let name):
            return "「\(name)」的备份数据已损坏或格式不兼容。"
        }
    }
}

/// 可扩展备份模块协议：未来新增任何功能只需实现此协议并注册到 AppBackupService，即可自动接入导出与恢复流程
@MainActor
protocol BackupModule {
    var id: String { get }
    var displayName: String { get }
    var symbolName: String { get }
    var schemaVersion: Int { get }
    var defaultExportSelected: Bool { get }
    var isSensitive: Bool { get }
    var hasExportableData: Bool { get }

    func currentSummary() -> String
    func exportData(to moduleDirectory: URL) throws -> BackupModuleExportResult
    func inspectBackup(entry: BackupManifest.ModuleEntry, moduleDirectory: URL) throws -> BackupModuleInspection
    func importData(entry: BackupManifest.ModuleEntry, moduleDirectory: URL, strategy: BackupImportStrategy) throws -> BackupModuleImportResult
}

struct BackupInspectionReport: Identifiable {
    let id = UUID()
    let manifest: BackupManifest
    let extractedRootURL: URL
    let stagingParentURL: URL
    let supportedModules: [BackupModuleInspection]
    let unsupportedModules: [BackupManifest.ModuleEntry]

    func cleanup() {
        try? FileManager.default.removeItem(at: stagingParentURL)
    }
}

struct BackupRestoreReport: Equatable {
    let results: [BackupModuleImportResult]
    let skippedUnsupportedModules: [BackupManifest.ModuleEntry]

    var summaryText: String {
        guard !results.isEmpty else { return "未恢复任何数据" }
        return "已恢复" + results.map(\.summary).joined(separator: "、")
    }
}

// MARK: - Built-in Module: Settings & Preferences

@MainActor
final class SettingsBackupModule: BackupModule {
    static let moduleID = "settings"

    let id = SettingsBackupModule.moduleID
    let displayName = "设置与偏好"
    let symbolName = "slider.horizontal.3"
    let schemaVersion = 1
    let defaultExportSelected = true
    let isSensitive = false
    var hasExportableData: Bool { true }

    private let appState: AppState
    private static let fileName = "settings.json"

    private enum PrefKeys {
        static let readerFontSize = SonoraDefaultsKey.readerFontSize
        static let selectedModel = SonoraDefaultsKey.selectedModel
        static let selectedVoice = SonoraDefaultsKey.selectedVoice
        static let recentVoices = SonoraDefaultsKey.recentVoices
        static let selectedLanguage = SonoraDefaultsKey.selectedLanguage
    }

    struct Payload: Codable, Equatable {
        let appearanceMode: String?
        let appTheme: String?
        let customBaseURL: String?
        let exportFormat: String?
        let autoSaveToLibrary: Bool?
        let playbackRate: Float?
        let readerFontSize: Double?
        let selectedModel: String?
        let selectedVoice: String?
        let recentVoices: [String]?
        let selectedLanguage: String?
        let stylePresets: [StylePreset]?
        /// 供未来版本扩展额外标量偏好而不破坏旧版解码
        let extraPreferences: [String: BackupJSONValue]?
    }

    init(appState: AppState) {
        self.appState = appState
    }

    func currentSummary() -> String {
        "偏好设置 · \(appState.stylePresetStore.presets.count) 个语气样板"
    }

    func exportData(to moduleDirectory: URL) throws -> BackupModuleExportResult {
        try FileManager.default.createDirectory(at: moduleDirectory, withIntermediateDirectories: true)
        let defaults = appState.userDefaults

        let readerFontSize = defaults.object(forKey: PrefKeys.readerFontSize) != nil
            ? defaults.double(forKey: PrefKeys.readerFontSize)
            : 16.0

        let selectedModel = defaults.string(forKey: PrefKeys.selectedModel) ?? GeminiTTSModel.flash38.rawValue
        let selectedVoice = defaults.string(forKey: PrefKeys.selectedVoice) ?? TTSVoice.defaultVoice.name
        let recentVoices = defaults.stringArray(forKey: PrefKeys.recentVoices) ?? [selectedVoice]
        let selectedLanguage = defaults.string(forKey: PrefKeys.selectedLanguage) ?? TTSLanguage.auto.code

        let payload = Payload(
            appearanceMode: appState.appearanceMode.rawValue,
            appTheme: appState.appTheme.rawValue,
            customBaseURL: appState.customBaseURL,
            exportFormat: appState.exportFormat.rawValue,
            autoSaveToLibrary: appState.autoSaveToLibrary,
            playbackRate: appState.audioPlayer.playbackRate,
            readerFontSize: readerFontSize,
            selectedModel: selectedModel,
            selectedVoice: selectedVoice,
            recentVoices: recentVoices,
            selectedLanguage: selectedLanguage,
            stylePresets: appState.stylePresetStore.presets,
            extraPreferences: nil
        )

        let data = try BackupCoding.encoder.encode(payload)
        let targetURL = moduleDirectory.appendingPathComponent(Self.fileName)
        try data.write(to: targetURL, options: .atomic)

        return BackupModuleExportResult(
            itemCount: appState.stylePresetStore.presets.count,
            byteCount: Int64(data.count),
            metadata: [
                "stylePresetCount": .int(appState.stylePresetStore.presets.count),
            ]
        )
    }

    func inspectBackup(entry: BackupManifest.ModuleEntry, moduleDirectory: URL) throws -> BackupModuleInspection {
        let payload = try readPayload(in: moduleDirectory)
        let presetCount = payload.stylePresets?.count ?? 0
        let summary = presetCount > 0 ? "偏好设置 · \(presetCount) 个语气样板" : "应用与播放偏好设置"
        return BackupModuleInspection(
            id: id,
            displayName: displayName,
            symbolName: symbolName,
            summary: summary,
            itemCount: presetCount,
            byteCount: entry.byteCount,
            isSensitive: isSensitive
        )
    }

    func importData(entry: BackupManifest.ModuleEntry, moduleDirectory: URL, strategy: BackupImportStrategy) throws -> BackupModuleImportResult {
        let payload = try readPayload(in: moduleDirectory)
        let defaults = appState.userDefaults

        if let rawAppearance = payload.appearanceMode, let mode = AppAppearanceMode(rawValue: rawAppearance) {
            appState.appearanceMode = mode
        }
        if let rawTheme = payload.appTheme, let theme = AppTheme(rawValue: rawTheme) {
            appState.appTheme = theme
        }
        if let rawURL = payload.customBaseURL, let validated = GeminiTTSClient.validatedBaseURL(rawURL) {
            appState.customBaseURL = validated
        }
        if let rawFormat = payload.exportFormat, let format = ExportAudioFormat(rawValue: rawFormat) {
            appState.exportFormat = format
        }
        if let autoSave = payload.autoSaveToLibrary {
            appState.autoSaveToLibrary = autoSave
        }
        if let rate = payload.playbackRate, AudioPlayerManager.playbackRates.contains(rate) {
            appState.audioPlayer.playbackRate = rate
        }
        if let fontSize = payload.readerFontSize, fontSize >= 10, fontSize <= 40 {
            defaults.set(fontSize, forKey: PrefKeys.readerFontSize)
        }
        if let modelRaw = payload.selectedModel, GeminiTTSModel(rawValue: modelRaw) != nil {
            defaults.set(modelRaw, forKey: PrefKeys.selectedModel)
        }
        if let voiceToken = payload.selectedVoice, Self.isValidVoiceToken(voiceToken) {
            defaults.set(voiceToken, forKey: PrefKeys.selectedVoice)
        }
        if let recentVoices = payload.recentVoices {
            let validVoices = recentVoices.filter(Self.isValidVoiceToken)
            if !validVoices.isEmpty {
                defaults.set(validVoices, forKey: PrefKeys.recentVoices)
            }
        }
        if let langCode = payload.selectedLanguage {
            defaults.set(TTSLanguage.language(forCode: langCode).code, forKey: PrefKeys.selectedLanguage)
        }

        if let incomingPresets = payload.stylePresets {
            switch strategy {
            case .replace:
                appState.stylePresetStore.replaceAll(incomingPresets)
            case .merge:
                var merged = appState.stylePresetStore.presets
                var existingIDs = Set(merged.map(\.id))
                var existingSignatures = Set(merged.map { "\($0.name)\u{0}\($0.instruction)" })
                for preset in incomingPresets {
                    let sig = "\(preset.name)\u{0}\(preset.instruction)"
                    if existingIDs.contains(preset.id) || existingSignatures.contains(sig) {
                        continue
                    }
                    merged.append(preset)
                    existingIDs.insert(preset.id)
                    existingSignatures.insert(sig)
                }
                appState.stylePresetStore.replaceAll(merged)
            }
        }

        return BackupModuleImportResult(moduleID: id, displayName: displayName, summary: "设置")
    }

    private static func isValidVoiceToken(_ token: String) -> Bool {
        if token.hasPrefix(VoiceSelection.customStoragePrefix) {
            let idPart = String(token.dropFirst(VoiceSelection.customStoragePrefix.count))
            return UUID(uuidString: idPart) != nil
        }
        return TTSVoice.allVoices.contains { $0.name.caseInsensitiveCompare(token) == .orderedSame }
    }

    private func readPayload(in moduleDirectory: URL) throws -> Payload {
        let fileURL = moduleDirectory.appendingPathComponent(Self.fileName)
        guard FileManager.default.fileExists(atPath: fileURL.path) else {
            throw AppBackupError.missingModulePayload(displayName)
        }
        do {
            let data = try Data(contentsOf: fileURL)
            return try BackupCoding.decoder.decode(Payload.self, from: data)
        } catch {
            throw AppBackupError.corruptedModulePayload(displayName)
        }
    }
}

// MARK: - Built-in Module: Speech Library

@MainActor
final class SpeechLibraryBackupModule: BackupModule {
    static let moduleID = "speech_library"

    let id = SpeechLibraryBackupModule.moduleID
    let displayName = "语音库"
    let symbolName = "music.note.list"
    let schemaVersion = 1
    let defaultExportSelected = true
    let isSensitive = false

    private let libraryStore: SpeechLibraryStore
    private let audioPlayer: AudioPlayerManager
    private static let metadataFileName = "metadata.json"
    private static let audioFolderName = "audio"

    init(libraryStore: SpeechLibraryStore, audioPlayer: AudioPlayerManager) {
        self.libraryStore = libraryStore
        self.audioPlayer = audioPlayer
    }

    var hasExportableData: Bool {
        !libraryStore.items.isEmpty
    }

    func currentSummary() -> String {
        guard !libraryStore.items.isEmpty else { return "暂无语音记录" }
        let sizeText = ByteCountFormatter.string(fromByteCount: libraryStore.totalStorageBytes, countStyle: .file)
        return "\(libraryStore.items.count) 条 · \(sizeText)"
    }

    func exportData(to moduleDirectory: URL) throws -> BackupModuleExportResult {
        let fm = FileManager.default
        let audioDir = moduleDirectory.appendingPathComponent(Self.audioFolderName, isDirectory: true)
        try fm.createDirectory(at: audioDir, withIntermediateDirectories: true)

        var exportedItems: [GeneratedSpeechItem] = []
        var totalBytes: Int64 = 0

        for item in libraryStore.items {
            let sourceURL = libraryStore.audioURL(for: item)
            guard fm.fileExists(atPath: sourceURL.path) else { continue }
            let safeFileName = URL(fileURLWithPath: item.audioFileName).lastPathComponent
            let destURL = audioDir.appendingPathComponent(safeFileName)
            if fm.fileExists(atPath: destURL.path) {
                try fm.removeItem(at: destURL)
            }
            try fm.copyItem(at: sourceURL, to: destURL)
            let size = (try? fm.attributesOfItem(atPath: destURL.path)[.size] as? NSNumber)?.int64Value ?? item.fileSizeBytes
            totalBytes += size
            exportedItems.append(item)
        }

        let metadataData = try BackupCoding.encoder.encode(exportedItems)
        try metadataData.write(to: moduleDirectory.appendingPathComponent(Self.metadataFileName), options: .atomic)
        totalBytes += Int64(metadataData.count)

        return BackupModuleExportResult(
            itemCount: exportedItems.count,
            byteCount: totalBytes
        )
    }

    func inspectBackup(entry: BackupManifest.ModuleEntry, moduleDirectory: URL) throws -> BackupModuleInspection {
        let records = try readRecords(in: moduleDirectory)
        let fm = FileManager.default
        var validCount = 0
        var audioBytes: Int64 = 0
        for record in records {
            if fm.fileExists(atPath: record.sourceAudioURL.path) {
                validCount += 1
                let size = (try? fm.attributesOfItem(atPath: record.sourceAudioURL.path)[.size] as? NSNumber)?.int64Value ?? record.item.fileSizeBytes
                audioBytes += size
            }
        }
        let summary: String
        if validCount == 0 {
            summary = "暂无语音记录"
        } else {
            let sizeText = ByteCountFormatter.string(fromByteCount: audioBytes, countStyle: .file)
            summary = "\(validCount) 条 · \(sizeText)"
        }
        return BackupModuleInspection(
            id: id,
            displayName: displayName,
            symbolName: symbolName,
            summary: summary,
            itemCount: validCount,
            byteCount: audioBytes,
            isSensitive: isSensitive
        )
    }

    func importData(entry: BackupManifest.ModuleEntry, moduleDirectory: URL, strategy: BackupImportStrategy) throws -> BackupModuleImportResult {
        let records = try readRecords(in: moduleDirectory)
        if strategy == .replace, case .speechItem = audioPlayer.activeSource {
            audioPlayer.stop()
        }
        let result = try libraryStore.restoreBackupItems(records, replaceExisting: strategy == .replace)
        return BackupModuleImportResult(
            moduleID: id,
            displayName: displayName,
            summary: "语音库 \(result.imported) 条"
        )
    }

    private func readRecords(in moduleDirectory: URL) throws -> [(item: GeneratedSpeechItem, sourceAudioURL: URL)] {
        let metadataURL = moduleDirectory.appendingPathComponent(Self.metadataFileName)
        guard FileManager.default.fileExists(atPath: metadataURL.path) else {
            throw AppBackupError.missingModulePayload(displayName)
        }
        let items: [GeneratedSpeechItem]
        do {
            let data = try Data(contentsOf: metadataURL)
            items = try BackupCoding.decoder.decode([GeneratedSpeechItem].self, from: data)
        } catch {
            throw AppBackupError.corruptedModulePayload(displayName)
        }

        let audioDir = moduleDirectory.appendingPathComponent(Self.audioFolderName, isDirectory: true).standardizedFileURL
        return try items.map { item in
            let fileName = item.audioFileName
            guard !fileName.isEmpty,
                  !fileName.contains("/"),
                  !fileName.contains("\\"),
                  fileName != ".",
                  fileName != ".." else {
                throw AppBackupError.corruptedModulePayload(displayName)
            }
            let audioURL = audioDir.appendingPathComponent(fileName).standardizedFileURL
            guard audioURL.deletingLastPathComponent() == audioDir else {
                throw AppBackupError.corruptedModulePayload(displayName)
            }
            return (item, audioURL)
        }
    }
}

// MARK: - Built-in Module: API Keys (Optional & Sensitive)

@MainActor
final class APIKeyBackupModule: BackupModule {
    static let moduleID = "api_keys"

    let id = APIKeyBackupModule.moduleID
    let displayName = "API 密钥"
    let symbolName = "key.fill"
    let schemaVersion = 1
    let defaultExportSelected = false
    let isSensitive = true

    private let apiKeyStore: APIKeyStore
    private static let fileName = "api_keys.json"

    struct ExportedKey: Codable, Equatable {
        let id: UUID
        let label: String
        let rawKey: String
        let isEnabled: Bool
        let createdAt: Date
    }

    struct Payload: Codable, Equatable {
        let keys: [ExportedKey]
    }

    init(apiKeyStore: APIKeyStore) {
        self.apiKeyStore = apiKeyStore
    }

    var hasExportableData: Bool {
        !apiKeyStore.keys.isEmpty
    }

    func currentSummary() -> String {
        guard !apiKeyStore.keys.isEmpty else { return "暂无密钥" }
        return "\(apiKeyStore.keys.count) 个密钥 · 含明文"
    }

    func exportData(to moduleDirectory: URL) throws -> BackupModuleExportResult {
        try FileManager.default.createDirectory(at: moduleDirectory, withIntermediateDirectories: true)

        let exported: [ExportedKey] = apiKeyStore.keys.compactMap { item in
            guard let secret = apiKeyStore.secret(for: item.id), !secret.isEmpty else { return nil }
            return ExportedKey(
                id: item.id,
                label: item.label,
                rawKey: secret,
                isEnabled: item.isEnabled,
                createdAt: item.createdAt
            )
        }

        let data = try BackupCoding.encoder.encode(Payload(keys: exported))
        try data.write(to: moduleDirectory.appendingPathComponent(Self.fileName), options: .atomic)

        return BackupModuleExportResult(
            itemCount: exported.count,
            byteCount: Int64(data.count)
        )
    }

    func inspectBackup(entry: BackupManifest.ModuleEntry, moduleDirectory: URL) throws -> BackupModuleInspection {
        let payload = try readPayload(in: moduleDirectory)
        let summary = payload.keys.isEmpty ? "暂无密钥" : "\(payload.keys.count) 个密钥"
        return BackupModuleInspection(
            id: id,
            displayName: displayName,
            symbolName: symbolName,
            summary: summary,
            itemCount: payload.keys.count,
            byteCount: entry.byteCount,
            isSensitive: isSensitive
        )
    }

    func importData(entry: BackupManifest.ModuleEntry, moduleDirectory: URL, strategy: BackupImportStrategy) throws -> BackupModuleImportResult {
        let payload = try readPayload(in: moduleDirectory)
        let records = payload.keys.map {
            APIKeyStore.BackupKeyRecord(
                id: $0.id,
                label: $0.label,
                rawKey: $0.rawKey,
                isEnabled: $0.isEnabled,
                createdAt: $0.createdAt
            )
        }
        let result = try apiKeyStore.restoreBackupKeys(records, replaceExisting: strategy == .replace)
        return BackupModuleImportResult(
            moduleID: id,
            displayName: displayName,
            summary: "密钥 \(result.imported) 个"
        )
    }

    private static func isValidVoiceToken(_ token: String) -> Bool {
        if token.hasPrefix(VoiceSelection.customStoragePrefix) {
            let idPart = String(token.dropFirst(VoiceSelection.customStoragePrefix.count))
            return UUID(uuidString: idPart) != nil
        }
        return TTSVoice.allVoices.contains { $0.name.caseInsensitiveCompare(token) == .orderedSame }
    }

    private func readPayload(in moduleDirectory: URL) throws -> Payload {
        let fileURL = moduleDirectory.appendingPathComponent(Self.fileName)
        guard FileManager.default.fileExists(atPath: fileURL.path) else {
            throw AppBackupError.missingModulePayload(displayName)
        }
        do {
            let data = try Data(contentsOf: fileURL)
            return try BackupCoding.decoder.decode(Payload.self, from: data)
        } catch {
            throw AppBackupError.corruptedModulePayload(displayName)
        }
    }
}

// MARK: - Built-in Module: Custom Voices

@MainActor
final class CustomVoicesBackupModule: BackupModule {
    static let moduleID = "custom_voices"

    let id = CustomVoicesBackupModule.moduleID
    let displayName = "定制音色"
    let symbolName = "person.wave.2.fill"
    let schemaVersion = 1
    let defaultExportSelected = true
    let isSensitive = false

    private let customVoiceStore: CustomVoiceStore
    private let audioPlayer: AudioPlayerManager
    private static let metadataFileName = "custom_voices.json"
    private static let samplesFolderName = "samples"

    init(customVoiceStore: CustomVoiceStore, audioPlayer: AudioPlayerManager) {
        self.customVoiceStore = customVoiceStore
        self.audioPlayer = audioPlayer
    }

    var hasExportableData: Bool {
        !customVoiceStore.voices.isEmpty
    }

    func currentSummary() -> String {
        let count = customVoiceStore.voices.count
        guard count > 0 else { return "暂无定制音色" }
        let bytes = customVoiceStore.totalSampleStorageBytes
        if bytes > 0 {
            let sizeText = ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
            return "\(count) 个定制音色 · 试听缓存 \(sizeText)"
        }
        return "\(count) 个定制音色"
    }

    func exportData(to moduleDirectory: URL) throws -> BackupModuleExportResult {
        let fm = FileManager.default
        let samplesDir = moduleDirectory.appendingPathComponent(Self.samplesFolderName, isDirectory: true)
        try fm.createDirectory(at: samplesDir, withIntermediateDirectories: true)

        var exportedVoices: [CustomVoice] = []
        var totalBytes: Int64 = 0

        for voice in customVoiceStore.voices {
            var copy = voice
            if let sourceURL = customVoiceStore.sampleAudioURL(for: voice),
               fm.fileExists(atPath: sourceURL.path),
               let fileName = voice.sampleAudioFileName {
                let targetURL = samplesDir.appendingPathComponent(fileName)
                if fm.fileExists(atPath: targetURL.path) {
                    try fm.removeItem(at: targetURL)
                }
                try fm.copyItem(at: sourceURL, to: targetURL)
                let size = (try? fm.attributesOfItem(atPath: targetURL.path)[.size] as? NSNumber)?.int64Value ?? 0
                totalBytes += size
            } else {
                copy.sampleAudioFileName = nil
            }
            exportedVoices.append(copy)
        }

        let metadataData = try BackupCoding.encoder.encode(exportedVoices)
        try metadataData.write(to: moduleDirectory.appendingPathComponent(Self.metadataFileName), options: .atomic)
        totalBytes += Int64(metadataData.count)

        return BackupModuleExportResult(
            itemCount: exportedVoices.count,
            byteCount: totalBytes
        )
    }

    func inspectBackup(entry: BackupManifest.ModuleEntry, moduleDirectory: URL) throws -> BackupModuleInspection {
        let voices = try readVoices(in: moduleDirectory)
        let summary: String
        if voices.isEmpty {
            summary = "无定制音色"
        } else {
            let sizeText = ByteCountFormatter.string(fromByteCount: entry.byteCount, countStyle: .file)
            summary = "\(voices.count) 个定制音色 · \(sizeText)"
        }
        return BackupModuleInspection(
            id: id,
            displayName: displayName,
            symbolName: symbolName,
            summary: summary,
            itemCount: voices.count,
            byteCount: entry.byteCount,
            isSensitive: isSensitive
        )
    }

    func importData(entry: BackupManifest.ModuleEntry, moduleDirectory: URL, strategy: BackupImportStrategy) throws -> BackupModuleImportResult {
        let voices = try readVoices(in: moduleDirectory)
        let samplesDir = moduleDirectory.appendingPathComponent(Self.samplesFolderName, isDirectory: true)
        let incoming: [(voice: CustomVoice, sourceSampleURL: URL?)] = voices.map { voice in
            guard let fileName = voice.sampleAudioFileName, !fileName.isEmpty else {
                return (voice, nil)
            }
            let safeName = URL(fileURLWithPath: fileName).lastPathComponent
            let url = samplesDir.appendingPathComponent(safeName)
            return (voice, FileManager.default.fileExists(atPath: url.path) ? url : nil)
        }

        if strategy == .replace && audioPlayer.activeSource.isPreviewSample {
            audioPlayer.stop()
        }

        let result = try customVoiceStore.restoreBackupVoices(incoming, replaceExisting: strategy == .replace)
        return BackupModuleImportResult(
            moduleID: id,
            displayName: displayName,
            summary: "定制音色 \(result.imported) 个"
        )
    }

    private func readVoices(in moduleDirectory: URL) throws -> [CustomVoice] {
        let fileURL = moduleDirectory.appendingPathComponent(Self.metadataFileName)
        guard FileManager.default.fileExists(atPath: fileURL.path) else {
            throw AppBackupError.missingModulePayload(displayName)
        }
        do {
            let data = try Data(contentsOf: fileURL)
            return try BackupCoding.decoder.decode([CustomVoice].self, from: data)
        } catch {
            throw AppBackupError.corruptedModulePayload(displayName)
        }
    }
}

// MARK: - Backup Service Orchestrator

@MainActor
final class AppBackupService {
    let modules: [any BackupModule]
    private let bundle: Bundle

    private static let manifestFileName = "manifest.json"
    private static let modulesDirectoryName = "modules"

    init(appState: AppState, additionalModules: [any BackupModule] = [], bundle: Bundle = .main) {
        self.modules = [
            CustomVoicesBackupModule(customVoiceStore: appState.customVoiceStore, audioPlayer: appState.audioPlayer),
            SettingsBackupModule(appState: appState),
            SpeechLibraryBackupModule(libraryStore: appState.libraryStore, audioPlayer: appState.audioPlayer),
            APIKeyBackupModule(apiKeyStore: appState.apiKeyStore),
        ] + additionalModules
        self.bundle = bundle
    }

    var defaultExportSelection: Set<String> {
        Set(modules.filter(\.defaultExportSelected).map(\.id))
    }

    /// 导出选中模块并打包为标准 ZIP 文件（返回位于临时导出目录中的 .zip 文件路径）
    func exportBackup(
        selectedModuleIDs: Set<String>,
        outputDirectory: URL? = nil,
        date: Date = Date()
    ) async throws -> URL {
        let chosenModules = modules.filter { selectedModuleIDs.contains($0.id) }
        guard !chosenModules.isEmpty else {
            throw AppBackupError.noModulesSelected
        }

        let fm = FileManager.default
        let stagingDir = fm.temporaryDirectory.appendingPathComponent("Sonora_Backup_Stage_\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: stagingDir, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: stagingDir) }

        let modulesRoot = stagingDir.appendingPathComponent(Self.modulesDirectoryName, isDirectory: true)
        try fm.createDirectory(at: modulesRoot, withIntermediateDirectories: true)

        var manifestEntries: [BackupManifest.ModuleEntry] = []
        for module in chosenModules {
            let relativePath = "\(Self.modulesDirectoryName)/\(module.id)"
            let moduleDir = stagingDir.appendingPathComponent(relativePath, isDirectory: true)
            let result = try module.exportData(to: moduleDir)
            manifestEntries.append(
                BackupManifest.ModuleEntry(
                    id: module.id,
                    schemaVersion: module.schemaVersion,
                    displayName: module.displayName,
                    relativePath: relativePath,
                    itemCount: result.itemCount,
                    byteCount: result.byteCount,
                    isSensitive: module.isSensitive,
                    metadata: result.metadata
                )
            )
        }

        let manifest = BackupManifest(
            schemaVersion: BackupManifest.currentSchemaVersion,
            appName: (bundle.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String) ?? "Sonora",
            bundleIdentifier: bundle.bundleIdentifier ?? "com.sonora.tts",
            appVersion: (bundle.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String) ?? "0.0.0",
            appBuild: (bundle.object(forInfoDictionaryKey: "CFBundleVersion") as? String) ?? "0",
            exportedAt: date,
            modules: manifestEntries,
            extensions: nil
        )

        let manifestData = try BackupCoding.encoder.encode(manifest)
        try manifestData.write(to: stagingDir.appendingPathComponent(Self.manifestFileName), options: .atomic)

        let exportDir = outputDirectory ?? fm.temporaryDirectory.appendingPathComponent("Sonora_Export_\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: exportDir, withIntermediateDirectories: true)
        let archiveURL = exportDir.appendingPathComponent(Self.makeArchiveFileName(for: date))

        do {
            try await Task.detached(priority: .userInitiated) {
                try ZIPArchive.createArchive(from: stagingDir, to: archiveURL)
            }.value
            return archiveURL
        } catch {
            if outputDirectory == nil {
                try? fm.removeItem(at: exportDir)
            }
            throw error
        }
    }

    /// 解压并解析备份 ZIP 包，返回可供用户确认恢复内容的检查报告
    func inspectBackup(at archiveURL: URL) async throws -> BackupInspectionReport {
        let fm = FileManager.default
        let stagingParent = fm.temporaryDirectory.appendingPathComponent("Sonora_Restore_\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: stagingParent, withIntermediateDirectories: true)

        do {
            try await Task.detached(priority: .userInitiated) {
                try ZIPArchive.extractArchive(at: archiveURL, to: stagingParent)
            }.value

            let backupRoot = try locateBackupRoot(in: stagingParent)
            let manifestURL = backupRoot.appendingPathComponent(Self.manifestFileName)
            let manifestData = try Data(contentsOf: manifestURL)
            let manifest: BackupManifest
            do {
                manifest = try BackupCoding.decoder.decode(BackupManifest.self, from: manifestData)
            } catch {
                throw AppBackupError.corruptedModulePayload("备份清单")
            }

            guard manifest.schemaVersion <= BackupManifest.currentSchemaVersion else {
                throw AppBackupError.unsupportedManifestVersion(manifest.schemaVersion)
            }

            let moduleMap = Dictionary(uniqueKeysWithValues: modules.map { ($0.id, $0) })
            var supported: [BackupModuleInspection] = []
            var unsupported: [BackupManifest.ModuleEntry] = []

            for entry in manifest.modules {
                guard let module = moduleMap[entry.id], entry.schemaVersion <= module.schemaVersion else {
                    unsupported.append(entry)
                    continue
                }
                let moduleDir = try resolvedModuleDirectory(for: entry, in: backupRoot)
                let inspection = try module.inspectBackup(entry: entry, moduleDirectory: moduleDir)
                supported.append(inspection)
            }

            return BackupInspectionReport(
                manifest: manifest,
                extractedRootURL: backupRoot,
                stagingParentURL: stagingParent,
                supportedModules: supported,
                unsupportedModules: unsupported
            )
        } catch {
            try? fm.removeItem(at: stagingParent)
            throw error
        }
    }

    /// 执行恢复，并广播恢复完成通知让其他页面（如工作台）即时刷新
    func restoreBackup(
        from report: BackupInspectionReport,
        selectedModuleIDs: Set<String>,
        strategy: BackupImportStrategy
    ) throws -> BackupRestoreReport {
        let moduleMap = Dictionary(uniqueKeysWithValues: modules.map { ($0.id, $0) })
        let targetEntries = report.manifest.modules.filter { selectedModuleIDs.contains($0.id) && moduleMap[$0.id] != nil }
        guard !targetEntries.isEmpty else {
            throw AppBackupError.noModulesSelected
        }

        var results: [BackupModuleImportResult] = []
        for entry in targetEntries {
            guard let module = moduleMap[entry.id], entry.schemaVersion <= module.schemaVersion else { continue }
            let moduleDir = try resolvedModuleDirectory(for: entry, in: report.extractedRootURL)
            let result = try module.importData(entry: entry, moduleDirectory: moduleDir, strategy: strategy)
            results.append(result)
        }

        NotificationCenter.default.post(name: .sonoraDataDidRestore, object: nil)
        return BackupRestoreReport(
            results: results,
            skippedUnsupportedModules: report.unsupportedModules
        )
    }

    // MARK: - Helpers

    private func locateBackupRoot(in extractedDir: URL) throws -> URL {
        let fm = FileManager.default
        let rootManifest = extractedDir.appendingPathComponent(Self.manifestFileName)
        if fm.fileExists(atPath: rootManifest.path) {
            return extractedDir
        }

        // 兼容用户在电脑上解压后把外层目录重新压缩的情况
        let children = (try? fm.contentsOfDirectory(
            at: extractedDir,
            includingPropertiesForKeys: [.isDirectoryKey],
            options: [.skipsHiddenFiles]
        )) ?? []
        let dirs = children.filter { (try? $0.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true }
        if dirs.count == 1 {
            let nestedManifest = dirs[0].appendingPathComponent(Self.manifestFileName)
            if fm.fileExists(atPath: nestedManifest.path) {
                return dirs[0]
            }
        }

        throw AppBackupError.manifestNotFound
    }

    private func resolvedModuleDirectory(for entry: BackupManifest.ModuleEntry, in backupRoot: URL) throws -> URL {
        let raw = entry.relativePath.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !raw.isEmpty,
              !raw.hasPrefix("/"),
              !raw.contains(".."),
              !raw.contains("\\") else {
            throw AppBackupError.invalidModulePath(entry.relativePath)
        }
        let root = backupRoot.standardizedFileURL
        let resolved = root.appendingPathComponent(raw, isDirectory: true).standardizedFileURL
        let rootPrefix = root.path.hasSuffix("/") ? root.path : root.path + "/"
        guard resolved.path.hasPrefix(rootPrefix) else {
            throw AppBackupError.invalidModulePath(entry.relativePath)
        }
        return resolved
    }

    private static func makeArchiveFileName(for date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyyMMdd-HHmmss"
        return "Sonora-Backup-\(formatter.string(from: date)).zip"
    }
}

private enum BackupCoding {
    static var encoder: JSONEncoder {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        return encoder
    }

    static var decoder: JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }
}
