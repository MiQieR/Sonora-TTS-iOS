import SwiftUI
import UIKit

struct SynthesizeView: View {
    @EnvironmentObject private var appState: AppState
    @EnvironmentObject private var apiKeyStore: APIKeyStore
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
        NavigationStack {
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(alignment: .leading, spacing: DS.Space.lg) {
                        editorCard
                        voiceCard
                        styleCard
                        if let error = viewModel.errorMessage {
                            DSCard {
                                VStack(alignment: .leading, spacing: DS.Space.sm) {
                                    Label("未能生成语音", systemImage: "exclamationmark.triangle")
                                        .font(.headline)
                                        .foregroundStyle(DS.ColorToken.danger)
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
                    }
                    .padding(DS.Space.lg)
                    .frame(maxWidth: 720)
                    .frame(maxWidth: .infinity)
                }
                .scrollDismissesKeyboard(.interactively)
                .onChange(of: viewModel.latestDraft?.id) {
                    withAnimation(reduceMotion ? nil : DS.Motion.quick) { proxy.scrollTo("result", anchor: .bottom) }
                }
                .onChange(of: viewModel.errorMessage) {
                    if viewModel.errorMessage != nil {
                        withAnimation(reduceMotion ? nil : DS.Motion.quick) { proxy.scrollTo("error", anchor: .center) }
                    }
                }
            }
            .background(DS.ColorToken.background)
            .navigationTitle("语音合成")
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
                    case .voice: VoicePickerSheet(selectedVoice: $viewModel.selectedVoice)
                    case .model: ModelPickerSheet(selectedModel: $viewModel.selectedModel)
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
                .preferredColorScheme(appState.appearanceMode.colorScheme)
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
                    Text("朗读文本").font(.headline).accessibilityAddTraits(.isHeader)
                    Spacer()
                    PasteButton(payloadType: String.self) { values in
                        if let text = values.first {
                            editor.insertText(text, fallbackText: $viewModel.inputText)
                        }
                    }
                    .labelStyle(.iconOnly)
                    .buttonBorderShape(.roundedRectangle)
                    .accessibilityLabel("粘贴文本")
                    .frame(minWidth: 44, minHeight: 44)
                    Menu {
                        if viewModel.selectedModel.isGemini38 {
                            Section("插入朗读标记") {
                                ForEach(InlineSpeechTag.gemini38Tags, id: \.tag) { tag in
                                    Button("\(tag.label)  \(tag.tag)") {
                                        editor.insertTag(tag.tag, fallbackText: $viewModel.inputText)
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
                LongTextEditor(
                    text: $viewModel.inputText, isFocused: $editorFocused,
                    placeholder: "输入或粘贴要朗读的文字…",
                    showInlineTags: viewModel.selectedModel.isGemini38, inlineTags: InlineSpeechTag.gemini38Tags,
                    appearanceMode: appState.appearanceMode, controller: editor
                )
                .frame(height: typeSize.isAccessibilitySize ? 240 : 168)
                DSHairlineDivider()
                HStack {
                    Text("\(viewModel.trimmedCharacterCount) 字").monospacedDigit()
                    Spacer()
                    let chunks = viewModel.estimatedChunkCount
                    if chunks > 1 {
                        Label("将分 \(chunks) 段合成", systemImage: "text.line.first.and.arrowtriangle.forward")
                    }
                }
                .font(.caption)
                .foregroundStyle(.secondary)
                .padding(.top, DS.Space.xs)
            }
        }
    }

    private var voiceCard: some View {
        DSCard {
            VStack(alignment: .leading, spacing: DS.Space.md) {
                Text("声音设置").font(.headline).accessibilityAddTraits(.isHeader)
                HStack(spacing: DS.Space.sm) {
                    Button { open(.voice) } label: {
                        HStack(spacing: DS.Space.md) {
                            Image(systemName: "waveform")
                                .font(.title2.weight(.medium))
                                .foregroundStyle(DS.ColorToken.accent)
                                .frame(width: 48, height: 48)
                                .background(DS.ColorToken.accent.opacity(0.12), in: RoundedRectangle(cornerRadius: DS.Radius.md))
                            VStack(alignment: .leading, spacing: DS.Space.xs) {
                                Text(viewModel.selectedVoice.name).font(.headline)
                                Text("\(viewModel.selectedVoice.styleCN) · \(viewModel.selectedVoice.gender.rawValue)")
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer(minLength: 0)
                            Image(systemName: "chevron.right").font(.caption).foregroundStyle(.secondary)
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityHint("选择音色")
                    VoicePreviewButton(voice: viewModel.selectedVoice)
                }
                let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout()) : AnyLayout(HStackLayout(spacing: DS.Space.sm))
                layout {
                    optionTile("模型", value: viewModel.selectedModel.shortName, option: .model)
                    optionTile("语言", value: viewModel.effectiveLanguageLabel, option: .language)
                }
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
            .background(DS.ColorToken.surfaceSecondary, in: RoundedRectangle(cornerRadius: DS.Radius.md))
        }
        .buttonStyle(.plain)
    }

    private var styleCard: some View {
        DSCard {
            DisclosureGroup(isExpanded: $showStyle) {
                VStack(alignment: .leading, spacing: DS.Space.sm) {
                    TextField("描述语速、情绪或朗读方式", text: $viewModel.styleInstruction, axis: .vertical)
                        .textFieldStyle(.roundedBorder)
                        .focused($styleFocused)
                        .lineLimit(1...4)
                        .accessibilityLabel("语气描述")
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack {
                            ForEach(stylePresetStore.presets) { preset in
                                let active = viewModel.isStylePresetActive(preset)
                                Button(preset.name) { viewModel.toggleStylePreset(preset) }
                                    .buttonStyle(.bordered)
                                    .tint(active ? DS.ColorToken.accent : DS.ColorToken.textSecondary)
                                    .accessibilityAddTraits(active ? .isSelected : [])
                            }
                        }
                    }
                    Button("管理语气样板") { open(.presets) }.frame(minHeight: 44)
                }
                .font(.subheadline)
                .padding(.top, DS.Space.sm)
            } label: {
                VStack(alignment: .leading, spacing: DS.Space.xs) {
                    Text("语气与表达").font(.headline)
                    Text(viewModel.styleInstruction.isEmpty ? "使用默认语气" : viewModel.styleInstruction)
                        .font(.caption).foregroundStyle(.secondary).lineLimit(2)
                }
            }
        }
        .toolbar {
            if styleFocused {
                ToolbarItemGroup(placement: .keyboard) {
                    Spacer()
                    Button("完成") { styleFocused = false }
                }
            }
        }
    }

    private var actionBar: some View {
        let needsKey = !apiKeyStore.hasEnabledKey && !viewModel.isGenerating
        return VStack(spacing: DS.Space.xs) {
            if needsKey {
                Text("合成需要 API 密钥，试听音色无需密钥。").font(.caption).foregroundStyle(.secondary)
            }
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
        .background(DS.ColorToken.background)
    }
}

private struct VoicePreviewButton: View {
    let voice: TTSVoice
    @EnvironmentObject private var appState: AppState
    @EnvironmentObject private var player: AudioPlayerManager

    var body: some View {
        let playing = player.isPlayingVoiceSample(voice.name)
        Button { appState.toggleVoiceSample(voice) } label: {
            Label(playing ? "停止" : "试听", systemImage: playing ? "stop.fill" : "speaker.wave.2.fill")
                .font(.subheadline.weight(.medium)).padding(.horizontal, DS.Space.sm).frame(minHeight: 44)
                .background(DS.ColorToken.accent.opacity(0.10), in: RoundedRectangle(cornerRadius: DS.Radius.sm))
        }
        .disabled(appState.loadingSampleVoiceName == voice.name)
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
        let saved = library.items.first { $0.id == draft.id }
        let current = player.isCurrentSpeechItem(draft.id)
        let position = current ? player.currentTime : 0
        let playing = player.isPlayingSpeechItem(draft.id)
        return DSCard {
            VStack(alignment: .leading, spacing: DS.Space.md) {
                HStack {
                    Text("生成结果").font(.headline)
                    Spacer()
                    DSBadge(text: saved == nil ? "未保存" : "已存语音库")
                }
                Text("\(draft.voice.name) · \(draft.model.shortName) · \(GeneratedSpeechItem.formatTime(draft.durationSeconds))")
                    .font(.caption).foregroundStyle(.secondary)
                HStack {
                    DSIconButton(systemImage: playing ? "pause.fill" : "play.fill", accessibilityLabel: playing ? "暂停" : "播放", tint: .white, background: DS.ColorToken.accent) {
                        viewModel.togglePlayLatestDraft(using: appState)
                    }
                    Slider(value: Binding(
                        get: { position },
                        set: { time in
                            if !player.isCurrentSpeechItem(draft.id) { viewModel.togglePlayLatestDraft(using: appState) }
                            if player.isCurrentSpeechItem(draft.id) { player.seek(to: time) }
                        }
                    ), in: 0...max(0.1, draft.durationSeconds))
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
