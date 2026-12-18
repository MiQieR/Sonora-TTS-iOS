import SwiftUI
import UIKit

/// 音色混音弹窗（POST /v1beta/voices，type = "prompted" + prompted.base_voice，内置新声/原声 A/B 实时对比）
struct VoiceRemixSheet: View {
    @EnvironmentObject private var appState: AppState
    @EnvironmentObject private var apiKeyStore: APIKeyStore
    @EnvironmentObject private var customVoiceStore: CustomVoiceStore
    @EnvironmentObject private var audioPlayer: AudioPlayerManager
    @Environment(\.dismiss) private var dismiss
    @Environment(\.appTheme) private var theme

    @State private var baseSelection: VoiceSelection
    @State private var remixPrompt: String = ""
    @State private var sampleScript: String = ""
    @State private var voiceName: String = ""
    @State private var showBasePicker: Bool = false

    @State private var isGenerating: Bool = false
    @State private var statusText: String = ""
    @State private var errorMessage: String?
    @State private var draftResult: GeneratedRemixDraft?
    @State private var abSelection: ABComparisonChannel = .remixed
    @State private var didSaveDraft: Bool = false

    private enum ABComparisonChannel: String, CaseIterable, Identifiable {
        case remixed
        case original

        var id: String { rawValue }
    }

    private struct GeneratedRemixDraft {
        let remote: RemoteVoiceResource
        let auditionWAV: Data?
        let auditionDuration: TimeInterval
        let sampleScriptUsed: String?
        let previewKey: String
    }

    init(initialBase: VoiceSelection = .prebuilt(.defaultVoice)) {
        _baseSelection = State(initialValue: initialBase)
    }

    var body: some View {
        let palette = theme.palette

        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: DS.Space.md) {
                    if !apiKeyStore.hasEnabledKey {
                        missingKeyCard
                    }

                    baseVoiceCard
                    remixPromptCard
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
                        abComparisonAndSaveCard(draft)
                    }
                }
                .padding(.horizontal, DS.Space.lg)
                .padding(.top, DS.Space.md)
                .padding(.bottom, DS.Space.xl)
            }
            .scrollDismissesKeyboard(.interactively)
            .background { StudioAmbientBackground() }
            .navigationTitle("音色混音")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("关闭") { dismiss() }
                }
            }
            .safeAreaInset(edge: .bottom, spacing: 0) {
                bottomActionBar
            }
            .sheet(isPresented: $showBasePicker) {
                RemixBaseVoicePickerSheet(selectedBase: $baseSelection)
                    .tint(palette.accent)
                    .environment(\.appTheme, appState.appTheme)
                    .preferredColorScheme(appState.appearanceMode.colorScheme)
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

    private var baseVoiceCard: some View {
        let palette = theme.palette
        return DSCard {
            VStack(alignment: .leading, spacing: DS.Space.sm) {
                HStack {
                    StudioPanelTitle(title: "基底音色", symbol: "person.wave.2")
                    Spacer()
                    Button("更换基底") {
                        appState.stopVoicePreview()
                        showBasePicker = true
                    }
                    .font(.subheadline.weight(.medium))
                    .frame(minHeight: DS.Touch.minTarget)
                }

                HStack(spacing: DS.Space.md) {
                    VoiceArtwork(
                        voiceName: baseSelection.displayName,
                        sourceKind: baseSelection.sourceKind,
                        customIconSymbol: baseSelection.customIconSymbol,
                        customIconPaletteIndex: baseSelection.customIconPaletteIndex
                    )
                    .frame(width: 44, height: 44)

                    VStack(alignment: .leading, spacing: 2) {
                        Text(baseSelection.displayName)
                            .font(.headline)
                            .foregroundStyle(palette.textPrimary)
                        Text(baseSelection.shortMetaLine)
                            .font(.caption)
                            .foregroundStyle(palette.textSecondary)
                            .lineLimit(1)
                    }

                    Spacer(minLength: 0)

                    VoiceSelectionPreviewButton(selection: baseSelection, showsTitle: true)
                }
                .padding(DS.Space.sm)
                .background(palette.surfaceSecondary, in: RoundedRectangle(cornerRadius: DS.Radius.md, style: .continuous))
            }
        }
    }

    private var remixPromptCard: some View {
        let palette = theme.palette
        let warm = theme.usesWarmPaperStyle

        return DSCard {
            VStack(alignment: .leading, spacing: DS.Space.sm) {
                StudioPanelTitle(title: "微调指令", symbol: CustomVoiceSourceKind.remixed.symbolName)

                TextField(
                    "描述相对于「\(baseSelection.displayName)」的变化，例如：音调更低沉稳重，语速放慢，带有温暖的深夜叙事感",
                    text: $remixPrompt,
                    axis: .vertical
                )
                .lineLimit(3...5)
                .font(.subheadline)
                .padding(DS.Space.md)
                .background(palette.surfaceSecondary, in: RoundedRectangle(cornerRadius: DS.Radius.sm, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: DS.Radius.sm, style: .continuous)
                        .strokeBorder(palette.hairline, lineWidth: palette.cardBorderWidth)
                }

                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: DS.Space.xs) {
                        ForEach(VoicePromptChip.remixChips) { chip in
                            let active = remixPrompt.contains(chip.fragment)
                            Button {
                                UIImpactFeedbackGenerator(style: .light).impactOccurred()
                                toggleRemixFragment(chip.fragment)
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

                TextField("留空直接对比官方返回的预览样例；填写后用混音新声朗读此句", text: $sampleScript, axis: .vertical)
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

    private func abComparisonAndSaveCard(_ draft: GeneratedRemixDraft) -> some View {
        let palette = theme.palette
        let warm = theme.usesWarmPaperStyle
        let isPlayingActiveChannel: Bool = {
            switch abSelection {
            case .remixed:
                return audioPlayer.isPlayingPreviewAudio(draft.previewKey)
            case .original:
                switch baseSelection {
                case .prebuilt(let voice):
                    return audioPlayer.isPlayingVoiceSample(voice.name)
                case .custom(let custom):
                    return audioPlayer.isPlayingCustomVoiceSample(custom.id)
                }
            }
        }()

        return DSCard {
            VStack(alignment: .leading, spacing: DS.Space.md) {
                HStack {
                    Label("A/B 实时对比", systemImage: "arrow.left.arrow.right")
                        .font(.headline)
                        .foregroundStyle(palette.textPrimary)
                    Spacer()
                    Text(GeneratedSpeechItem.formatTime(draft.auditionDuration))
                        .font(.system(.caption, design: .monospaced))
                        .foregroundStyle(palette.textSecondary)
                }

                Picker("对比声道", selection: $abSelection) {
                    Text("混音新声").tag(ABComparisonChannel.remixed)
                    Text("原声 · \(baseSelection.displayName)").tag(ABComparisonChannel.original)
                }
                .pickerStyle(.segmented)
                .onChange(of: abSelection) { _, newValue in
                    playABChannel(newValue, draft: draft)
                }

                HStack(spacing: DS.Space.md) {
                    VoiceArtwork(
                        voiceName: abSelection == .remixed ? (voiceName.isEmpty ? baseSelection.displayName : voiceName) : baseSelection.displayName,
                        sourceKind: abSelection == .remixed ? .remixed : baseSelection.sourceKind,
                        customIconSymbol: abSelection == .remixed ? nil : baseSelection.customIconSymbol,
                        customIconPaletteIndex: abSelection == .remixed ? nil : baseSelection.customIconPaletteIndex
                    )
                    .frame(width: 42, height: 42)

                    VStack(alignment: .leading, spacing: 2) {
                        Text(abSelection == .remixed ? "正在对比：混音新声" : "正在对比：原声 \(baseSelection.displayName)")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(palette.textPrimary)
                        Text("切换上方分段即可无缝试听差异")
                            .font(.caption)
                            .foregroundStyle(palette.textSecondary)
                    }

                    Spacer(minLength: 0)

                    Button {
                        if isPlayingActiveChannel {
                            appState.stopVoicePreview()
                        } else {
                            playABChannel(abSelection, draft: draft)
                        }
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: isPlayingActiveChannel ? "stop.fill" : "play.fill")
                                .font(.caption.weight(.semibold))
                                .frame(width: 12)
                            Text(isPlayingActiveChannel ? "停止" : "试听")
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

                DSHairlineDivider()

                VStack(alignment: .leading, spacing: DS.Space.xs) {
                    Text("新音色名称")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(palette.textSecondary)
                    TextField("输入混音音色名称", text: $voiceName)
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
            && !remixPrompt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty

        return VStack(spacing: DS.Space.xs) {
            DSPrimaryButton(
                title: draftResult == nil ? "生成混音预览" : "重新生成混音",
                systemImage: CustomVoiceSourceKind.remixed.symbolName,
                isLoading: isGenerating,
                loadingText: statusText.isEmpty ? "正在混音…" : statusText,
                isDisabled: !canGenerate
            ) {
                generateRemix()
            }
        }
        .padding(.horizontal, DS.Space.lg)
        .padding(.vertical, DS.Space.sm)
        .background(theme.palette.background)
        .overlay(alignment: .top) { DSHairlineDivider() }
    }

    // MARK: - Actions

    private func toggleRemixFragment(_ fragment: String) {
        let current = remixPrompt.trimmingCharacters(in: .whitespacesAndNewlines)
        if current.isEmpty {
            remixPrompt = fragment
            return
        }
        if let range = current.range(of: fragment) {
            let separators = CharacterSet(charactersIn: "，,；;。").union(.whitespacesAndNewlines)
            let left = current[..<range.lowerBound].trimmingCharacters(in: separators)
            let right = current[range.upperBound...].trimmingCharacters(in: separators)
            remixPrompt = [left, right].filter { !$0.isEmpty }.joined(separator: "，")
        } else {
            remixPrompt = "\(current)，\(fragment)"
        }
    }

    private func playABChannel(_ channel: ABComparisonChannel, draft: GeneratedRemixDraft) {
        switch channel {
        case .remixed:
            guard let wav = draft.auditionWAV else {
                appState.showToast("当前草稿暂无可试听音频", style: .info)
                return
            }
            appState.toggleTransientSamplePreview(
                key: draft.previewKey,
                wavData: wav,
                title: voiceName.isEmpty ? "混音预览" : voiceName
            )
        case .original:
            appState.toggleVoiceSample(baseSelection)
        }
    }

    private func generateRemix() {
        let prompt = remixPrompt.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !prompt.isEmpty else { return }
        let keys = apiKeyStore.enabledKeysWithSecrets
        guard !keys.isEmpty else {
            errorMessage = GeminiTTSError.noEnabledKeys.localizedDescription
            return
        }

        let previousDraft = draftResult
        let customScript = sampleScript.trimmingCharacters(in: .whitespacesAndNewlines)
        let defaultName = "\(baseSelection.displayName) · 混音"
        let effectiveName = voiceName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? defaultName
            : voiceName.trimmingCharacters(in: .whitespacesAndNewlines)

        appState.stopVoicePreview()
        errorMessage = nil
        isGenerating = true
        statusText = "正在基于 \(baseSelection.displayName) 混音…"

        let baseURL = appState.customBaseURL
        let request = VoiceRemixRequest(
            baseVoiceIdentifier: baseSelection.apiVoiceIdentifier,
            prompt: prompt,
            displayName: effectiveName
        )

        Task {
            defer {
                isGenerating = false
                statusText = ""
            }
            do {
                let remote = try await appState.ttsClient.createRemixedVoice(
                    request: request,
                    keys: keys,
                    preferredKeyID: baseSelection.preferredKeyID,
                    baseURLString: baseURL,
                    onKeyAttempt: { keyID, status, errMsg in
                        Task { @MainActor in
                            apiKeyStore.recordResult(id: keyID, status: status, errorMessage: errMsg)
                        }
                    }
                )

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
                        voiceDisplayName: effectiveName,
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

                let previewKey = "remix_\(remote.id)"
                didSaveDraft = false
                abSelection = .remixed
                if voiceName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    voiceName = effectiveName
                }
                let draft = GeneratedRemixDraft(
                    remote: remote,
                    auditionWAV: auditionWAV,
                    auditionDuration: auditionDuration,
                    sampleScriptUsed: customScript.isEmpty ? nil : customScript,
                    previewKey: previewKey
                )
                draftResult = draft
                UINotificationFeedbackGenerator().notificationOccurred(.success)
                playABChannel(.remixed, draft: draft)
            } catch {
                errorMessage = error.localizedDescription
                UINotificationFeedbackGenerator().notificationOccurred(.error)
            }
        }
    }

    private func saveDraft(_ draft: GeneratedRemixDraft, openWorkspaceAfter: Bool) {
        let finalName = voiceName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? "\(baseSelection.displayName) · 混音"
            : voiceName.trimmingCharacters(in: .whitespacesAndNewlines)

        do {
            let saved = try customVoiceStore.addVoice(
                remoteVoiceID: draft.remote.id,
                displayName: finalName,
                sourceKind: .remixed,
                prompt: remixPrompt,
                baseVoiceID: baseSelection.apiVoiceIdentifier,
                baseVoiceDisplayName: baseSelection.displayName,
                genderHint: draft.remote.gender,
                languageCode: draft.remote.languageCode,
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
                appState.showToast("已保存混音音色「\(saved.displayName)」", style: .success)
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
}

/// 混音基底音色选择器（支持选择已有定制音色或 30 种官方预构建音色）
private struct RemixBaseVoicePickerSheet: View {
    @Binding var selectedBase: VoiceSelection
    @EnvironmentObject private var appState: AppState
    @EnvironmentObject private var customVoiceStore: CustomVoiceStore
    @Environment(\.dismiss) private var dismiss
    @Environment(\.appTheme) private var theme

    @State private var searchText: String = ""

    private var filteredCustom: [CustomVoice] {
        customVoiceStore.filteredVoices(matching: searchText)
    }

    private var filteredOfficial: [TTSVoice] {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !query.isEmpty else { return TTSVoice.allVoices }
        return TTSVoice.allVoices.filter {
            $0.name.lowercased().contains(query)
                || $0.styleCN.lowercased().contains(query)
                || $0.descriptionCN.lowercased().contains(query)
        }
    }

    var body: some View {
        let palette = theme.palette

        NavigationStack {
            VStack(spacing: 0) {
                DSSearchField(prompt: "搜索基底音色", text: $searchText)
                    .padding(.horizontal, DS.Space.lg)
                    .padding(.vertical, DS.Space.md)

                DSHairlineDivider()

                ScrollView {
                    VStack(alignment: .leading, spacing: DS.Space.md) {
                        if !filteredCustom.isEmpty {
                            Text("我的定制音色")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(palette.textSecondary)

                            VStack(spacing: DS.Space.xs) {
                                ForEach(filteredCustom) { voice in
                                    baseRow(selection: .custom(voice))
                                }
                            }
                        }

                        if !filteredOfficial.isEmpty {
                            Text("官方音色库")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(palette.textSecondary)

                            VStack(spacing: DS.Space.xs) {
                                ForEach(filteredOfficial) { voice in
                                    baseRow(selection: .prebuilt(voice))
                                }
                            }
                        }
                    }
                    .padding(DS.Space.lg)
                }
                .scrollDismissesKeyboard(.interactively)
            }
            .background { StudioAmbientBackground() }
            .navigationTitle("选择基底音色")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("完成") { dismiss() }
                }
            }
            .onDisappear {
                appState.stopVoicePreview()
            }
        }
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
    }

    private func baseRow(selection: VoiceSelection) -> some View {
        let palette = theme.palette
        let isSelected = selection == selectedBase

        return HStack(spacing: DS.Space.md) {
            Button {
                UIImpactFeedbackGenerator(style: .light).impactOccurred()
                selectedBase = selection
                dismiss()
            } label: {
                HStack(spacing: DS.Space.md) {
                    VoiceArtwork(
                        voiceName: selection.displayName,
                        sourceKind: selection.sourceKind,
                        customIconSymbol: selection.customIconSymbol,
                        customIconPaletteIndex: selection.customIconPaletteIndex
                    )
                    .frame(width: 40, height: 40)

                    VStack(alignment: .leading, spacing: 2) {
                        Text(selection.displayName)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(palette.textPrimary)
                        Text(selection.shortMetaLine)
                            .font(.caption)
                            .foregroundStyle(palette.textSecondary)
                            .lineLimit(1)
                    }

                    Spacer(minLength: 0)

                    if isSelected {
                        Image(systemName: "checkmark.circle.fill")
                            .foregroundStyle(palette.brandPrimary)
                    }
                }
                .frame(minHeight: DS.Touch.minTarget)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            VoiceSelectionPreviewButton(selection: selection)
        }
        .padding(.horizontal, DS.Space.md)
        .padding(.vertical, DS.Space.xs)
        .background(palette.surface, in: RoundedRectangle(cornerRadius: DS.Radius.md, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: DS.Radius.md, style: .continuous)
                .strokeBorder(isSelected ? palette.brandPrimary : palette.hairline, lineWidth: isSelected ? 1.2 : palette.cardBorderWidth)
        }
    }
}
