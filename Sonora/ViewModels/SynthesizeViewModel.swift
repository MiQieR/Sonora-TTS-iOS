import Foundation
import SwiftUI

struct SynthesizedDraft: Identifiable {
    let id: UUID
    let wavData: Data
    let tempFileURL: URL
    let originalText: String
    let model: GeminiTTSModel
    let voice: TTSVoice
    let languageDisplayName: String
    let styleInstruction: String
    let durationSeconds: TimeInterval
    let usedKeyLabel: String
    let chunkCount: Int
}

@MainActor
final class SynthesizeViewModel: ObservableObject {
    @Published var inputText: String = "" {
        didSet {
            updateDetectedLanguage()
        }
    }
    @Published var selectedModel: GeminiTTSModel {
        didSet { defaults.set(selectedModel.rawValue, forKey: Keys.model) }
    }
    @Published var selectedVoice: TTSVoice {
        didSet {
            defaults.set(selectedVoice.name, forKey: Keys.voice)
            recordRecentVoice(selectedVoice)
        }
    }
    @Published private(set) var recentVoiceNames: [String]
    @Published var selectedLanguage: TTSLanguage {
        didSet { defaults.set(selectedLanguage.code, forKey: Keys.language) }
    }
    @Published var styleInstruction: String = ""
    @Published var detectedLanguageName: String?

    @Published var isGenerating: Bool = false
    @Published var progressStatusText: String = ""
    @Published var errorMessage: String?
    @Published var latestDraft: SynthesizedDraft?

    private let defaults: UserDefaults
    private var generationTask: Task<Void, Never>?
    private var generationID: UUID?
    private var languageSample = ""
    private var restoreObserver: NSObjectProtocol?

    private enum Keys {
        static let model = SonoraDefaultsKey.selectedModel
        static let voice = SonoraDefaultsKey.selectedVoice
        static let recentVoices = SonoraDefaultsKey.recentVoices
        static let language = SonoraDefaultsKey.selectedLanguage
    }

    init(defaults: UserDefaults = .standard) {
        SonoraDefaultsMigration.migrateIfNeeded(defaults: defaults)
        self.defaults = defaults
        let modelRaw = defaults.string(forKey: Keys.model) ?? GeminiTTSModel.flash38.rawValue
        self.selectedModel = GeminiTTSModel(rawValue: modelRaw) ?? .flash38

        let voiceName = defaults.string(forKey: Keys.voice) ?? TTSVoice.defaultVoice.name
        let initialVoice = TTSVoice.voice(named: voiceName)
        self.selectedVoice = initialVoice

        let storedRecents = defaults.stringArray(forKey: Keys.recentVoices) ?? []
        self.recentVoiceNames = Self.normalizedRecentVoiceNames(storedRecents, fallbackFirst: initialVoice.name)

        let langCode = defaults.string(forKey: Keys.language) ?? TTSLanguage.auto.code
        self.selectedLanguage = TTSLanguage.language(forCode: langCode)

        self.restoreObserver = NotificationCenter.default.addObserver(
            forName: .sonoraDataDidRestore,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.reloadPreferences()
            }
        }
    }

    deinit {
        if let restoreObserver {
            NotificationCenter.default.removeObserver(restoreObserver)
        }
    }

    func reloadPreferences() {
        let modelRaw = defaults.string(forKey: Keys.model) ?? GeminiTTSModel.flash38.rawValue
        let restoredModel = GeminiTTSModel(rawValue: modelRaw) ?? .flash38
        if selectedModel != restoredModel {
            selectedModel = restoredModel
        }

        let voiceName = defaults.string(forKey: Keys.voice) ?? TTSVoice.defaultVoice.name
        let restoredVoice = TTSVoice.voice(named: voiceName)
        let storedRecents = defaults.stringArray(forKey: Keys.recentVoices) ?? []
        let restoredRecents = Self.normalizedRecentVoiceNames(storedRecents, fallbackFirst: restoredVoice.name)
        if selectedVoice != restoredVoice {
            selectedVoice = restoredVoice
        }
        if recentVoiceNames != restoredRecents {
            recentVoiceNames = restoredRecents
            defaults.set(restoredRecents, forKey: Keys.recentVoices)
        }

        let langCode = defaults.string(forKey: Keys.language) ?? TTSLanguage.auto.code
        let restoredLanguage = TTSLanguage.language(forCode: langCode)
        if selectedLanguage != restoredLanguage {
            selectedLanguage = restoredLanguage
        }
    }

    /// 按最近使用顺序返回首页展示的音色，不足数量时按官方列表顺延补齐
    func recentVoices(limit: Int = 4) -> [TTSVoice] {
        guard limit > 0 else { return [] }
        var result: [TTSVoice] = []
        var seen: Set<String> = []

        for name in recentVoiceNames {
            guard let voice = TTSVoice.allVoices.first(where: { $0.name.caseInsensitiveCompare(name) == .orderedSame }),
                  seen.insert(voice.name).inserted else { continue }
            result.append(voice)
            if result.count == limit { return result }
        }

        for voice in TTSVoice.allVoices where seen.insert(voice.name).inserted {
            result.append(voice)
            if result.count == limit { break }
        }
        return result
    }

    func recordRecentVoice(_ voice: TTSVoice) {
        var updated = recentVoiceNames.filter { $0.caseInsensitiveCompare(voice.name) != .orderedSame }
        updated.insert(voice.name, at: 0)
        if updated.count > TTSVoice.allVoices.count {
            updated = Array(updated.prefix(TTSVoice.allVoices.count))
        }
        guard updated != recentVoiceNames else { return }
        recentVoiceNames = updated
        defaults.set(updated, forKey: Keys.recentVoices)
    }

    private static func normalizedRecentVoiceNames(_ raw: [String], fallbackFirst: String) -> [String] {
        var result: [String] = []
        var seen: Set<String> = []
        for name in raw {
            guard let voice = TTSVoice.allVoices.first(where: { $0.name.caseInsensitiveCompare(name) == .orderedSame }),
                  seen.insert(voice.name).inserted else { continue }
            result.append(voice.name)
        }
        if result.isEmpty {
            result.append(fallbackFirst)
        }
        return result
    }

    var trimmedCharacterCount: Int {
        inputText.trimmingCharacters(in: .whitespacesAndNewlines).count
    }

    var estimatedChunkCount: Int {
        let count = trimmedCharacterCount
        guard count > selectedModel.recommendedChunkLimit else { return count == 0 ? 0 : 1 }
        return TextChunker.split(inputText, maxCharacters: selectedModel.recommendedChunkLimit).count
    }

    var effectiveLanguageLabel: String {
        if selectedLanguage.isAuto {
            if let detected = detectedLanguageName {
                return "自动 · \(detected)"
            }
            return "自动识别"
        }
        return selectedLanguage.displayName
    }

    func updateDetectedLanguage() {
        let sample = String(inputText.drop(while: \.isWhitespace).prefix(400))
        guard sample != languageSample else { return }
        languageSample = sample
        detectedLanguageName = TTSLanguage.detectDisplayName(for: sample)
    }

    func insertInlineTag(_ tag: String) {
        if inputText.isEmpty {
            inputText = tag + " "
        } else if inputText.hasSuffix(" ") || inputText.hasSuffix("\n") {
            inputText += tag + " "
        } else {
            inputText += " " + tag + " "
        }
    }

    /// 切换语气样板：已包含则移除，未包含则填入或以顿号叠加
    func toggleStylePreset(_ preset: StylePreset) {
        let target = preset.instruction.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !target.isEmpty else { return }

        let current = styleInstruction.trimmingCharacters(in: .whitespacesAndNewlines)
        if current.isEmpty {
            styleInstruction = target
            return
        }

        if let range = presetRange(target, in: current) {
            let left = current[..<range.lowerBound].trimmingCharacters(in: Self.styleSeparators)
            let right = current[range.upperBound...].trimmingCharacters(in: Self.styleSeparators)
            styleInstruction = [left, right].filter { !$0.isEmpty }.joined(separator: "，")
        } else {
            styleInstruction = "\(current)，\(target)"
        }
    }

    func isStylePresetActive(_ preset: StylePreset) -> Bool {
        let target = preset.instruction.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !target.isEmpty else { return false }
        return presetRange(target, in: styleInstruction) != nil
    }

    private static let styleSeparators = CharacterSet(charactersIn: "，,；;").union(.whitespacesAndNewlines)

    private func presetRange(_ target: String, in text: String) -> Range<String.Index>? {
        var start = text.startIndex
        while let range = text.range(of: target, options: .literal, range: start..<text.endIndex) {
            let left = text[..<range.lowerBound].trimmingCharacters(in: .whitespaces)
            let right = text[range.upperBound...].trimmingCharacters(in: .whitespaces)
            if (left.unicodeScalars.last.map(Self.styleSeparators.contains) ?? true)
                && (right.unicodeScalars.first.map(Self.styleSeparators.contains) ?? true) {
                return range
            }
            start = range.upperBound
        }
        return nil
    }

    func cancelGeneration() {
        generationID = nil
        generationTask?.cancel()
        generationTask = nil
        isGenerating = false
        progressStatusText = ""
    }

    func generate(using appState: AppState) {
        guard !isGenerating else { return }
        let cleaned = inputText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty else {
            appState.showToast("请先输入需要合成的文本", style: .info)
            return
        }

        let keys = appState.apiKeyStore.enabledKeysWithSecrets
        guard !keys.isEmpty else {
            errorMessage = GeminiTTSError.noEnabledKeys.localizedDescription
            appState.showToast("尚未配置可用的 API Key", style: .error)
            return
        }

        errorMessage = nil
        isGenerating = true
        progressStatusText = "准备合成…"
        recordRecentVoice(selectedVoice)

        let request = TTSRequestPayload(
            text: cleaned,
            model: selectedModel,
            voice: selectedVoice,
            language: selectedLanguage,
            styleInstruction: styleInstruction
        )
        let baseURL = appState.customBaseURL
        let langLabel = effectiveLanguageLabel
        let id = UUID()
        generationID = id

        generationTask = Task { [weak self] in
            guard let self else { return }
            defer {
                if self.generationID == id {
                    self.generationID = nil
                    self.generationTask = nil
                    self.isGenerating = false
                    self.progressStatusText = ""
                }
            }
            do {
                let output = try await appState.ttsClient.synthesize(
                    request: request,
                    keys: keys,
                    baseURLString: baseURL,
                    onProgress: { [weak self] status in
                        Task { @MainActor in
                            guard self?.generationID == id else { return }
                            self?.progressStatusText = status
                        }
                    },
                    onKeyAttempt: { keyID, status, errMsg in
                        Task { @MainActor in
                            appState.apiKeyStore.recordResult(id: keyID, status: status, errorMessage: errMsg)
                        }
                    }
                )

                guard !Task.isCancelled else { return }

                let draftID = UUID()
                let tempURL = FileManager.default.temporaryDirectory
                    .appendingPathComponent("draft_\(draftID.uuidString).wav")
                try output.wavData.write(to: tempURL, options: .atomic)

                let draft = SynthesizedDraft(
                    id: draftID,
                    wavData: output.wavData,
                    tempFileURL: tempURL,
                    originalText: cleaned,
                    model: request.model,
                    voice: request.voice,
                    languageDisplayName: langLabel,
                    styleInstruction: request.styleInstruction,
                    durationSeconds: output.durationSeconds,
                    usedKeyLabel: output.usedKeyLabel,
                    chunkCount: output.chunkCount
                )

                if appState.autoSaveToLibrary {
                    do {
                        _ = try self.save(draft, to: appState.libraryStore)
                    } catch {
                        self.latestDraft = draft
                        appState.showToast("语音已生成，自动保存失败，可手动重试", style: .error)
                        return
                    }
                }

                self.latestDraft = draft
                UINotificationFeedbackGenerator().notificationOccurred(.success)
                appState.showToast(
                    appState.autoSaveToLibrary ? "生成完成并已保存到语音库" : "语音生成完成",
                    style: .success
                )
            } catch {
                guard !Task.isCancelled, self.generationID == id else { return }
                self.errorMessage = error.localizedDescription
                UINotificationFeedbackGenerator().notificationOccurred(.error)
            }
        }
    }

    private func save(_ draft: SynthesizedDraft, to store: SpeechLibraryStore) throws -> GeneratedSpeechItem {
        try store.saveNewSpeech(
            id: draft.id, wavData: draft.wavData, originalText: draft.originalText,
            model: draft.model, voice: draft.voice, languageDisplayName: draft.languageDisplayName,
            styleInstruction: draft.styleInstruction, durationSeconds: draft.durationSeconds,
            usedKeyLabel: draft.usedKeyLabel, chunkCount: draft.chunkCount
        )
    }

    func saveLatestDraftToLibrary(using appState: AppState) {
        guard let draft = latestDraft else { return }
        if appState.libraryStore.items.contains(where: { $0.id == draft.id }) {
            appState.showToast("已保存在语音库中", style: .info)
            return
        }
        do {
            let saved = try save(draft, to: appState.libraryStore)
            appState.audioPlayer.didSaveDraft(saved, url: appState.libraryStore.audioURL(for: saved))
            UINotificationFeedbackGenerator().notificationOccurred(.success)
            appState.showToast("已保存到语音库", style: .success)
        } catch {
            appState.showToast("保存失败：\(error.localizedDescription)", style: .error)
        }
    }

    func togglePlayLatestDraft(using appState: AppState) {
        guard let draft = latestDraft else { return }
        if let saved = appState.libraryStore.items.first(where: { $0.id == draft.id }) {
            appState.togglePlayLibraryItem(saved)
        } else {
            appState.stopVoicePreview()
            do {
                try appState.audioPlayer.play(
                    url: draft.tempFileURL,
                    source: .transientDraft(
                        id: draft.id,
                        title: GeneratedSpeechItem.makeDefaultTitle(from: draft.originalText),
                        voiceName: draft.voice.name
                    )
                )
            } catch {
                appState.showToast("播放失败：\(error.localizedDescription)", style: .error)
            }
        }
    }

    func exportLatestDraft(using appState: AppState) {
        guard let draft = latestDraft else { return }
        let saved = appState.libraryStore.items.first(where: { $0.id == draft.id })
        appState.exportAudioFile(wavURL: draft.tempFileURL, title: saved?.title ?? GeneratedSpeechItem.makeDefaultTitle(from: draft.originalText))
    }
}
