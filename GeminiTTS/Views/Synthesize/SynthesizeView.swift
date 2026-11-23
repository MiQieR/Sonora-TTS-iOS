import SwiftUI
import UIKit

struct SynthesizeView: View {
    @EnvironmentObject private var appState: AppState
    @EnvironmentObject private var apiKeyStore: APIKeyStore
    @EnvironmentObject private var stylePresetStore: StylePresetStore
    @EnvironmentObject private var audioPlayer: AudioPlayerManager
    @StateObject private var viewModel = SynthesizeViewModel()

    @Environment(\.colorScheme) private var scheme
    @FocusState private var isTextEditorFocused: Bool

    @State private var showModelSheet = false
    @State private var showVoiceSheet = false
    @State private var showLanguageSheet = false
    @State private var showStylePanel = false
    @State private var showStylePresetManagerSheet = false
    @State private var draftPlayerItem: GeneratedSpeechItem?

    private let quickInlineTags: [(label: String, tag: String)] = [
        ("短停顿", "<short pause>"),
        ("长停顿", "<long pause>"),
        ("轻笑", "<laugh>"),
        ("叹气", "<sigh>"),
        ("换气", "<breath>"),
    ]

    var body: some View {
        NavigationStack {
            ZStack {
                DS.ColorToken.background.ignoresSafeArea()

                ScrollView {
                    VStack(spacing: DS.Space.lg) {
                        if !apiKeyStore.hasUsableKey {
                            missingAPIKeyBanner
                        }

                        parameterCard

                        textInputCard

                        styleDisclosureCard

                        if let errorMessage = viewModel.errorMessage {
                            errorBanner(errorMessage)
                        }

                        if let draft = viewModel.latestDraft {
                            latestResultCard(draft)
                        }
                    }
                    .padding(.horizontal, DS.Space.lg)
                    .padding(.top, DS.Space.md)
                    .padding(.bottom, 120)
                }
                .scrollDismissesKeyboard(.interactively)
            }
            .navigationTitle("合成")
            .navigationBarTitleDisplayMode(.large)
            .toolbar {
                ToolbarItemGroup(placement: .keyboard) {
                    Text("\(viewModel.trimmedCharacterCount) 字")
                        .font(DS.Typography.caption(scheme))
                        .monospacedDigit()
                        .foregroundStyle(DS.ColorToken.textSecondary)
                    Spacer()
                    Button("完成") {
                        isTextEditorFocused = false
                    }
                    .font(DS.Typography.body(scheme))
                    .fontWeight(.semibold)
                }
            }
            .safeAreaInset(edge: .bottom, spacing: 0) {
                bottomActionBar
            }
            .sheet(isPresented: $showModelSheet) {
                ModelPickerSheet(selectedModel: $viewModel.selectedModel)
                    .preferredColorScheme(appState.appearanceMode.colorScheme)
            }
            .sheet(isPresented: $showVoiceSheet) {
                VoicePickerSheet(selectedVoice: $viewModel.selectedVoice)
            }
            .sheet(isPresented: $showLanguageSheet) {
                LanguagePickerSheet(
                    selectedLanguage: $viewModel.selectedLanguage,
                    detectedLanguageName: viewModel.detectedLanguageName
                )
                .preferredColorScheme(appState.appearanceMode.colorScheme)
            }
            .sheet(isPresented: $showStylePresetManagerSheet) {
                NavigationStack {
                    StylePresetManagerView()
                        .toolbar {
                            ToolbarItem(placement: .topBarTrailing) {
                                Button("完成") { showStylePresetManagerSheet = false }
                                    .font(DS.Typography.body(scheme))
                                    .fontWeight(.medium)
                            }
                        }
                }
                .presentationDetents([.fraction(0.75), .large])
                .presentationDragIndicator(.visible)
                .preferredColorScheme(appState.appearanceMode.colorScheme)
            }
            .navigationDestination(item: $draftPlayerItem) { item in
                AudioPlayerDetailView(item: item)
            }
        }
    }

    // MARK: - Missing Key Prompt

    private var missingAPIKeyBanner: some View {
        DSCard(padding: DS.Space.md) {
            HStack(spacing: DS.Space.md) {
                Image(systemName: "key.fill")
                    .font(.system(size: 16))
                    .foregroundStyle(DS.ColorToken.warning)
                    .frame(width: 32, height: 32)
                    .background(
                        RoundedRectangle(cornerRadius: DS.Radius.sm, style: .continuous)
                            .fill(DS.ColorToken.warning.opacity(0.14))
                    )

                VStack(alignment: .leading, spacing: 2) {
                    Text("尚未配置 Gemini API Key")
                        .font(DS.Typography.body(scheme))
                        .fontWeight(.medium)
                        .foregroundStyle(DS.ColorToken.textPrimary)
                    Text("支持添加多个 Key，出错时自动切换")
                        .font(DS.Typography.caption(scheme))
                        .foregroundStyle(DS.ColorToken.textSecondary)
                }

                Spacer(minLength: 0)

                Button {
                    appState.selectedTab = .settings
                } label: {
                    Text("去添加")
                        .font(DS.Typography.caption(scheme))
                        .fontWeight(.semibold)
                        .foregroundStyle(DS.ColorToken.accent)
                        .padding(.horizontal, DS.Space.md)
                        .frame(height: 36)
                        .background(
                            RoundedRectangle(cornerRadius: DS.Radius.sm, style: .continuous)
                                .fill(DS.ColorToken.accent.opacity(0.12))
                        )
                }
                .buttonStyle(DSButtonStyle())
            }
        }
    }

    // MARK: - Core Parameter Card (Model / Voice + Official Preview / Language)

    private var parameterCard: some View {
        DSCard(padding: 0) {
            VStack(spacing: 0) {
                // 1. 模型切换
                Button {
                    isTextEditorFocused = false
                    showModelSheet = true
                } label: {
                    HStack(spacing: DS.Space.md) {
                        Text("模型")
                            .font(DS.Typography.body(scheme))
                            .foregroundStyle(DS.ColorToken.textSecondary)
                            .frame(width: 44, alignment: .leading)

                        Text(viewModel.selectedModel.displayName)
                            .font(DS.Typography.body(scheme))
                            .fontWeight(.medium)
                            .foregroundStyle(DS.ColorToken.textPrimary)
                            .lineLimit(1)

                        Spacer(minLength: 0)

                        DSBadge(text: viewModel.selectedModel.badgeText)

                        Image(systemName: "chevron.right")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(DS.ColorToken.textTertiary)
                    }
                    .padding(.horizontal, DS.Space.lg)
                    .frame(minHeight: 52)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)

                DSHairlineDivider()
                    .padding(.leading, DS.Space.lg)

                // 2. 音色选择 + 独立官方试听按钮（内置离线音频，零 API 额度）
                HStack(spacing: DS.Space.sm) {
                    Button {
                        isTextEditorFocused = false
                        showVoiceSheet = true
                    } label: {
                        HStack(spacing: DS.Space.md) {
                            Text("音色")
                                .font(DS.Typography.body(scheme))
                                .foregroundStyle(DS.ColorToken.textSecondary)
                                .frame(width: 44, alignment: .leading)

                            HStack(spacing: DS.Space.sm) {
                                Text(viewModel.selectedVoice.name)
                                    .font(DS.Typography.body(scheme))
                                    .fontWeight(.medium)
                                    .foregroundStyle(DS.ColorToken.textPrimary)
                                Text("\(viewModel.selectedVoice.styleCN) · \(viewModel.selectedVoice.gender.rawValue)")
                                    .font(DS.Typography.caption(scheme))
                                    .foregroundStyle(DS.ColorToken.textSecondary)
                            }

                            Spacer(minLength: 0)

                            Image(systemName: "chevron.right")
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(DS.ColorToken.textTertiary)
                        }
                        .padding(.leading, DS.Space.lg)
                        .frame(minHeight: 52)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)

                    let isSamplePlaying = audioPlayer.isPlayingVoiceSample(viewModel.selectedVoice.name)
                    let isSampleLoading = appState.loadingSampleVoiceName == viewModel.selectedVoice.name

                    DSIconButton(
                        systemImage: isSamplePlaying ? "stop.fill" : "speaker.wave.2.fill",
                        accessibilityLabel: "试听当前音色官方示例",
                        tint: isSamplePlaying ? .white : DS.ColorToken.accent,
                        background: isSamplePlaying ? DS.ColorToken.accent : DS.ColorToken.accent.opacity(0.10),
                        isLoading: isSampleLoading
                    ) {
                        appState.toggleVoiceSample(viewModel.selectedVoice)
                    }
                    .padding(.trailing, DS.Space.sm)
                }

                DSHairlineDivider()
                    .padding(.leading, DS.Space.lg)

                // 3. 语言选择（自动识别 / 手动指定）
                Button {
                    isTextEditorFocused = false
                    showLanguageSheet = true
                } label: {
                    HStack(spacing: DS.Space.md) {
                        Text("语言")
                            .font(DS.Typography.body(scheme))
                            .foregroundStyle(DS.ColorToken.textSecondary)
                            .frame(width: 44, alignment: .leading)

                        Text(viewModel.effectiveLanguageLabel)
                            .font(DS.Typography.body(scheme))
                            .fontWeight(.medium)
                            .foregroundStyle(DS.ColorToken.textPrimary)
                            .lineLimit(1)

                        Spacer(minLength: 0)

                        Image(systemName: "chevron.right")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(DS.ColorToken.textTertiary)
                    }
                    .padding(.horizontal, DS.Space.lg)
                    .frame(minHeight: 52)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
    }

    // MARK: - Long Text Input Card (含正文内联标记插入条)

    private var textInputCard: some View {
        DSCard(padding: DS.Space.lg) {
            VStack(alignment: .leading, spacing: DS.Space.md) {
                HStack(spacing: DS.Space.sm) {
                    Text("输入文本")
                        .font(DS.Typography.title(scheme))
                        .foregroundStyle(DS.ColorToken.textPrimary)

                    Spacer(minLength: 0)

                    Button {
                        if let clip = UIPasteboard.general.string, !clip.isEmpty {
                            viewModel.inputText = clip
                            appState.showToast("已粘贴剪贴板文本", style: .info)
                        } else {
                            appState.showToast("剪贴板为空", style: .info)
                        }
                    } label: {
                        Text("粘贴")
                            .font(DS.Typography.caption(scheme))
                            .foregroundStyle(DS.ColorToken.accent)
                            .padding(.horizontal, DS.Space.md)
                            .frame(minWidth: 44, minHeight: 36)
                            .background(
                                RoundedRectangle(cornerRadius: DS.Radius.sm, style: .continuous)
                                    .fill(DS.ColorToken.accent.opacity(0.10))
                            )
                    }
                    .buttonStyle(DSButtonStyle())

                    if !viewModel.inputText.isEmpty {
                        Button {
                            viewModel.inputText = ""
                        } label: {
                            Text("清空")
                                .font(DS.Typography.caption(scheme))
                                .foregroundStyle(DS.ColorToken.textSecondary)
                                .padding(.horizontal, DS.Space.md)
                                .frame(minWidth: 44, minHeight: 36)
                                .background(
                                    RoundedRectangle(cornerRadius: DS.Radius.sm, style: .continuous)
                                        .fill(DS.ColorToken.surfaceSecondary)
                                )
                        }
                        .buttonStyle(DSButtonStyle())
                    }
                }

                ZStack(alignment: .topLeading) {
                    TextEditor(text: $viewModel.inputText)
                        .focused($isTextEditorFocused)
                        .font(.system(size: 15, weight: .regular))
                        .lineSpacing(6)
                        .foregroundStyle(DS.ColorToken.textPrimary)
                        .scrollContentBackground(.hidden)
                        .frame(minHeight: 168, maxHeight: 300)

                    if viewModel.inputText.isEmpty {
                        Text("输入或粘贴需要朗读的文字，支持数百至数千字长文本自动分句合成…")
                            .font(.system(size: 15, weight: .regular))
                            .lineSpacing(6)
                            .foregroundStyle(DS.ColorToken.textTertiary)
                            .padding(.top, 8)
                            .padding(.leading, 5)
                            .allowsHitTesting(false)
                    }
                }

                // 将 Gemini 3.8 内联标记放在输入文本卡片内部，语义明确：插入到正文
                if viewModel.selectedModel.isGemini38 {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: DS.Space.sm) {
                            Text("插入正文")
                                .font(DS.Typography.caption(scheme))
                                .foregroundStyle(DS.ColorToken.textTertiary)

                            ForEach(quickInlineTags, id: \.tag) { item in
                                Button {
                                    UIImpactFeedbackGenerator(style: .light).impactOccurred()
                                    viewModel.insertInlineTag(item.tag)
                                } label: {
                                    Text("+ \(item.label)")
                                        .font(DS.Typography.caption(scheme))
                                        .foregroundStyle(DS.ColorToken.textPrimary)
                                        .padding(.horizontal, DS.Space.md)
                                        .frame(height: 32)
                                        .background(
                                            RoundedRectangle(cornerRadius: DS.Radius.sm, style: .continuous)
                                                .fill(DS.ColorToken.surfaceSecondary)
                                        )
                                }
                                .buttonStyle(DSButtonStyle())
                            }
                        }
                    }
                }

                DSHairlineDivider()

                HStack(spacing: DS.Space.md) {
                    Text("\(viewModel.trimmedCharacterCount) 字")
                        .font(DS.Typography.caption(scheme))
                        .monospacedDigit()
                        .foregroundStyle(DS.ColorToken.textSecondary)

                    if viewModel.estimatedChunkCount > 1 {
                        Text("将自动分 \(viewModel.estimatedChunkCount) 段无缝拼接")
                            .font(DS.Typography.caption(scheme))
                            .monospacedDigit()
                            .foregroundStyle(DS.ColorToken.accent)
                    }

                    Spacer(minLength: 0)

                    let usableCount = apiKeyStore.enabledKeysWithSecrets.count
                    if usableCount > 0 {
                        Text("可用密钥 \(usableCount)")
                            .font(DS.Typography.caption(scheme))
                            .monospacedDigit()
                            .foregroundStyle(DS.ColorToken.textTertiary)
                    }
                }
            }
        }
    }

    // MARK: - Collapsible Style Panel (含可编辑的语气样板快捷按钮)

    private var styleDisclosureCard: some View {
        DSCard(padding: DS.Space.lg) {
            VStack(alignment: .leading, spacing: DS.Space.md) {
                Button {
                    withAnimation(DS.Motion.spring) {
                        showStylePanel.toggle()
                    }
                } label: {
                    HStack(spacing: DS.Space.sm) {
                        Text("语气与表达（可选）")
                            .font(DS.Typography.body(scheme))
                            .fontWeight(.medium)
                            .foregroundStyle(DS.ColorToken.textPrimary)
                        if !viewModel.styleInstruction.trimmingCharacters(in: .whitespaces).isEmpty {
                            DSBadge(
                                text: "已设置",
                                tint: DS.ColorToken.accent,
                                background: DS.ColorToken.accent.opacity(0.10)
                            )
                        }
                        Spacer(minLength: 0)
                        Image(systemName: showStylePanel ? "chevron.up" : "chevron.down")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(DS.ColorToken.textTertiary)
                    }
                    .frame(minHeight: 28)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)

                if showStylePanel {
                    VStack(alignment: .leading, spacing: DS.Space.md) {
                        HStack(spacing: DS.Space.xs) {
                            TextField("输入语气描述，或点选下方样板", text: $viewModel.styleInstruction)
                                .font(DS.Typography.body(scheme))
                            if !viewModel.styleInstruction.isEmpty {
                                Button {
                                    viewModel.styleInstruction = ""
                                } label: {
                                    Image(systemName: "xmark.circle.fill")
                                        .font(.system(size: 15))
                                        .foregroundStyle(DS.ColorToken.textTertiary)
                                        .frame(width: 32, height: 32)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(.leading, DS.Space.md)
                        .padding(.trailing, DS.Space.xs)
                        .frame(height: 44)
                        .background(
                            RoundedRectangle(cornerRadius: DS.Radius.sm, style: .continuous)
                                .fill(DS.ColorToken.background)
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: DS.Radius.sm, style: .continuous)
                                .strokeBorder(DS.ColorToken.hairline, lineWidth: 0.5)
                        )

                        // 可填入语气输入框的样板胶囊 + 快捷管理入口
                        HStack {
                            Text("常用样板")
                                .font(DS.Typography.caption(scheme))
                                .foregroundStyle(DS.ColorToken.textSecondary)
                            Spacer()
                            Button {
                                showStylePresetManagerSheet = true
                            } label: {
                                Text("管理样板")
                                    .font(DS.Typography.caption(scheme))
                                    .foregroundStyle(DS.ColorToken.accent)
                            }
                            .buttonStyle(.plain)
                        }

                        if stylePresetStore.presets.isEmpty {
                            Text("暂无样板，点击右上角“管理样板”添加。")
                                .font(DS.Typography.caption(scheme))
                                .foregroundStyle(DS.ColorToken.textTertiary)
                        } else {
                            ScrollView(.horizontal, showsIndicators: false) {
                                HStack(spacing: DS.Space.sm) {
                                    ForEach(stylePresetStore.presets) { preset in
                                        let isActive = viewModel.isStylePresetActive(preset)
                                        Button {
                                            UIImpactFeedbackGenerator(style: .light).impactOccurred()
                                            viewModel.toggleStylePreset(preset)
                                        } label: {
                                            Text(preset.name)
                                                .font(DS.Typography.caption(scheme))
                                                .fontWeight(isActive ? .semibold : .regular)
                                                .foregroundStyle(isActive ? .white : DS.ColorToken.textPrimary)
                                                .padding(.horizontal, DS.Space.md)
                                                .frame(height: 34)
                                                .background(
                                                    RoundedRectangle(cornerRadius: DS.Radius.sm, style: .continuous)
                                                        .fill(isActive ? DS.ColorToken.accent : DS.ColorToken.surfaceSecondary)
                                                )
                                        }
                                        .buttonStyle(DSButtonStyle())
                                    }
                                }
                            }
                        }
                    }
                    .transition(.opacity)
                }
            }
        }
    }

    // MARK: - Error Banner

    private func errorBanner(_ message: String) -> some View {
        DSCard(padding: DS.Space.lg) {
            VStack(alignment: .leading, spacing: DS.Space.sm) {
                HStack {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundStyle(DS.ColorToken.danger)
                    Text("生成失败")
                        .font(DS.Typography.title(scheme))
                        .foregroundStyle(DS.ColorToken.danger)
                    Spacer()
                    Button {
                        viewModel.errorMessage = nil
                    } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(DS.ColorToken.textSecondary)
                            .frame(width: 32, height: 32)
                    }
                    .buttonStyle(.plain)
                }
                Text(message)
                    .font(DS.Typography.body(scheme))
                    .foregroundStyle(DS.ColorToken.textPrimary)
                    .lineSpacing(4)
                    .textSelection(.enabled)
            }
        }
    }

    // MARK: - Latest Synthesized Result Card (根据保存状态动态调整操作按钮)

    private func latestResultCard(_ draft: SynthesizedDraft) -> some View {
        let activeID = draft.savedItem?.id ?? draft.id
        let isPlaying = audioPlayer.isPlayingSpeechItem(activeID)
        let isCurrent = audioPlayer.isCurrentSpeechItem(activeID)
        let isSavedToLibrary = draft.savedItem != nil

        return DSCard(padding: DS.Space.lg) {
            VStack(alignment: .leading, spacing: DS.Space.md) {
                HStack(spacing: DS.Space.sm) {
                    Text("生成结果")
                        .font(DS.Typography.title(scheme))
                        .foregroundStyle(DS.ColorToken.textPrimary)

                    DSBadge(
                        text: isSavedToLibrary ? "已存语音库" : "仅临时试听",
                        tint: isSavedToLibrary ? DS.ColorToken.success : DS.ColorToken.textSecondary,
                        background: isSavedToLibrary ? DS.ColorToken.success.opacity(0.12) : DS.ColorToken.surfaceSecondary
                    )

                    Spacer(minLength: 0)

                    Text(GeneratedSpeechItem.formatTime(draft.durationSeconds))
                        .font(DS.Typography.caption(scheme))
                        .monospacedDigit()
                        .foregroundStyle(DS.ColorToken.textSecondary)
                }

                // 快捷播放与进度控制
                HStack(spacing: DS.Space.md) {
                    DSIconButton(
                        systemImage: isPlaying ? "pause.fill" : "play.fill",
                        accessibilityLabel: isPlaying ? "暂停播放" : "播放语音",
                        tint: .white,
                        background: DS.ColorToken.accent
                    ) {
                        viewModel.togglePlayLatestDraft(using: appState)
                    }

                    VStack(alignment: .leading, spacing: 4) {
                        Slider(
                            value: Binding(
                                get: { isCurrent ? audioPlayer.currentTime : 0 },
                                set: { newVal in
                                    if !isCurrent {
                                        viewModel.togglePlayLatestDraft(using: appState)
                                    }
                                    audioPlayer.seek(to: newVal)
                                }
                            ),
                            in: 0...max(0.1, isCurrent ? audioPlayer.duration : draft.durationSeconds)
                        )
                        .tint(DS.ColorToken.accent)
                        .environment(\.layoutDirection, .leftToRight)

                        HStack {
                            Text("\(draft.voice.name) · \(draft.model.shortName)")
                            Spacer()
                            Text("密钥：\(draft.usedKeyLabel)")
                        }
                        .font(DS.Typography.caption(scheme))
                        .foregroundStyle(DS.ColorToken.textTertiary)
                        .lineLimit(1)
                    }
                }

                DSHairlineDivider()

                // 依据是否已存入语音库动态展示最合理的操作按钮
                HStack(spacing: DS.Space.sm) {
                    if let saved = draft.savedItem {
                        Button {
                            draftPlayerItem = saved
                        } label: {
                            Label("原文播放", systemImage: "doc.text.magnifyingglass")
                                .font(DS.Typography.caption(scheme))
                                .fontWeight(.medium)
                                .foregroundStyle(DS.ColorToken.textPrimary)
                                .frame(maxWidth: .infinity)
                                .frame(height: 44)
                                .background(
                                    RoundedRectangle(cornerRadius: DS.Radius.sm, style: .continuous)
                                        .fill(DS.ColorToken.surfaceSecondary)
                                )
                        }
                        .buttonStyle(DSButtonStyle())

                        Button {
                            viewModel.exportLatestDraft(using: appState)
                        } label: {
                            Label("分享 / 导出", systemImage: "square.and.arrow.up")
                                .font(DS.Typography.caption(scheme))
                                .fontWeight(.semibold)
                                .foregroundStyle(DS.ColorToken.accent)
                                .frame(maxWidth: .infinity)
                                .frame(height: 44)
                                .background(
                                    RoundedRectangle(cornerRadius: DS.Radius.sm, style: .continuous)
                                        .fill(DS.ColorToken.accent.opacity(0.10))
                                )
                        }
                        .buttonStyle(DSButtonStyle())
                    } else {
                        Button {
                            viewModel.saveLatestDraftToLibrary(using: appState)
                        } label: {
                            Label("保存到语音库", systemImage: "tray.and.arrow.down.fill")
                                .font(DS.Typography.caption(scheme))
                                .fontWeight(.semibold)
                                .foregroundStyle(DS.ColorToken.accent)
                                .frame(maxWidth: .infinity)
                                .frame(height: 44)
                                .background(
                                    RoundedRectangle(cornerRadius: DS.Radius.sm, style: .continuous)
                                        .fill(DS.ColorToken.accent.opacity(0.10))
                                )
                        }
                        .buttonStyle(DSButtonStyle())

                        Button {
                            viewModel.exportLatestDraft(using: appState)
                        } label: {
                            Label("分享 / 导出", systemImage: "square.and.arrow.up")
                                .font(DS.Typography.caption(scheme))
                                .fontWeight(.medium)
                                .foregroundStyle(DS.ColorToken.textPrimary)
                                .frame(maxWidth: .infinity)
                                .frame(height: 44)
                                .background(
                                    RoundedRectangle(cornerRadius: DS.Radius.sm, style: .continuous)
                                        .fill(DS.ColorToken.surfaceSecondary)
                                )
                        }
                        .buttonStyle(DSButtonStyle())
                    }
                }
            }
        }
    }

    // MARK: - Bottom Fixed Primary CTA (Safe Area + Single Primary Action)

    private var bottomActionBar: some View {
        VStack(spacing: 0) {
            DSHairlineDivider()
            HStack(spacing: DS.Space.sm) {
                if viewModel.isGenerating {
                    Button {
                        viewModel.cancelGeneration()
                    } label: {
                        Text("取消")
                            .font(DS.Typography.body(scheme))
                            .fontWeight(.medium)
                            .foregroundStyle(DS.ColorToken.textPrimary)
                            .padding(.horizontal, DS.Space.lg)
                            .frame(height: DS.Touch.primaryButtonHeight)
                            .background(
                                RoundedRectangle(cornerRadius: DS.Radius.md, style: .continuous)
                                    .fill(DS.ColorToken.surfaceSecondary)
                            )
                    }
                    .buttonStyle(DSButtonStyle())
                }

                DSPrimaryButton(
                    title: "生成语音",
                    systemImage: "waveform.badge.plus",
                    isLoading: viewModel.isGenerating,
                    loadingText: viewModel.progressStatusText.isEmpty ? "正在合成…" : viewModel.progressStatusText,
                    isDisabled: viewModel.trimmedCharacterCount == 0
                ) {
                    isTextEditorFocused = false
                    viewModel.generate(using: appState)
                }
            }
            .padding(.horizontal, DS.Space.lg)
            .padding(.top, DS.Space.md)
            .padding(.bottom, DS.Space.md)
            .background(DS.ColorToken.background.opacity(0.96))
        }
    }
}
