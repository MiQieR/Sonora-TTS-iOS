import SwiftUI
import UIKit

struct SynthesizeView: View {
    @EnvironmentObject private var appState: AppState
    @EnvironmentObject private var apiKeyStore: APIKeyStore
    @EnvironmentObject private var customVoiceStore: CustomVoiceStore
    @EnvironmentObject private var stylePresetStore: StylePresetStore
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @StateObject private var viewModel = SynthesizeViewModel()
    @StateObject private var editor = LongTextEditorController()
    @State private var editorFocused = false
    @FocusState private var styleFocused: Bool
    @State private var showStyle = false
    @State private var confirmClear = false
    @State private var sheet: OptionsSheet?
    @State private var playerItem: GeneratedSpeechItem?

    private enum OptionsSheet: String, Identifiable {
        case model, voice, language, presets
        var id: Self { self }
    }

    var body: some View {
        let palette = appState.appTheme.palette
        NavigationStack {
            GeometryReader { geometry in
                workspace(wide: geometry.size.width >= 760 && !typeSize.isAccessibilitySize)
            }
            .background { StudioAmbientBackground() }
            .navigationTitle("工作台")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar(.hidden, for: .navigationBar)
            .safeAreaInset(edge: .bottom, spacing: 0) {
                if !editorFocused && !styleFocused { actionBar }
            }
            .navigationDestination(item: $playerItem) { AudioPlayerDetailView(item: $0) }
            .alert("清空朗读文本？", isPresented: $confirmClear) {
                Button("取消", role: .cancel) {}
                Button("清空", role: .destructive) {
                    editor.lastSelectedRange = NSRange(location: 0, length: 0)
                    viewModel.inputText = ""
                }
            } message: {
                Text("已生成的语音不受影响。")
            }
            .sheet(item: $sheet) { option in
                Group {
                    switch option {
                    case .voice:
                        VoicePickerSheet(selectedSelection: viewModel.selectedVoiceSelection) { selection in
                            viewModel.selectVoice(selection, appState: appState)
                        }
                    case .model:
                        ModelPickerSheet(selectedModel: Binding(
                            get: { viewModel.selectedModel },
                            set: { viewModel.selectModel($0, appState: appState) }
                        ))
                    case .language:
                        LanguagePickerSheet(selectedLanguage: $viewModel.selectedLanguage, detectedLanguageName: viewModel.detectedLanguageName)
                    case .presets:
                        NavigationStack {
                            StylePresetManagerView()
                                .toolbar {
                                    ToolbarItem(placement: .confirmationAction) { Button("完成") { sheet = nil } }
                                }
                        }
                        .presentationDetents([.large])
                    }
                }
                .tint(palette.accent)
                .environment(\.appTheme, appState.appTheme)
                .preferredColorScheme(appState.appearanceMode.colorScheme)
            }
            .onAppear {
                viewModel.bind(customVoiceStore: customVoiceStore)
                appState.currentWorkspaceText = viewModel.inputText
                consumePendingVoiceSelectionIfNeeded()
            }
            .onChange(of: viewModel.inputText) { _, newValue in
                appState.currentWorkspaceText = newValue
            }
            .onChange(of: customVoiceStore.voices) { _, newVoices in
                viewModel.reconcileCustomVoices(newVoices)
            }
            .onChange(of: appState.pendingWorkspaceVoiceSelection) { _, _ in
                consumePendingVoiceSelectionIfNeeded()
            }
        }
    }

    private func consumePendingVoiceSelectionIfNeeded() {
        guard let pending = appState.pendingWorkspaceVoiceSelection else { return }
        appState.pendingWorkspaceVoiceSelection = nil
        viewModel.selectVoice(pending, appState: appState)
    }

    private func workspace(wide: Bool) -> some View {
        let panels = wide ? AnyLayout(HStackLayout(alignment: .top, spacing: DS.Space.lg))
                          : AnyLayout(VStackLayout(spacing: DS.Space.md))
        let enabled = apiKeyStore.hasEnabledKey
        return ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: DS.Space.md) {
                    StudioMasthead(keyStatus: enabled ? "密钥已启用" : (apiKeyStore.keys.isEmpty ? "未配置密钥" : "密钥未启用"),
                                   hasEnabledKey: enabled) { appState.selectedTab = .settings }
                    StudioHero(modelName: viewModel.selectedModel.displayName)
                    panels {
                        editorCard.id("editor")
                        voiceCard
                    }
                    if let error = viewModel.errorMessage {
                        DSCard {
                            VStack(alignment: .leading, spacing: DS.Space.sm) {
                                Label("未能生成语音", systemImage: "exclamationmark.triangle")
                                    .font(.headline).foregroundStyle(DS.ColorToken.danger)
                                Text(error).font(.subheadline).textSelection(.enabled)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .id("error")
                    }
                    if let draft = viewModel.latestDraft {
                        DraftResultCard(draft: draft, viewModel: viewModel) { playerItem = $0 }
                            .id("result")
                    }
                    voiceLibrarySection
                }
                .padding(.horizontal, DS.Space.lg)
                .padding(.top, DS.Space.sm)
                .padding(.bottom, DS.Space.lg)
                .frame(maxWidth: 1000)
                .frame(maxWidth: .infinity)
            }
            .scrollDismissesKeyboard(.interactively)
            .onChange(of: editorFocused) {
                if editorFocused { withAnimation(reduceMotion ? nil : DS.Motion.quick) { proxy.scrollTo("editor", anchor: .top) } }
            }
            .onChange(of: styleFocused) {
                if styleFocused { withAnimation(reduceMotion ? nil : DS.Motion.quick) { proxy.scrollTo("style", anchor: .center) } }
            }
            .onChange(of: viewModel.latestDraft?.id) {
                withAnimation(reduceMotion ? nil : DS.Motion.quick) { proxy.scrollTo("result", anchor: .bottom) }
            }
            .onChange(of: viewModel.errorMessage) {
                if viewModel.errorMessage != nil {
                    withAnimation(reduceMotion ? nil : DS.Motion.quick) { proxy.scrollTo("error", anchor: .center) }
                }
            }
        }
    }

    private func open(_ option: OptionsSheet) {
        editor.dismissKeyboard()
        styleFocused = false
        sheet = option
    }

    private var editorCard: some View {
        DSCard {
            VStack(alignment: .leading, spacing: DS.Space.sm) {
                HStack(spacing: DS.Space.sm) {
                    StudioPanelTitle(title: "文本编辑器", symbol: "square.and.pencil")
                    Spacer()
                    PasteButton(payloadType: String.self) { values in
                        if let text = values.first {
                            editor.insertText(text, fallbackText: $viewModel.inputText)
                        }
                    }
                    .labelStyle(.iconOnly)
                    .buttonStyle(.borderless)
                    .buttonBorderShape(.roundedRectangle)
                    .accessibilityLabel("粘贴文本")
                    .frame(minWidth: 44, minHeight: 44)
                    Menu {
                        if viewModel.selectedModel.isGemini38 {
                            Section("插入朗读标记") {
                                ForEach(InlineSpeechTagCategory.gemini38Categories) { category in
                                    Menu(category.title) {
                                        ForEach(category.tags, id: \.tag) { tag in
                                            Button(tag.label) {
                                                editor.insertTag(tag.tag, fallbackText: $viewModel.inputText)
                                            }
                                        }
                                    }
                                }
                            }
                        }
                        Button("清空文本", systemImage: "trash", role: .destructive) {
                            confirmClear = true
                        }
                        .disabled(viewModel.inputText.isEmpty)
                    } label: {
                        Image(systemName: "ellipsis.circle")
                            .frame(width: 44, height: 44)
                            .contentShape(Rectangle())
                    }
                    .accessibilityLabel("文本操作")
                }
                VStack(spacing: 0) {
                    LongTextEditor(
                        text: $viewModel.inputText, isFocused: $editorFocused,
                        placeholder: "输入或粘贴要朗读的文字…",
                        showInlineTags: viewModel.selectedModel.isGemini38,
                        tagCategories: InlineSpeechTagCategory.gemini38Categories,
                        appearanceMode: appState.appearanceMode, appTheme: appState.appTheme, controller: editor
                    )
                    .frame(height: typeSize.isAccessibilitySize ? 240 : 112)
                    .padding(.horizontal, DS.Space.xs)
                    HStack {
                        Text("\(viewModel.trimmedCharacterCount) 字").monospacedDigit()
                        Spacer(minLength: DS.Space.sm)
                        if viewModel.inputText.isEmpty && !editorFocused {
                            Button {
                                editor.insertText("清晨的第一缕阳光，落在还未翻开的书页上。推开窗，街道正从薄雾中慢慢醒来，远处传来一阵轻轻的鸟鸣。",
                                                  fallbackText: $viewModel.inputText)
                            } label: {
                                Label("载入示例", systemImage: "doc.text").frame(minHeight: DS.Touch.minTarget)
                            }
                        } else if viewModel.estimatedChunkCount > 1 {
                            Text("将分 \(viewModel.estimatedChunkCount) 段合成")
                        }
                    }
                    .font(.caption)
                    .foregroundStyle(appState.appTheme.palette.textSecondary)
                    .padding(.horizontal, DS.Space.md)
                    .frame(minHeight: DS.Touch.minTarget)
                }
                .background(
                    editorFocused && appState.appTheme.usesWarmPaperStyle
                        ? appState.appTheme.palette.surface
                        : appState.appTheme.palette.surfaceSecondary,
                    in: RoundedRectangle(cornerRadius: appState.appTheme.usesWarmPaperStyle ? 14 : DS.Radius.sm, style: .continuous)
                )
                .overlay {
                    let palette = appState.appTheme.palette
                    RoundedRectangle(cornerRadius: appState.appTheme.usesWarmPaperStyle ? 14 : DS.Radius.sm, style: .continuous)
                        .strokeBorder(
                            editorFocused ? palette.accent : palette.hairline,
                            lineWidth: editorFocused ? 1.2 : palette.cardBorderWidth
                        )
                        .allowsHitTesting(false)
                }
            }
        }
    }

    private var voiceCard: some View {
        DSCard {
            VStack(alignment: .leading, spacing: DS.Space.md) {
                StudioPanelTitle(title: "合成设置", symbol: "slider.horizontal.3")
                HStack(spacing: DS.Space.sm) {
                    Button { open(.voice) } label: {
                        HStack(spacing: DS.Space.md) {
                            VoiceArtwork(
                                voiceName: viewModel.selectedVoiceSelection.displayName,
                                sourceKind: viewModel.selectedVoiceSelection.sourceKind,
                                customIconSymbol: viewModel.selectedVoiceSelection.customIconSymbol,
                                customIconPaletteIndex: viewModel.selectedVoiceSelection.customIconPaletteIndex
                            )
                            .frame(width: 44, height: 44)
                            VStack(alignment: .leading, spacing: DS.Space.xs) {
                                Text(viewModel.selectedVoiceSelection.displayName)
                                    .font(.headline)
                                    .lineLimit(1)
                                Text(viewModel.selectedVoiceSelection.subtitle)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                            }
                            Spacer(minLength: 0)
                            Image(systemName: "chevron.right").font(.caption).foregroundStyle(.secondary)
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityHint("选择音色")
                    .accessibilityIdentifier("studio.voicePicker")
                    VoiceSelectionPreviewButton(selection: viewModel.selectedVoiceSelection, showsTitle: !typeSize.isAccessibilitySize)
                }
                .padding(DS.Space.sm)
                .background(
                    appState.appTheme.usesWarmPaperStyle
                        ? appState.appTheme.palette.surfaceSecondary
                        : appState.appTheme.palette.accentSurface,
                    in: RoundedRectangle(cornerRadius: DS.Radius.md, style: .continuous)
                )
                .overlay {
                    if appState.appTheme.usesWarmPaperStyle {
                        RoundedRectangle(cornerRadius: DS.Radius.md, style: .continuous)
                            .strokeBorder(appState.appTheme.palette.hairline, lineWidth: 1)
                            .allowsHitTesting(false)
                    }
                }
                let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout()) : AnyLayout(HStackLayout(spacing: DS.Space.sm))
                layout {
                    optionTile("语音模型", value: viewModel.selectedModel.shortName, option: .model)
                    optionTile("输出语言", value: viewModel.effectiveLanguageLabel, option: .language)
                }
                DSHairlineDivider()
                styleOptions
            }
        }
    }

    private func optionTile(_ title: String, value: String, option: OptionsSheet) -> some View {
        Button { open(option) } label: {
            HStack {
                VStack(alignment: .leading, spacing: DS.Space.xs) {
                    Text(title).font(.caption).foregroundStyle(.secondary)
                    Text(value).font(.subheadline.weight(.medium))
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.up.chevron.down").font(.caption2).foregroundStyle(.secondary)
            }
            .padding(DS.Space.md)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(appState.appTheme.palette.surfaceSecondary, in: RoundedRectangle(cornerRadius: DS.Radius.md, style: .continuous))
            .overlay {
                if appState.appTheme.usesWarmPaperStyle {
                    RoundedRectangle(cornerRadius: DS.Radius.md, style: .continuous)
                        .strokeBorder(appState.appTheme.palette.hairline, lineWidth: 1)
                        .allowsHitTesting(false)
                }
            }
        }
        .buttonStyle(.plain)
    }

    private var styleOptions: some View {
        DisclosureGroup(isExpanded: $showStyle) {
            VStack(alignment: .leading, spacing: DS.Space.sm) {
                TextField("描述语速、情绪或朗读方式", text: $viewModel.styleInstruction, axis: .vertical)
                    .textFieldStyle(.roundedBorder)
                    .focused($styleFocused)
                    .lineLimit(1...4)
                    .accessibilityLabel("语气描述")
                    .id("style")
                ScrollView(.horizontal, showsIndicators: false) {
                    let palette = appState.appTheme.palette
                    let warm = appState.appTheme.usesWarmPaperStyle
                    HStack {
                        ForEach(stylePresetStore.presets) { preset in
                            let active = viewModel.isStylePresetActive(preset)
                            Button { viewModel.toggleStylePreset(preset) } label: {
                                Text(preset.name)
                                    .fontWeight(active && warm ? .semibold : .regular)
                                    .padding(.horizontal, DS.Space.md)
                                    .frame(minHeight: DS.Touch.minTarget)
                                    .background(
                                        active
                                            ? (warm ? palette.brandPrimary.opacity(0.09) : palette.accentSurface)
                                            : (warm ? Color.clear : palette.surfaceSecondary),
                                        in: Capsule()
                                    )
                                    .overlay {
                                        if warm {
                                            Capsule().strokeBorder(
                                                active ? palette.brandPrimary : palette.hairline,
                                                lineWidth: 1
                                            )
                                        }
                                    }
                            }
                            .buttonStyle(.plain)
                            .foregroundStyle(
                                active
                                    ? (warm ? palette.brandPrimary : palette.accent)
                                    : palette.textSecondary
                            )
                            .accessibilityAddTraits(active ? .isSelected : [])
                        }
                    }
                }
                Button("管理语气样板") { open(.presets) }.frame(minHeight: DS.Touch.minTarget)
            }
            .font(.subheadline)
            .padding(.top, DS.Space.sm)
        } label: {
            VStack(alignment: .leading, spacing: DS.Space.xs) {
                Text("语气与表达").font(.subheadline.weight(.medium))
                Text(viewModel.styleInstruction.isEmpty ? "使用默认语气" : viewModel.styleInstruction)
                    .font(.caption).foregroundStyle(.secondary).lineLimit(2)
            }
            .frame(minHeight: DS.Touch.minTarget, alignment: .leading)
        }
        .toolbar {
            if styleFocused {
                ToolbarItemGroup(placement: .keyboard) {
                    Spacer()
                    Button {
                        styleFocused = false
                    } label: {
                        Image(systemName: "keyboard.chevron.compact.down")
                    }
                    .accessibilityLabel("收起键盘")
                }
            }
        }
    }

    private var voiceLibrarySection: some View {
        let recents = viewModel.recentVoiceSelections(limit: 4, customVoices: customVoiceStore.voices)
        return VStack(alignment: .leading, spacing: DS.Space.sm) {
            HStack {
                Text("最近音色").font(.title3.bold()).accessibilityAddTraits(.isHeader)
                Spacer()
                Button { appState.selectedTab = .voices } label: {
                    HStack(spacing: DS.Space.xs) {
                        Text("全部音色")
                        Image(systemName: "chevron.forward").font(.caption)
                    }
                    .font(.subheadline).frame(minHeight: DS.Touch.minTarget)
                }
            }
            LazyVGrid(columns: [GridItem(typeSize.isAccessibilitySize ? .flexible() : .adaptive(minimum: 148), spacing: DS.Space.md)], spacing: DS.Space.md) {
                ForEach(recents) { selection in
                    StudioSelectionTile(selection: selection, isSelected: selection == viewModel.selectedVoiceSelection) {
                        appState.stopVoicePreview()
                        viewModel.selectVoice(selection, appState: appState)
                    }
                }
            }
            .animation(reduceMotion ? nil : DS.Motion.quick, value: viewModel.recentVoiceNames)
            Label("内置音色与已保存的定制音色均支持离线试听。", systemImage: "headphones")
                .font(.caption).foregroundStyle(DS.ColorToken.textSecondary)
        }
    }

    private var actionBar: some View {
        let needsKey = !apiKeyStore.hasEnabledKey && !viewModel.isGenerating
        return VStack(spacing: DS.Space.xs) {
            HStack {
                if viewModel.isGenerating {
                    Button("取消", role: .cancel) { viewModel.cancelGeneration() }
                        .frame(minWidth: 48, minHeight: 48)
                }
                DSPrimaryButton(
                    title: needsKey ? "配置 API 密钥" : "生成语音",
                    systemImage: needsKey ? "key.fill" : "waveform.badge.plus",
                    isLoading: viewModel.isGenerating, loadingText: viewModel.progressStatusText,
                    isDisabled: !needsKey && viewModel.trimmedCharacterCount == 0
                ) {
                    if needsKey { appState.selectedTab = .settings }
                    else { viewModel.generate(using: appState) }
                }
            }
        }
        .padding(.horizontal, DS.Space.lg)
        .padding(.vertical, DS.Space.sm)
        .frame(maxWidth: 720)
        .frame(maxWidth: .infinity)
        .background(appState.appTheme.palette.background)
        .overlay(alignment: .top) { DSHairlineDivider() }
    }
}

private struct DraftResultCard: View {
    let draft: SynthesizedDraft
    let viewModel: SynthesizeViewModel
    let openPlayer: (GeneratedSpeechItem) -> Void
    @EnvironmentObject private var appState: AppState
    @EnvironmentObject private var library: SpeechLibraryStore
    @EnvironmentObject private var player: AudioPlayerManager
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let palette = appState.appTheme.palette
        let warm = appState.appTheme.usesWarmPaperStyle
        let saved = library.items.first { $0.id == draft.id }
        let current = player.isCurrentSpeechItem(draft.id)
        let position = current ? player.currentTime : 0
        let playing = player.isPlayingSpeechItem(draft.id)
        return DSCard {
            VStack(alignment: .leading, spacing: DS.Space.md) {
                HStack {
                    VoiceArtwork(
                        voiceName: draft.voiceDisplayName,
                        sourceKind: draft.voiceSelection.sourceKind,
                        customIconSymbol: draft.voiceSelection.customIconSymbol,
                        customIconPaletteIndex: draft.voiceSelection.customIconPaletteIndex
                    ).frame(width: 36, height: 36)
                    Text("生成结果").font(.headline)
                    Spacer()
                    DSBadge(
                        text: saved == nil ? "未保存" : "已存语音库",
                        tint: saved != nil && warm ? palette.success : nil,
                        background: saved != nil && warm ? palette.success.opacity(0.14) : nil
                    )
                }
                Text("\(draft.voiceDisplayName) · \(draft.model.shortName) · \(GeneratedSpeechItem.formatTime(draft.durationSeconds))")
                    .font(.caption).foregroundStyle(palette.textSecondary)
                HStack {
                    Button {
                        UIImpactFeedbackGenerator(style: .light).impactOccurred()
                        viewModel.togglePlayLatestDraft(using: appState)
                    } label: {
                        Image(systemName: playing ? "pause.fill" : "play.fill")
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundStyle(palette.brandForeground)
                            .frame(width: DS.Touch.minTarget, height: DS.Touch.minTarget)
                            .background {
                                if warm {
                                    Circle().fill(palette.brandFill)
                                } else {
                                    RoundedRectangle(cornerRadius: DS.Radius.md, style: .continuous).fill(palette.accentFill)
                                }
                            }
                    }
                    .buttonStyle(DSButtonStyle())
                    .accessibilityLabel(playing ? "暂停" : "播放")

                    Slider(value: Binding(
                        get: { position },
                        set: { time in
                            if !player.isCurrentSpeechItem(draft.id) { viewModel.togglePlayLatestDraft(using: appState) }
                            if player.isCurrentSpeechItem(draft.id) { player.seek(to: time) }
                        }
                    ), in: 0...max(0.1, draft.durationSeconds))
                    .tint(palette.accent)
                    .accessibilityLabel("播放进度")
                    .environment(\.layoutDirection, .leftToRight)
                }
                let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading)) : AnyLayout(HStackLayout())
                layout {
                    Button {
                        if let saved { openPlayer(saved) }
                        else { viewModel.saveLatestDraftToLibrary(using: appState) }
                    } label: {
                        Label(saved == nil ? "保存到语音库" : "原文播放", systemImage: saved == nil ? "tray.and.arrow.down" : "text.alignleft")
                    }
                    Button { viewModel.exportLatestDraft(using: appState) } label: { Label("导出", systemImage: "square.and.arrow.up") }
                        .disabled(appState.isPreparingExport)
                }
                .buttonStyle(.bordered)
                .controlSize(.large)
                Text("使用密钥：\(draft.usedKeyLabel)").font(.caption).foregroundStyle(.secondary)
            }
        }
    }
}
