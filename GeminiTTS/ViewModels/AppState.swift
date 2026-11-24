import Foundation
import SwiftUI

enum AppTab: Int, Hashable {
    case synthesize = 0
    case library = 1
    case settings = 2
}

struct ExportPayload: Identifiable {
    let id = UUID()
    let fileURLs: [URL]
}

@MainActor
final class AppState: ObservableObject {
    @Published var selectedTab: AppTab = .synthesize
    @Published var toast: ToastMessage?
    @Published var loadingSampleVoiceName: String?
    @Published var activeExportPayload: ExportPayload?
    @Published var playerSheetItem: GeneratedSpeechItem?
    @Published var isLibrarySelecting: Bool = false
    @Published var isPreparingBatchExport: Bool = false
    /// 当前可见的详情播放器页面计数，> 0 时自动隐藏全局迷你播放条
    @Published var activePlayerDetailCount: Int = 0

    var shouldShowMiniPlayer: Bool {
        selectedTab != .synthesize
            && activePlayerDetailCount == 0
            && !(selectedTab == .library && isLibrarySelecting)
    }

    @Published var appearanceMode: AppAppearanceMode {
        didSet { UserDefaults.standard.set(appearanceMode.rawValue, forKey: Keys.appearanceMode) }
    }

    @Published var customBaseURL: String {
        didSet { UserDefaults.standard.set(customBaseURL, forKey: Keys.baseURL) }
    }

    @Published var exportFormat: ExportAudioFormat {
        didSet { UserDefaults.standard.set(exportFormat.rawValue, forKey: Keys.exportFormat) }
    }

    @Published var autoSaveToLibrary: Bool {
        didSet { UserDefaults.standard.set(autoSaveToLibrary, forKey: Keys.autoSave) }
    }

    let apiKeyStore = APIKeyStore()
    let libraryStore = SpeechLibraryStore()
    let stylePresetStore = StylePresetStore()
    let audioPlayer = AudioPlayerManager()
    let voiceSampleService = VoiceSampleService()
    let ttsClient = GeminiTTSClient()

    private var toastDismissTask: Task<Void, Never>?

    private enum Keys {
        static let appearanceMode = "gemini_tts_appearance_mode"
        static let baseURL = "gemini_tts_custom_base_url"
        static let exportFormat = "gemini_tts_export_format"
        static let autoSave = "gemini_tts_auto_save_library"
    }

    init() {
        let rawAppearance = UserDefaults.standard.string(forKey: Keys.appearanceMode) ?? AppAppearanceMode.system.rawValue
        self.appearanceMode = AppAppearanceMode(rawValue: rawAppearance) ?? .system

        self.customBaseURL = UserDefaults.standard.string(forKey: Keys.baseURL) ?? GeminiTTSClient.defaultBaseURL
        let rawFmt = UserDefaults.standard.string(forKey: Keys.exportFormat) ?? ExportAudioFormat.wav.rawValue
        self.exportFormat = ExportAudioFormat(rawValue: rawFmt) ?? .wav
        if UserDefaults.standard.object(forKey: Keys.autoSave) == nil {
            self.autoSaveToLibrary = true
        } else {
            self.autoSaveToLibrary = UserDefaults.standard.bool(forKey: Keys.autoSave)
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

        // 若已内置于 App Bundle，同步直接播放，无加载闪烁
        if let bundledURL = VoiceSampleService.bundledSampleURL(for: voice) {
            do {
                try audioPlayer.play(url: bundledURL, source: .voiceSample(voiceName: voice.name))
            } catch {
                showToast("无法播放试听音频：\(error.localizedDescription)", style: .error)
            }
            return
        }

        if loadingSampleVoiceName == voice.name {
            return
        }
        loadingSampleVoiceName = voice.name

        Task { [weak self] in
            guard let self else { return }
            defer {
                if self.loadingSampleVoiceName == voice.name {
                    self.loadingSampleVoiceName = nil
                }
            }
            do {
                let sampleURL = try await self.voiceSampleService.fetchSampleURL(for: voice)
                try self.audioPlayer.play(url: sampleURL, source: .voiceSample(voiceName: voice.name))
            } catch {
                self.showToast(error.localizedDescription, style: .error)
            }
        }
    }

    /// 播放语音库中的已保存条目
    func togglePlayLibraryItem(_ item: GeneratedSpeechItem) {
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

    /// 导出单个语音文件（WAV 或 M4A）并唤起系统分享/存到文件面板
    func exportAudioFile(wavURL: URL, title: String, formatOverride: ExportAudioFormat? = nil) {
        let format = formatOverride ?? exportFormat
        Task { [weak self] in
            guard let self else { return }
            do {
                let preparedURL = try await AudioCodec.prepareExportCopy(from: wavURL, title: title, format: format)
                self.activeExportPayload = ExportPayload(fileURLs: [preparedURL])
            } catch {
                self.showToast("导出失败：\(error.localizedDescription)", style: .error)
            }
        }
    }

    /// 批量导出多条语音文件并一次性唤起系统分享 / 保存到「文件」面板
    func exportAudioFiles(_ items: [GeneratedSpeechItem], formatOverride: ExportAudioFormat? = nil, onFinished: (() -> Void)? = nil) {
        guard !items.isEmpty, !isPreparingBatchExport else { return }
        let format = formatOverride ?? exportFormat
        let entries: [(wavURL: URL, title: String)] = items.compactMap { item in
            let url = libraryStore.audioURL(for: item)
            guard FileManager.default.fileExists(atPath: url.path) else { return nil }
            return (url, item.title)
        }
        guard !entries.isEmpty else {
            showToast("所选音频文件不可用", style: .error)
            return
        }

        isPreparingBatchExport = true
        Task { [weak self] in
            guard let self else { return }
            defer {
                self.isPreparingBatchExport = false
                onFinished?()
            }
            do {
                let urls = try await AudioCodec.prepareBatchExportCopies(entries: entries, format: format)
                self.activeExportPayload = ExportPayload(fileURLs: urls)
            } catch {
                self.showToast("批量导出失败：\(error.localizedDescription)", style: .error)
            }
        }
    }
}
