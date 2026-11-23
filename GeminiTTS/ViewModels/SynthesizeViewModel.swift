import Foundation
import SwiftUI

struct SynthesizedDraft: Identifiable, Equatable {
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
    var savedItem: GeneratedSpeechItem?

    static func == (lhs: SynthesizedDraft, rhs: SynthesizedDraft) -> Bool {
        lhs.id == rhs.id && lhs.savedItem?.id == rhs.savedItem?.id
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
        didSet { UserDefaults.standard.set(selectedModel.rawValue, forKey: Keys.model) }
    }
    @Published var selectedVoice: TTSVoice {
        didSet { UserDefaults.standard.set(selectedVoice.name, forKey: Keys.voice) }
    }
    @Published var selectedLanguage: TTSLanguage {
        didSet { UserDefaults.standard.set(selectedLanguage.code, forKey: Keys.language) }
    }
    @Published var styleInstruction: String = ""
    @Published var detectedLanguageName: String?

    @Published var isGenerating: Bool = false
    @Published var progressStatusText: String = ""
    @Published var errorMessage: String?
    @Published var latestDraft: SynthesizedDraft?

    private var generationTask: Task<Void, Never>?

    private enum Keys {
        static let model = "gemini_tts_selected_model"
        static let voice = "gemini_tts_selected_voice"
        static let language = "gemini_tts_selected_language"
    }

    init() {
        let modelRaw = UserDefaults.standard.string(forKey: Keys.model) ?? GeminiTTSModel.flash38.rawValue
        self.selectedModel = GeminiTTSModel(rawValue: modelRaw) ?? .flash38

        let voiceName = UserDefaults.standard.string(forKey: Keys.voice) ?? TTSVoice.defaultVoice.name
        self.selectedVoice = TTSVoice.voice(named: voiceName)

        let langCode = UserDefaults.standard.string(forKey: Keys.language) ?? TTSLanguage.auto.code
        self.selectedLanguage = TTSLanguage.language(forCode: langCode)
    }

    var trimmedCharacterCount: Int {
        inputText.trimmingCharacters(in: .whitespacesAndNewlines).count
    }

    var estimatedChunkCount: Int {
        guard trimmedCharacterCount > 0 else { return 0 }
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
        detectedLanguageName = TTSLanguage.detectDisplayName(for: inputText)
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

        // 拆分为按中文顿号/逗号/英文逗号分隔的片段以便精准开关
        let separators = CharacterSet(charactersIn: "，,；;")
        var segments = current
            .components(separatedBy: separators)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }

        if let exactIndex = segments.firstIndex(of: target) {
            segments.remove(at: exactIndex)
            styleInstruction = segments.joined(separator: "，")
        } else if current == target {
            styleInstruction = ""
        } else if current.contains(target) {
            let cleaned = current
                .replacingOccurrences(of: "，\(target)", with: "")
                .replacingOccurrences(of: "\(target)，", with: "")
                .replacingOccurrences(of: target, with: "")
                .trimmingCharacters(in: CharacterSet(charactersIn: " ，,；;"))
            styleInstruction = cleaned
        } else {
            styleInstruction = "\(current)，\(target)"
        }
    }

    func isStylePresetActive(_ preset: StylePreset) -> Bool {
        let target = preset.instruction.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !target.isEmpty else { return false }
        return styleInstruction.contains(target)
    }

    func cancelGeneration() {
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

        let request = TTSRequestPayload(
            text: cleaned,
            model: selectedModel,
            voice: selectedVoice,
            language: selectedLanguage,
            styleInstruction: styleInstruction
        )
        let baseURL = appState.customBaseURL
        let langLabel = effectiveLanguageLabel

        generationTask = Task { [weak self] in
            guard let self else { return }
            do {
                let output = try await appState.ttsClient.synthesize(
                    request: request,
                    keys: keys,
                    baseURLString: baseURL,
                    onProgress: { [weak self] status in
                        Task { @MainActor in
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

                var draft = SynthesizedDraft(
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
                    chunkCount: output.chunkCount,
                    savedItem: nil
                )

                if appState.autoSaveToLibrary {
                    let saved = try appState.libraryStore.saveNewSpeech(
                        wavData: output.wavData,
                        originalText: cleaned,
                        model: request.model,
                        voice: request.voice,
                        languageDisplayName: langLabel,
                        styleInstruction: request.styleInstruction,
                        durationSeconds: output.durationSeconds,
                        usedKeyLabel: output.usedKeyLabel,
                        chunkCount: output.chunkCount
                    )
                    draft.savedItem = saved
                }

                self.latestDraft = draft
                self.isGenerating = false
                self.progressStatusText = ""
                UINotificationFeedbackGenerator().notificationOccurred(.success)
                appState.showToast(
                    appState.autoSaveToLibrary ? "生成完成并已保存到语音库" : "语音生成完成",
                    style: .success
                )
            } catch GeminiTTSError.cancelled {
                self.isGenerating = false
                self.progressStatusText = ""
            } catch {
                self.isGenerating = false
                self.progressStatusText = ""
                self.errorMessage = error.localizedDescription
                UINotificationFeedbackGenerator().notificationOccurred(.error)
            }
        }
    }

    func saveLatestDraftToLibrary(using appState: AppState) {
        guard var draft = latestDraft else { return }
        if draft.savedItem != nil {
            appState.showToast("已保存在语音库中", style: .info)
            return
        }
        do {
            let saved = try appState.libraryStore.saveNewSpeech(
                wavData: draft.wavData,
                originalText: draft.originalText,
                model: draft.model,
                voice: draft.voice,
                languageDisplayName: draft.languageDisplayName,
                styleInstruction: draft.styleInstruction,
                durationSeconds: draft.durationSeconds,
                usedKeyLabel: draft.usedKeyLabel,
                chunkCount: draft.chunkCount
            )
            draft.savedItem = saved
            latestDraft = draft
            UINotificationFeedbackGenerator().notificationOccurred(.success)
            appState.showToast("已保存到语音库", style: .success)
        } catch {
            appState.showToast("保存失败：\(error.localizedDescription)", style: .error)
        }
    }

    func togglePlayLatestDraft(using appState: AppState) {
        guard let draft = latestDraft else { return }
        if let saved = draft.savedItem {
            appState.togglePlayLibraryItem(saved)
        } else {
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
        let sourceURL = draft.savedItem.map { appState.libraryStore.audioURL(for: $0) } ?? draft.tempFileURL
        let title = draft.savedItem?.title ?? GeneratedSpeechItem.makeDefaultTitle(from: draft.originalText)
        appState.exportAudioFile(wavURL: sourceURL, title: title)
    }
}
