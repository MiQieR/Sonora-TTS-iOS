import Foundation
import SwiftUI

extension Notification.Name {
    static let sonoraDataDidRestore = Notification.Name("com.sonora.tts.dataDidRestore")
}

enum AppTab: Int, Hashable {
    case synthesize = 0
    case library = 1
    case settings = 2
}

struct ExportPayload: Identifiable {
    let id = UUID()
    let fileURLs: [URL]

    func removeCopies() {
        guard let directory = fileURLs.first?.deletingLastPathComponent(),
              directory.lastPathComponent.hasPrefix("Sonora_Export_"),
              directory.deletingLastPathComponent().standardizedFileURL == FileManager.default.temporaryDirectory.standardizedFileURL else { return }
        try? FileManager.default.removeItem(at: directory)
    }
}

@MainActor
final class AppState: ObservableObject {
    @Published var selectedTab: AppTab = .synthesize
    @Published var toast: ToastMessage?
    @Published var loadingSampleVoiceName: String?
    @Published var activeExportPayload: ExportPayload?
    @Published var pendingImportBackupURL: URL?
    @Published var playerSheetItem: GeneratedSpeechItem?
    @Published var isLibrarySelecting: Bool = false
    @Published private(set) var isPreparingExport = false
    /// 当前可见的详情播放器页面计数，> 0 时自动隐藏全局迷你播放条
    @Published var activePlayerDetailCount: Int = 0

    var shouldShowMiniPlayer: Bool {
        selectedTab != .synthesize
            && activePlayerDetailCount == 0
            && !(selectedTab == .library && isLibrarySelecting)
    }

    @Published var appearanceMode: AppAppearanceMode {
        didSet { defaults.set(appearanceMode.rawValue, forKey: Keys.appearanceMode) }
    }

    @Published var appTheme: AppTheme {
        didSet {
            AppTheme.current = appTheme
            defaults.set(appTheme.rawValue, forKey: Keys.appTheme)
        }
    }

    @Published var customBaseURL: String {
        didSet { defaults.set(customBaseURL, forKey: Keys.baseURL) }
    }

    @Published var exportFormat: ExportAudioFormat {
        didSet { defaults.set(exportFormat.rawValue, forKey: Keys.exportFormat) }
    }

    @Published var autoSaveToLibrary: Bool {
        didSet { defaults.set(autoSaveToLibrary, forKey: Keys.autoSave) }
    }

    let apiKeyStore: APIKeyStore
    let libraryStore: SpeechLibraryStore
    let stylePresetStore: StylePresetStore
    let audioPlayer: AudioPlayerManager
    let voiceSampleService = VoiceSampleService()
    let ttsClient: GeminiTTSClient
    let userDefaults: UserDefaults
    private var defaults: UserDefaults { userDefaults }

    private var toastDismissTask: Task<Void, Never>?
    private var sampleTask: Task<Void, Never>?

    private enum Keys {
        static let appearanceMode = SonoraDefaultsKey.appearanceMode
        static let appTheme = SonoraDefaultsKey.appTheme
        static let baseURL = SonoraDefaultsKey.customBaseURL
        static let exportFormat = SonoraDefaultsKey.exportFormat
        static let autoSave = SonoraDefaultsKey.autoSaveToLibrary
    }

    init(defaults: UserDefaults = .standard, libraryStore: SpeechLibraryStore? = nil, ttsClient: GeminiTTSClient = GeminiTTSClient()) {
        SonoraDefaultsMigration.migrateIfNeeded(defaults: defaults)
        self.userDefaults = defaults
        self.apiKeyStore = APIKeyStore(defaults: defaults)
        self.libraryStore = libraryStore ?? SpeechLibraryStore()
        self.stylePresetStore = StylePresetStore(defaults: defaults)
        self.ttsClient = ttsClient
        self.audioPlayer = AudioPlayerManager(defaults: defaults)
        let rawAppearance = defaults.string(forKey: Keys.appearanceMode) ?? AppAppearanceMode.system.rawValue
        self.appearanceMode = AppAppearanceMode(rawValue: rawAppearance) ?? .system

        let rawTheme = defaults.string(forKey: Keys.appTheme) ?? AppTheme.tech.rawValue
        let resolvedTheme = AppTheme(rawValue: rawTheme) ?? .tech
        self.appTheme = resolvedTheme
        AppTheme.current = resolvedTheme

        self.customBaseURL = defaults.string(forKey: Keys.baseURL) ?? GeminiTTSClient.defaultBaseURL
        let rawFmt = defaults.string(forKey: Keys.exportFormat) ?? ExportAudioFormat.wav.rawValue
        self.exportFormat = ExportAudioFormat(rawValue: rawFmt) ?? .wav
        if defaults.object(forKey: Keys.autoSave) == nil {
            self.autoSaveToLibrary = true
        } else {
            self.autoSaveToLibrary = defaults.bool(forKey: Keys.autoSave)
        }

        // 静默清理旧版本可能遗留的远程试听音频缓存，全部 30 个音色已内置于 App Bundle
        let sampleService = self.voiceSampleService
        Task.detached(priority: .utility) {
            await sampleService.clearCache()
        }
    }

    func showToast(_ text: String, style: ToastMessage.Style = .info) {
        toastDismissTask?.cancel()
        withAnimation(DS.Motion.spring) {
            toast = ToastMessage(text: text, style: style)
        }
        toastDismissTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 2_200_000_000)
            guard !Task.isCancelled else { return }
            withAnimation(DS.Motion.quick) {
                self?.toast = nil
            }
        }
    }

    /// 试听官方预设音色示例（优先 App 内置离线音频，零 API 额度消耗）
    func toggleVoiceSample(_ voice: TTSVoice) {
        if audioPlayer.isPlayingVoiceSample(voice.name) {
            audioPlayer.stop()
            return
        }
        if loadingSampleVoiceName == voice.name { return }
        stopVoicePreview()

        // 若已内置于 App Bundle，同步直接播放，无加载闪烁
        if let bundledURL = VoiceSampleService.bundledSampleURL(for: voice) {
            do {
                try audioPlayer.play(url: bundledURL, source: .voiceSample(voiceName: voice.name))
            } catch {
                showToast("无法播放试听音频：\(error.localizedDescription)", style: .error)
            }
            return
        }

        loadingSampleVoiceName = voice.name

        sampleTask = Task { [weak self] in
            guard let self else { return }
            defer {
                if !Task.isCancelled {
                    self.loadingSampleVoiceName = nil
                }
            }
            do {
                let sampleURL = try await self.voiceSampleService.fetchSampleURL(for: voice)
                guard !Task.isCancelled else { return }
                try self.audioPlayer.play(url: sampleURL, source: .voiceSample(voiceName: voice.name))
            } catch {
                guard !Task.isCancelled else { return }
                self.showToast(error.localizedDescription, style: .error)
            }
        }
    }

    func stopVoicePreview() {
        sampleTask?.cancel()
        sampleTask = nil
        loadingSampleVoiceName = nil
        if case .voiceSample = audioPlayer.activeSource { audioPlayer.stop() }
    }

    /// 播放语音库中的已保存条目
    func togglePlayLibraryItem(_ item: GeneratedSpeechItem) {
        stopVoicePreview()
        let fileURL = libraryStore.audioURL(for: item)
        guard FileManager.default.fileExists(atPath: fileURL.path) else {
            showToast("音频文件已丢失", style: .error)
            return
        }
        do {
            try audioPlayer.play(url: fileURL, source: .speechItem(item))
        } catch {
            showToast("无法播放音频：\(error.localizedDescription)", style: .error)
        }
    }

    /// 跳转到指定时间点并开始播放语音库条目（用于点击文段跳播）
    func playLibraryItem(_ item: GeneratedSpeechItem, startingAt time: TimeInterval) {
        stopVoicePreview()
        let fileURL = libraryStore.audioURL(for: item)
        guard FileManager.default.fileExists(atPath: fileURL.path) else {
            showToast("音频文件已丢失", style: .error)
            return
        }
        do {
            try audioPlayer.play(url: fileURL, source: .speechItem(item), startingAt: time)
        } catch {
            showToast("无法播放音频：\(error.localizedDescription)", style: .error)
        }
    }

    /// 处理外部通过系统「文件」App 分享或「用 Sonora 打开」传入的备份 ZIP 文件
    func handleIncomingBackupURL(_ url: URL) {
        guard url.isFileURL else { return }
        do {
            let stagedURL = try BackupImportFileHelper.stageLocalCopy(from: url)
            if let previous = pendingImportBackupURL {
                try? FileManager.default.removeItem(at: previous)
            }
            selectedTab = .settings
            pendingImportBackupURL = stagedURL
        } catch {
            showToast("无法读取备份文件：\(error.localizedDescription)", style: .error)
        }
    }

    /// 导出单个语音文件（WAV 或 M4A）并唤起系统分享/存到文件面板
    func exportAudioFile(wavURL: URL, title: String, formatOverride: ExportAudioFormat? = nil) {
        prepareExport([(wavURL, title)], format: formatOverride ?? exportFormat)
    }

    /// 批量导出多条语音文件并一次性唤起系统分享 / 保存到「文件」面板
    func exportAudioFiles(_ items: [GeneratedSpeechItem], formatOverride: ExportAudioFormat? = nil) {
        let entries = items.map { (libraryStore.audioURL(for: $0), $0.title) }
        prepareExport(entries, format: formatOverride ?? exportFormat)
    }

    private func prepareExport(_ entries: [(wavURL: URL, title: String)], format: ExportAudioFormat) {
        guard !entries.isEmpty, !isPreparingExport, activeExportPayload == nil else { return }
        isPreparingExport = true
        Task { [weak self] in
            guard let self else { return }
            defer { self.isPreparingExport = false }
            do {
                let urls = try await AudioCodec.prepareBatchExportCopies(entries: entries, format: format)
                self.activeExportPayload = ExportPayload(fileURLs: urls)
            } catch {
                self.showToast("导出失败：\(error.localizedDescription)", style: .error)
            }
        }
    }
}
