import Foundation
import SwiftUI

struct SynthesizedDraft: Identifiable {
    let id: UUID
    let wavData: Data
    let tempFileURL: URL
    let originalText: String
    let model: GeminiTTSModel
    let voiceSelection: VoiceSelection
    let languageDisplayName: String
    let styleInstruction: String
    let durationSeconds: TimeInterval
    let usedKeyLabel: String
    let chunkCount: Int

    var voice: TTSVoice {
        voiceSelection.prebuiltVoice ?? .defaultVoice
    }

    var voiceDisplayName: String {
        voiceSelection.displayName
    }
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
    @Published private(set) var selectedVoiceSelection: VoiceSelection {
        didSet {
            defaults.set(selectedVoiceSelection.storageToken, forKey: Keys.voice)
            recordRecentVoiceToken(selectedVoiceSelection.storageToken)
        }
    }
    /// 向后兼容的官方预构建音色读写入口（写入时自动切换为预构建音色并更新最近列表）
    var selectedVoice: TTSVoice {
        get { selectedVoiceSelection.prebuiltVoice ?? .defaultVoice }
        set { selectVoice(.prebuilt(newValue)) }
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
    private weak var customVoiceStore: CustomVoiceStore?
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

    init(defaults: UserDefaults = .standard, customVoiceStore: CustomVoiceStore? = nil) {
        SonoraDefaultsMigration.migrateIfNeeded(defaults: defaults)
        self.defaults = defaults
        self.customVoiceStore = customVoiceStore
        let modelRaw = defaults.string(forKey: Keys.model) ?? GeminiTTSModel.flash38.rawValue
        let initialModel = GeminiTTSModel(rawValue: modelRaw) ?? .flash38

        let storedVoiceToken = defaults.string(forKey: Keys.voice) ?? TTSVoice.defaultVoice.name
        let initialSelection: VoiceSelection
        if let store = customVoiceStore {
            initialSelection = store.resolveSelection(fromStorageToken: storedVoiceToken)
        } else {
            initialSelection = .prebuilt(TTSVoice.voice(named: storedVoiceToken))
        }
        self.selectedModel = (initialSelection.requiresGemini38 && !initialModel.isGemini38) ? .flash38 : initialModel
        self.selectedVoiceSelection = initialSelection

        let storedRecents = defaults.stringArray(forKey: Keys.recentVoices) ?? []
        self.recentVoiceNames = Self.normalizedRecentVoiceTokens(
            storedRecents,
            fallbackFirst: initialSelection.storageToken,
            customVoices: customVoiceStore?.voices ?? []
        )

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

    func bind(customVoiceStore: CustomVoiceStore) {
        let shouldReload = self.customVoiceStore !== customVoiceStore
        self.customVoiceStore = customVoiceStore
        if shouldReload {
            reloadPreferences()
        } else {
            reconcileCustomVoices(customVoiceStore.voices)
        }
    }

    /// 当定制音色被改名或删除时，同步工作台当前选中态
    func reconcileCustomVoices(_ voices: [CustomVoice]) {
        if case .custom(let current) = selectedVoiceSelection {
            if let updated = voices.first(where: { $0.id == current.id }) {
                if updated != current {
                    selectedVoiceSelection = .custom(updated)
                }
            } else {
                selectedVoiceSelection = .prebuilt(.defaultVoice)
            }
        }
    }

    /// 统一选择音色（内置 Gemini 3.8 模型防呆守卫）
    func selectVoice(_ selection: VoiceSelection, appState: AppState? = nil) {
        selectedVoiceSelection = selection
        if selection.requiresGemini38 && !selectedModel.isGemini38 {
            selectedModel = .flash38
            appState?.showToast("定制音色需使用 Gemini 3.8，已自动切换至 3.8 Flash", style: .info)
        }
    }

    /// 统一选择模型（若从 3.8 切往不支持定制音色的旧模型，自动切回最近官方预构建音色）
    func selectModel(_ model: GeminiTTSModel, appState: AppState? = nil) {
        selectedModel = model
        if !model.isGemini38 && selectedVoiceSelection.requiresGemini38 {
            let fallback = recentVoices(limit: 1).first ?? .defaultVoice
            selectedVoiceSelection = .prebuilt(fallback)
            appState?.showToast("\(model.shortName) 暂不支持定制音色，已切回 \(fallback.name)", style: .info)
        }
    }

    func reloadPreferences() {
        let modelRaw = defaults.string(forKey: Keys.model) ?? GeminiTTSModel.flash38.rawValue
        let restoredModel = GeminiTTSModel(rawValue: modelRaw) ?? .flash38

        let voiceToken = defaults.string(forKey: Keys.voice) ?? TTSVoice.defaultVoice.name
        let restoredSelection: VoiceSelection
        if let store = customVoiceStore {
            restoredSelection = store.resolveSelection(fromStorageToken: voiceToken)
        } else {
            restoredSelection = .prebuilt(TTSVoice.voice(named: voiceToken))
        }

        let effectiveModel = (restoredSelection.requiresGemini38 && !restoredModel.isGemini38) ? .flash38 : restoredModel
        if selectedModel != effectiveModel {
            selectedModel = effectiveModel
        }

        let storedRecents = defaults.stringArray(forKey: Keys.recentVoices) ?? []
        let restoredRecents = Self.normalizedRecentVoiceTokens(
            storedRecents,
            fallbackFirst: restoredSelection.storageToken,
            customVoices: customVoiceStore?.voices ?? []
        )
        if selectedVoiceSelection != restoredSelection {
            selectedVoiceSelection = restoredSelection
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

    /// 按最近使用顺序返回官方预构建音色（保持原有 API 与单元测试兼容）
    func recentVoices(limit: Int = 4) -> [TTSVoice] {
        guard limit > 0 else { return [] }
        var result: [TTSVoice] = []
        var seen: Set<String> = []

        for token in recentVoiceNames {
            guard !token.hasPrefix(VoiceSelection.customStoragePrefix),
                  let voice = TTSVoice.allVoices.first(where: { $0.name.caseInsensitiveCompare(token) == .orderedSame }),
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

    /// 按最近使用顺序返回混合音色列表（定制音色 + 官方预构建音色），不足数量时按官方列表顺延补齐
    func recentVoiceSelections(limit: Int = 4, customVoices: [CustomVoice]) -> [VoiceSelection] {
        guard limit > 0 else { return [] }
        var result: [VoiceSelection] = []
        var seenIDs: Set<String> = []

        for token in recentVoiceNames {
            let resolved: VoiceSelection?
            if token.hasPrefix(VoiceSelection.customStoragePrefix) {
                let idStr = String(token.dropFirst(VoiceSelection.customStoragePrefix.count))
                if let uuid = UUID(uuidString: idStr),
                   let custom = customVoices.first(where: { $0.id == uuid }) {
                    resolved = .custom(custom)
                } else {
                    resolved = nil
                }
            } else if let prebuilt = TTSVoice.allVoices.first(where: { $0.name.caseInsensitiveCompare(token) == .orderedSame }) {
                resolved = .prebuilt(prebuilt)
            } else {
                resolved = nil
            }
            if let resolved, seenIDs.insert(resolved.id).inserted {
                result.append(resolved)
                if result.count == limit { return result }
            }
        }

        for voice in TTSVoice.allVoices {
            let selection = VoiceSelection.prebuilt(voice)
            if seenIDs.insert(selection.id).inserted {
                result.append(selection)
                if result.count == limit { break }
            }
        }
        return result
    }

    func recordRecentVoice(_ voice: TTSVoice) {
        recordRecentVoiceToken(voice.name)
    }

    func recordRecentVoiceToken(_ token: String) {
        var updated = recentVoiceNames.filter { $0.caseInsensitiveCompare(token) != .orderedSame }
        updated.insert(token, at: 0)
        let maxCount = TTSVoice.allVoices.count + 20
        if updated.count > maxCount {
            updated = Array(updated.prefix(maxCount))
        }
        guard updated != recentVoiceNames else { return }
        recentVoiceNames = updated
        defaults.set(updated, forKey: Keys.recentVoices)
    }

    private static func normalizedRecentVoiceTokens(
        _ raw: [String],
        fallbackFirst: String,
        customVoices: [CustomVoice]
    ) -> [String] {
        var result: [String] = []
        var seen: Set<String> = []
        let customIDs = Set(customVoices.map(\.id))

        for token in raw {
            if token.hasPrefix(VoiceSelection.customStoragePrefix) {
                let idStr = String(token.dropFirst(VoiceSelection.customStoragePrefix.count))
                guard let uuid = UUID(uuidString: idStr),
                      (customVoices.isEmpty || customIDs.contains(uuid)) else { continue }
                let canonical = "\(VoiceSelection.customStoragePrefix)\(uuid.uuidString)"
                if seen.insert(canonical).inserted {
                    result.append(canonical)
                }
            } else if let voice = TTSVoice.allVoices.first(where: { $0.name.caseInsensitiveCompare(token) == .orderedSame }),
                      seen.insert(voice.name).inserted {
                result.append(voice.name)
            }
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
        if selectedVoiceSelection.requiresGemini38 && !selectedModel.isGemini38 {
            selectedModel = .flash38
        }
        recordRecentVoiceToken(selectedVoiceSelection.storageToken)
        let activeVoiceSelection = selectedVoiceSelection
        if case .custom(let custom) = activeVoiceSelection {
            appState.customVoiceStore.markUsed(id: custom.id)
        }

        let request = TTSRequestPayload(
            text: cleaned,
            model: selectedModel,
            voiceSelection: activeVoiceSelection,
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
                    voiceSelection: activeVoiceSelection,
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
            model: draft.model, voiceName: draft.voiceDisplayName, languageDisplayName: draft.languageDisplayName,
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
                        voiceName: draft.voiceDisplayName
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
