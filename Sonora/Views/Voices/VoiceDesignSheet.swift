import SwiftUI
import UIKit

/// 音色设计弹窗（POST /v1beta/voices，type = "prompted"）
struct VoiceDesignSheet: View {
    @EnvironmentObject private var appState: AppState
    @EnvironmentObject private var apiKeyStore: APIKeyStore
    @EnvironmentObject private var customVoiceStore: CustomVoiceStore
    @EnvironmentObject private var audioPlayer: AudioPlayerManager
    @Environment(\.dismiss) private var dismiss
    @Environment(\.appTheme) private var theme
    @Environment(\.colorScheme) private var scheme

    @State private var promptText: String = ""
    @State private var sampleScript: String = ""
    @State private var voiceName: String = ""
    @State private var genderHint: CustomVoiceGenderHint = .unspecified
    @State private var languageCode: String = ""

    @State private var isGenerating: Bool = false
    @State private var statusText: String = ""
    @State private var errorMessage: String?
    @State private var draftResult: GeneratedVoiceDraft?
    @State private var didSaveDraft: Bool = false

    private static let languageChoices: [(code: String, label: String)] = [
        ("", "自动"),
        ("zh-CN", "中文"),
        ("en-US", "美式英语"),
        ("en-GB", "英式英语"),
        ("ja-JP", "日语"),
        ("ko-KR", "韩语"),
    ]

    private struct GeneratedVoiceDraft {
        let remote: RemoteVoiceResource
        let auditionWAV: Data?
        let auditionDuration: TimeInterval
        let sampleScriptUsed: String?
        let previewKey: String
    }

    var body: some View {
        let palette = theme.palette

        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: DS.Space.md) {
                    if !apiKeyStore.hasEnabledKey {
                        missingKeyCard
                    }

                    promptCard
                    attributesCard
                    sampleScriptCard

                    if let errorMessage {
                        DSCard(padding: DS.Space.md) {
                            HStack(alignment: .top, spacing: DS.Space.sm) {
                                Image(systemName: "exclamationmark.triangle.fill")
                                    .foregroundStyle(palette.danger)
                                Text(errorMessage)
                                    .font(.caption)
                                    .foregroundStyle(palette.textPrimary)
                                    .textSelection(.enabled)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }

                    if let draft = draftResult {
                        previewAndSaveCard(draft)
                    }
                }
                .padding(.horizontal, DS.Space.lg)
                .padding(.top, DS.Space.md)
                .padding(.bottom, DS.Space.xl)
            }
            .scrollDismissesKeyboard(.interactively)
            .background { StudioAmbientBackground() }
            .navigationTitle("音色设计")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("关闭") { dismiss() }
                }
            }
            .safeAreaInset(edge: .bottom, spacing: 0) {
                bottomActionBar
            }
            .onDisappear {
                appState.stopVoicePreview()
                cleanupUnsavedDraftIfNeeded()
            }
        }
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
    }

    private var missingKeyCard: some View {
        let palette = theme.palette
        return DSCard(padding: DS.Space.md) {
            HStack(spacing: DS.Space.sm) {
                Image(systemName: "key.fill")
                    .foregroundStyle(palette.warning)
                Text("尚未配置可用 API Key，请先在「设置」中启用至少一个 Gemini API Key。")
                    .font(.caption)
                    .foregroundStyle(palette.textSecondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var promptCard: some View {
        let palette = theme.palette
        let warm = theme.usesWarmPaperStyle
        return DSCard {
            VStack(alignment: .leading, spacing: DS.Space.sm) {
                StudioPanelTitle(title: "声线描述", symbol: CustomVoiceSourceKind.designed.symbolName)

                TextField(
                    "描述年龄、音色质感、口音与语速，例如：35岁温暖低沉的电台男声，略带沙哑与从容气声，适合深夜播客旁白",
                    text: $promptText,
                    axis: .vertical
                )
                .lineLimit(3...6)
                .font(.subheadline)
                .padding(DS.Space.md)
                .background(palette.surfaceSecondary, in: RoundedRectangle(cornerRadius: DS.Radius.sm, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: DS.Radius.sm, style: .continuous)
                        .strokeBorder(palette.hairline, lineWidth: palette.cardBorderWidth)
                }

                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: DS.Space.xs) {
                        ForEach(VoicePromptChip.designChips) { chip in
                            let active = promptText.contains(chip.fragment)
                            Button {
                                UIImpactFeedbackGenerator(style: .light).impactOccurred()
                                togglePromptFragment(chip.fragment)
                            } label: {
                                Text(chip.label)
                                    .font(.caption.weight(active ? .semibold : .regular))
                                    .foregroundStyle(active ? (warm ? palette.brandPrimary : palette.accent) : palette.textSecondary)
                                    .padding(.horizontal, DS.Space.md)
                                    .frame(minHeight: 34)
                                    .background(
                                        active
                                            ? (warm ? palette.brandBadgeBackground : palette.accentSurface)
                                            : palette.surfaceSecondary,
                                        in: Capsule()
                                    )
                                    .overlay {
                                        Capsule().strokeBorder(
                                            active ? (warm ? palette.brandPrimary : palette.accent) : palette.hairline,
                                            lineWidth: palette.cardBorderWidth
                                        )
                                    }
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
        }
    }

    private var attributesCard: some View {
        let palette = theme.palette
        return DSCard(padding: DS.Space.md) {
            VStack(alignment: .leading, spacing: DS.Space.sm) {
                HStack {
                    Text("性别偏向")
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(palette.textPrimary)
                    Spacer()
                    Picker("性别偏向", selection: $genderHint) {
                        ForEach(CustomVoiceGenderHint.allCases) { item in
                            Text(item.displayName).tag(item)
                        }
                    }
                    .pickerStyle(.segmented)
                    .frame(maxWidth: 230)
                }

                DSHairlineDivider()

                HStack {
                    Text("默认口音语言")
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(palette.textPrimary)
                    Spacer()
                    Picker("默认口音语言", selection: $languageCode) {
                        ForEach(Self.languageChoices, id: \.code) { choice in
                            Text(choice.label).tag(choice.code)
                        }
                    }
                    .pickerStyle(.menu)
                }
            }
        }
    }

    private var sampleScriptCard: some View {
        let palette = theme.palette
        let workspaceText = appState.currentWorkspaceText.trimmingCharacters(in: .whitespacesAndNewlines)

        return DSCard(padding: DS.Space.md) {
            VStack(alignment: .leading, spacing: DS.Space.sm) {
                HStack {
                    Text("试听台词（可选）")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(palette.textPrimary)
                    Spacer()
                    if !workspaceText.isEmpty {
                        Button {
                            sampleScript = String(workspaceText.prefix(140))
                        } label: {
                            Label("引用当前文稿", systemImage: "text.quote")
                                .font(.caption.weight(.medium))
                                .frame(minHeight: 32)
                        }
                    }
                }

                TextField("留空时直接试听官方生成的预览样例；填写后将用新音色朗读此句", text: $sampleScript, axis: .vertical)
                    .lineLimit(2...4)
                    .font(.subheadline)
                    .padding(DS.Space.md)
                    .background(palette.surfaceSecondary, in: RoundedRectangle(cornerRadius: DS.Radius.sm, style: .continuous))
                    .overlay {
                        RoundedRectangle(cornerRadius: DS.Radius.sm, style: .continuous)
                            .strokeBorder(palette.hairline, lineWidth: palette.cardBorderWidth)
                    }
            }
        }
    }

    private func previewAndSaveCard(_ draft: GeneratedVoiceDraft) -> some View {
        let palette = theme.palette
        let warm = theme.usesWarmPaperStyle
        let playing = audioPlayer.isPlayingPreviewAudio(draft.previewKey)

        return DSCard {
            VStack(alignment: .leading, spacing: DS.Space.md) {
                HStack(spacing: DS.Space.md) {
                    VoiceArtwork(voiceName: voiceName.isEmpty ? "新音色" : voiceName, sourceKind: .designed)
                        .frame(width: 44, height: 44)

                    VStack(alignment: .leading, spacing: 2) {
                        Text("试听新声线")
                            .font(.headline)
                            .foregroundStyle(palette.textPrimary)
                            .lineLimit(1)
                        HStack(spacing: 4) {
                            Text(draft.remote.id)
                                .lineLimit(1)
                                .truncationMode(.middle)
                            Text("·")
                            Text(GeneratedSpeechItem.formatTime(draft.auditionDuration))
                                .monospacedDigit()
                                .fixedSize(horizontal: true, vertical: false)
                        }
                        .font(.system(.caption, design: .monospaced))
                        .foregroundStyle(palette.textSecondary)
                    }
                    .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)

                    if let wav = draft.auditionWAV {
                        Button {
                            appState.toggleTransientSamplePreview(
                                key: draft.previewKey,
                                wavData: wav,
                                title: voiceName.isEmpty ? "设计音色预览" : voiceName
                            )
                        } label: {
                            HStack(spacing: 6) {
                                Image(systemName: playing ? "stop.fill" : "play.fill")
                                    .font(.caption.weight(.semibold))
                                    .frame(width: 12)
                                Text(playing ? "停止" : "试听")
                                    .font(.subheadline.weight(.medium))
                            }
                            .foregroundStyle(warm ? palette.brandForeground : .white)
                            .padding(.horizontal, DS.Space.md)
                            .frame(minWidth: 84, minHeight: DS.Touch.minTarget)
                            .background(warm ? palette.brandFill : palette.accentFill, in: Capsule())
                        }
                        .fixedSize(horizontal: true, vertical: false)
                        .buttonStyle(DSButtonStyle())
                    }
                }

                DSHairlineDivider()

                VStack(alignment: .leading, spacing: DS.Space.xs) {
                    Text("音色名称")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(palette.textSecondary)
                    TextField("给这个定制音色起个名字", text: $voiceName)
                        .textFieldStyle(.roundedBorder)
                }

                HStack(spacing: DS.Space.sm) {
                    Button {
                        saveDraft(draft, openWorkspaceAfter: false)
                    } label: {
                        Text("保存音色")
                            .font(.subheadline.weight(.semibold))
                            .frame(maxWidth: .infinity, minHeight: DS.Touch.minTarget)
                    }
                    .buttonStyle(.bordered)

                    Button {
                        saveDraft(draft, openWorkspaceAfter: true)
                    } label: {
                        Text("保存并去朗读")
                            .font(.subheadline.weight(.semibold))
                            .frame(maxWidth: .infinity, minHeight: DS.Touch.minTarget)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(palette.accent)
                }
            }
        }
    }

    private var bottomActionBar: some View {
        let canGenerate = apiKeyStore.hasEnabledKey
            && !promptText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty

        return VStack(spacing: DS.Space.xs) {
            DSPrimaryButton(
                title: draftResult == nil ? "生成音色预览" : "重新生成音色",
                systemImage: CustomVoiceSourceKind.designed.symbolName,
                isLoading: isGenerating,
                loadingText: statusText.isEmpty ? "正在生成音色…" : statusText,
                isDisabled: !canGenerate
            ) {
                generateVoice()
            }
        }
        .padding(.horizontal, DS.Space.lg)
        .padding(.vertical, DS.Space.sm)
        .background(theme.palette.background)
        .overlay(alignment: .top) { DSHairlineDivider() }
    }

    // MARK: - Actions

    private func togglePromptFragment(_ fragment: String) {
        let current = promptText.trimmingCharacters(in: .whitespacesAndNewlines)
        if current.isEmpty {
            promptText = fragment
            return
        }
        if let range = current.range(of: fragment) {
            let separators = CharacterSet(charactersIn: "，,；;。").union(.whitespacesAndNewlines)
            let left = current[..<range.lowerBound].trimmingCharacters(in: separators)
            let right = current[range.upperBound...].trimmingCharacters(in: separators)
            promptText = [left, right].filter { !$0.isEmpty }.joined(separator: "，")
        } else {
            promptText = "\(current)，\(fragment)"
        }
    }

    private func generateVoice() {
        let prompt = promptText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !prompt.isEmpty else { return }
        let keys = apiKeyStore.enabledKeysWithSecrets
        guard !keys.isEmpty else {
            errorMessage = GeminiTTSError.noEnabledKeys.localizedDescription
            return
        }

        let previousDraft = draftResult
        let customScript = sampleScript.trimmingCharacters(in: .whitespacesAndNewlines)
        let suggestedName = voiceName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? Self.suggestedName(from: prompt)
            : voiceName.trimmingCharacters(in: .whitespacesAndNewlines)

        appState.stopVoicePreview()
        errorMessage = nil
        isGenerating = true
        statusText = "正在设计音色…"

        let baseURL = appState.customBaseURL
        let request = VoiceDesignRequest(
            prompt: prompt,
            displayName: suggestedName,
            gender: genderHint,
            languageCode: languageCode.isEmpty ? nil : languageCode
        )

        Task {
            defer {
                isGenerating = false
                statusText = ""
            }
            do {
                let remote = try await appState.ttsClient.createDesignedVoice(
                    request: request,
                    keys: keys,
                    baseURLString: baseURL,
                    onKeyAttempt: { keyID, status, errMsg in
                        Task { @MainActor in
                            apiKeyStore.recordResult(id: keyID, status: status, errorMessage: errMsg)
                        }
                    }
                )

                // 若重新生成，静默清理上一个未保存的云端草稿，避免浪费 200 配额
                if let previousDraft, !didSaveDraft {
                    Task.detached {
                        try? await appState.ttsClient.deleteVoice(
                            voiceID: previousDraft.remote.id,
                            keys: keys,
                            preferredKeyID: previousDraft.remote.usedKeyID,
                            baseURLString: baseURL
                        )
                    }
                }

                var auditionWAV = remote.sampleAudioWAV
                var auditionDuration: TimeInterval = 0
                if !customScript.isEmpty {
                    statusText = "正在合成试听台词…"
                    let synthRequest = TTSRequestPayload(
                        text: customScript,
                        model: .flash38,
                        voiceIdentifier: remote.id,
                        voiceDisplayName: suggestedName,
                        preferredKeyID: remote.usedKeyID,
                        language: .auto,
                        styleInstruction: ""
                    )
                    if let output = try? await appState.ttsClient.synthesize(
                        request: synthRequest,
                        keys: keys,
                        baseURLString: baseURL,
                        onProgress: { _ in },
                        onKeyAttempt: { _, _, _ in }
                    ) {
                        auditionWAV = output.wavData
                        auditionDuration = output.durationSeconds
                    }
                }

                if auditionDuration == 0, let wav = auditionWAV {
                    auditionDuration = AudioCodec.extractPCM(from: wav, mimeType: "audio/wav").durationSeconds
                }

                let previewKey = "design_\(remote.id)"
                didSaveDraft = false
                if voiceName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    voiceName = remote.displayName ?? suggestedName
                }
                draftResult = GeneratedVoiceDraft(
                    remote: remote,
                    auditionWAV: auditionWAV,
                    auditionDuration: auditionDuration,
                    sampleScriptUsed: customScript.isEmpty ? nil : customScript,
                    previewKey: previewKey
                )
                UINotificationFeedbackGenerator().notificationOccurred(.success)

                if let wav = auditionWAV {
                    appState.toggleTransientSamplePreview(key: previewKey, wavData: wav, title: voiceName)
                }
            } catch {
                errorMessage = error.localizedDescription
                UINotificationFeedbackGenerator().notificationOccurred(.error)
            }
        }
    }

    private func saveDraft(_ draft: GeneratedVoiceDraft, openWorkspaceAfter: Bool) {
        let finalName = voiceName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? Self.suggestedName(from: promptText)
            : voiceName.trimmingCharacters(in: .whitespacesAndNewlines)

        do {
            let saved = try customVoiceStore.addVoice(
                remoteVoiceID: draft.remote.id,
                displayName: finalName,
                sourceKind: .designed,
                prompt: promptText,
                baseVoiceID: nil,
                baseVoiceDisplayName: nil,
                genderHint: genderHint.apiValue ?? draft.remote.gender,
                languageCode: languageCode.isEmpty ? draft.remote.languageCode : languageCode,
                modelID: draft.remote.model ?? GeminiTTSModel.flash38.rawValue,
                sampleAudioData: draft.auditionWAV,
                sampleScript: draft.sampleScriptUsed,
                boundKeyID: draft.remote.usedKeyID,
                boundKeyLabel: draft.remote.usedKeyLabel,
                expireTime: draft.remote.expireTime
            )
            didSaveDraft = true
            appState.stopVoicePreview()
            UINotificationFeedbackGenerator().notificationOccurred(.success)
            dismiss()
            if openWorkspaceAfter {
                appState.applyVoiceToWorkspace(.custom(saved))
                appState.showToast("已保存「\(saved.displayName)」并应用到工作台", style: .success)
            } else {
                appState.showToast("已保存定制音色「\(saved.displayName)」", style: .success)
            }
        } catch {
            errorMessage = "保存失败：\(error.localizedDescription)"
        }
    }

    private func cleanupUnsavedDraftIfNeeded() {
        guard let draft = draftResult, !didSaveDraft else { return }
        let keys = apiKeyStore.enabledKeysWithSecrets
        guard !keys.isEmpty else { return }
        let baseURL = appState.customBaseURL
        let client = appState.ttsClient
        Task.detached {
            try? await client.deleteVoice(
                voiceID: draft.remote.id,
                keys: keys,
                preferredKeyID: draft.remote.usedKeyID,
                baseURLString: baseURL
            )
        }
    }

    private static func suggestedName(from prompt: String) -> String {
        let cleaned = prompt
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .components(separatedBy: CharacterSet(charactersIn: "，,。！？\n"))
            .first(where: { !$0.trimmingCharacters(in: .whitespaces).isEmpty }) ?? "定制音色"
        return String(cleaned.prefix(10))
    }
}
