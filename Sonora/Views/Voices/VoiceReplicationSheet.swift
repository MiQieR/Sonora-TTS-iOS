import SwiftUI
import UIKit

/// 声音复刻（音色克隆）创作弹窗：支持设备直录与本地音频导入、自动格式转换、手动波形裁剪、命名/标签/图标自定义及 A/B 试听
struct VoiceReplicationSheet: View {
    @EnvironmentObject private var appState: AppState
    @EnvironmentObject private var apiKeyStore: APIKeyStore
    @EnvironmentObject private var customVoiceStore: CustomVoiceStore
    @EnvironmentObject private var audioPlayer: AudioPlayerManager
    @Environment(\.dismiss) private var dismiss
    @Environment(\.appTheme) private var theme
    @Environment(\.openURL) private var openURL

    @StateObject private var recorder = VoiceAudioRecorder()

    private enum AudioSlot: String {
        case reference
        case consent
    }

    private enum StorageMode: String, CaseIterable, Identifiable {
        case cloudStateful
        case localStateless

        var id: String { rawValue }

        var title: String {
            switch self {
            case .cloudStateful: return "云端托管（1 年）"
            case .localStateless: return "临时密钥（7 天）"
            }
        }

        var storeRemotely: Bool {
            self == .cloudStateful
        }
    }

    private enum ABChannel: String, CaseIterable, Identifiable {
        case replicated
        case original

        var id: String { rawValue }
    }

    private struct ReplicatedVoiceDraft {
        let remote: RemoteVoiceResource
        let auditionWAV: Data?
        let auditionDuration: TimeInterval
        let sourceTrimmedWAV: Data
        let sampleScriptUsed: String?
        let previewKey: String
        let originalPreviewKey: String
        let storeRemotely: Bool
    }

    // 音频槽位状态：参考音频 + 授权声明音频
    @State private var activeRecordingSlot: AudioSlot?
    @State private var loadingSlot: AudioSlot?
    @State private var preparingPreviewSlot: AudioSlot?

    @State private var referenceAsset: ImportedAudioAssetInfo?
    @State private var referenceTrimStart: TimeInterval = 0
    @State private var referenceTrimEnd: TimeInterval = 0

    @State private var selectedLanguageCode: String = "zh-CN"
    @State private var consentAsset: ImportedAudioAssetInfo?
    @State private var consentTrimStart: TimeInterval = 0
    @State private var consentTrimEnd: TimeInterval = 0

    // 音色档案配置
    @State private var voiceName: String = ""
    @State private var tags: [String] = []
    @State private var selectedIconSymbol: String? = "mic.fill"
    @State private var selectedIconPaletteIndex: Int? = 0
    @State private var storageMode: StorageMode = .cloudStateful
    @State private var sampleScript: String = ""

    // 生成状态与草稿
    @State private var isGenerating: Bool = false
    @State private var statusText: String = ""
    @State private var errorMessage: String?
    @State private var errorHint: String?
    @State private var draftResult: ReplicatedVoiceDraft?
    @State private var abSelection: ABChannel = .replicated
    @State private var didSaveDraft: Bool = false

    // 跟踪临时录音/导入文件以便关闭页面时清理
    @State private var stagedTempURLs: [URL] = []

    private var currentConsentStatement: VoiceReplicationConsentStatement {
        VoiceReplicationConsentCatalog.statement(for: selectedLanguageCode)
    }

    private var referenceTrimDuration: TimeInterval {
        max(0, referenceTrimEnd - referenceTrimStart)
    }

    private var consentTrimDuration: TimeInterval {
        max(0, consentTrimEnd - consentTrimStart)
    }

    private var isReferenceReady: Bool {
        referenceAsset != nil && referenceTrimDuration >= VoiceReplicationConsentCatalog.minimumAudioSeconds
    }

    private var isConsentReady: Bool {
        consentAsset != nil && consentTrimDuration >= VoiceReplicationConsentCatalog.minimumAudioSeconds
    }

    private var canSubmitReplication: Bool {
        apiKeyStore.hasEnabledKey
            && isReferenceReady
            && isConsentReady
            && !recorder.isRecording
            && loadingSlot == nil
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: DS.Space.md) {
                    if !apiKeyStore.hasEnabledKey {
                        missingKeyCard
                    }

                    requirementsBanner
                    referenceAudioCard
                    consentAudioCard
                    voiceProfileCard
                    sampleScriptAndStorageCard

                    if let errorMessage {
                        errorCard(message: errorMessage, hint: errorHint)
                    }

                    if let draft = draftResult {
                        replicatedResultCard(draft)
                    }
                }
                .padding(.horizontal, DS.Space.lg)
                .padding(.top, DS.Space.md)
                .padding(.bottom, DS.Space.xl)
            }
            .scrollDismissesKeyboard(.interactively)
            .background { StudioAmbientBackground() }
            .navigationTitle("声音复刻")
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
                recorder.cancelRecording()
                appState.stopVoicePreview()
                cleanupUnsavedDraftIfNeeded()
                cleanupStagedTempFiles()
            }
        }
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
    }

    // MARK: - Cards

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

    private var requirementsBanner: some View {
        let palette = theme.palette
        let warm = theme.usesWarmPaperStyle
        return HStack(alignment: .top, spacing: DS.Space.sm) {
            Image(systemName: "info.circle.fill")
                .font(.subheadline)
                .foregroundStyle(warm ? palette.brandPrimary : palette.accent)
                .padding(.top, 1)
            Text("需同一位成年说话人的真实干声录音（Gemini API 付费层级 Tier 1+）。导入的 MP3 / M4A / WAV 等音频会自动转换为 24kHz 单声道 WAV。")
                .font(.caption)
                .foregroundStyle(palette.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(DS.Space.md)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            warm ? palette.surface : palette.accentSurface.opacity(0.65),
            in: RoundedRectangle(cornerRadius: DS.Radius.md, style: .continuous)
        )
        .overlay {
            RoundedRectangle(cornerRadius: DS.Radius.md, style: .continuous)
                .strokeBorder(palette.hairline, lineWidth: palette.cardBorderWidth)
        }
    }

    private var referenceAudioCard: some View {
        let palette = theme.palette
        return DSCard {
            VStack(alignment: .leading, spacing: DS.Space.md) {
                HStack(spacing: DS.Space.sm) {
                    StudioPanelTitle(title: "1. 参考音频", symbol: "waveform")
                    Spacer(minLength: 0)
                    slotStatusBadge(isReady: isReferenceReady, duration: referenceTrimDuration)
                }

                Text("录制或上传 10–30 秒清晰自然朗读的本人干声，尽量避免背景音乐、混响或多人重叠。")
                    .font(.caption)
                    .foregroundStyle(palette.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)

                if recorder.isRecording && activeRecordingSlot == .reference {
                    liveRecordingPanel(
                        slot: .reference,
                        guidance: "建议录制 10–30 秒自然朗读（最长 60 秒）"
                    )
                } else {
                    sourceActionButtons(for: .reference, recordTitle: "直接录制", uploadTitle: "上传音频")
                }

                if recorder.permissionDenied && activeRecordingSlot == .reference {
                    microphonePermissionCard
                }

                if loadingSlot == .reference {
                    HStack(spacing: DS.Space.sm) {
                        ProgressView().controlSize(.small)
                        Text("正在解析音频与提取波形…")
                            .font(.caption)
                            .foregroundStyle(palette.textSecondary)
                    }
                    .padding(.vertical, DS.Space.xs)
                } else if let asset = referenceAsset {
                    AudioTrimEditorView(
                        asset: asset,
                        trimStart: $referenceTrimStart,
                        trimEnd: $referenceTrimEnd,
                        recommendedRange: VoiceReplicationConsentCatalog.recommendedReferenceMinSeconds...VoiceReplicationConsentCatalog.recommendedReferenceMaxSeconds,
                        maxSelectionDuration: VoiceReplicationConsentCatalog.maximumReferenceSeconds,
                        isPlayingPreview: audioPlayer.isPlayingPreviewAudio("rep_trim_reference"),
                        isPreparingPreview: preparingPreviewSlot == .reference,
                        onTogglePreview: { toggleTrimPreview(for: .reference) },
                        onClear: { clearSlot(.reference) }
                    )
                }
            }
        }
    }

    private var consentAudioCard: some View {
        let palette = theme.palette
        let warm = theme.usesWarmPaperStyle

        return DSCard {
            VStack(alignment: .leading, spacing: DS.Space.md) {
                HStack(spacing: DS.Space.sm) {
                    StudioPanelTitle(title: "2. 授权声明录音", symbol: "checkmark.seal")
                    Spacer(minLength: 0)
                    slotStatusBadge(isReady: isConsentReady, duration: consentTrimDuration)
                }

                // 语言选择（默认简体中文，内置 Gemini Developer API 全部 30 种官方语言）
                HStack(spacing: DS.Space.sm) {
                    Text("声明语言")
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(palette.textPrimary)
                        .fixedSize(horizontal: true, vertical: false)
                    Spacer(minLength: DS.Space.sm)
                    Menu {
                        ForEach(VoiceReplicationConsentCatalog.statements) { item in
                            Button {
                                selectedLanguageCode = item.languageCode
                            } label: {
                                if item.languageCode == selectedLanguageCode {
                                    Label(item.languageDisplayName, systemImage: "checkmark")
                                } else {
                                    Text(item.languageDisplayName)
                                }
                            }
                        }
                    } label: {
                        HStack(spacing: 4) {
                            Text(currentConsentStatement.languageDisplayName)
                                .font(.subheadline.weight(.medium))
                                .lineLimit(1)
                            Image(systemName: "chevron.up.chevron.down")
                                .font(.caption2.weight(.semibold))
                        }
                        .foregroundStyle(warm ? palette.brandPrimary : palette.accent)
                        .fixedSize(horizontal: true, vertical: false)
                    }
                }

                // 官方逐字声明提词卡
                VStack(alignment: .leading, spacing: DS.Space.sm) {
                    HStack {
                        Label("请由同一说话人一字不差地朗读", systemImage: "quote.opening")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(warm ? palette.brandPrimary : palette.accent)
                        Spacer()
                        Button {
                            UIPasteboard.general.string = currentConsentStatement.statement
                            appState.showToast("已复制授权声明文本", style: .success)
                        } label: {
                            Label("复制", systemImage: "doc.on.doc")
                                .font(.caption.weight(.medium))
                        }
                    }

                    Text("“\(currentConsentStatement.statement)”")
                        .font(.body.weight(.semibold))
                        .foregroundStyle(palette.textPrimary)
                        .lineSpacing(5)
                        .fixedSize(horizontal: false, vertical: true)
                        .textSelection(.enabled)

                    Text("Gemini API 官方逐字授权声明（\(currentConsentStatement.languageCode)），漏字或改词将导致云端声纹核验失败。")
                        .font(.caption2)
                        .foregroundStyle(palette.textTertiary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(DS.Space.md)
                .background(palette.surfaceSecondary, in: RoundedRectangle(cornerRadius: DS.Radius.md, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: DS.Radius.md, style: .continuous)
                        .strokeBorder(
                            (warm ? palette.brandPrimary : palette.accent).opacity(0.24),
                            lineWidth: palette.cardBorderWidth
                        )
                }

                if recorder.isRecording && activeRecordingSlot == .consent {
                    liveRecordingPanel(
                        slot: .consent,
                        guidance: "请清晰、匀速逐字朗读上方声明（最长 30 秒）"
                    )
                } else {
                    sourceActionButtons(for: .consent, recordTitle: "录制声明", uploadTitle: "上传声明音频")
                }

                if recorder.permissionDenied && activeRecordingSlot == .consent {
                    microphonePermissionCard
                }

                if loadingSlot == .consent {
                    HStack(spacing: DS.Space.sm) {
                        ProgressView().controlSize(.small)
                        Text("正在解析授权音频与提取波形…")
                            .font(.caption)
                            .foregroundStyle(palette.textSecondary)
                    }
                    .padding(.vertical, DS.Space.xs)
                } else if let asset = consentAsset {
                    AudioTrimEditorView(
                        asset: asset,
                        trimStart: $consentTrimStart,
                        trimEnd: $consentTrimEnd,
                        recommendedRange: nil,
                        maxSelectionDuration: VoiceReplicationConsentCatalog.maximumConsentSeconds,
                        isPlayingPreview: audioPlayer.isPlayingPreviewAudio("rep_trim_consent"),
                        isPreparingPreview: preparingPreviewSlot == .consent,
                        onTogglePreview: { toggleTrimPreview(for: .consent) },
                        onClear: { clearSlot(.consent) }
                    )
                }
            }
        }
    }

    private var voiceProfileCard: some View {
        let palette = theme.palette
        let trimmedName = voiceName.trimmingCharacters(in: .whitespacesAndNewlines)

        return DSCard {
            VStack(alignment: .leading, spacing: DS.Space.md) {
                StudioPanelTitle(title: "3. 音色档案", symbol: CustomVoiceSourceKind.replicated.symbolName)

                HStack(spacing: DS.Space.md) {
                    VoiceArtwork(
                        voiceName: trimmedName.isEmpty ? "复刻音色" : trimmedName,
                        sourceKind: .replicated,
                        customIconSymbol: selectedIconSymbol,
                        customIconPaletteIndex: selectedIconPaletteIndex
                    )
                    .frame(width: 52, height: 52)

                    VStack(alignment: .leading, spacing: DS.Space.xs) {
                        Text("音色名称")
                            .font(.caption.weight(.medium))
                            .foregroundStyle(palette.textSecondary)
                        TextField("例如：我的播客声线、旁白原声", text: $voiceName)
                            .textFieldStyle(.roundedBorder)
                    }
                }

                DSHairlineDivider()

                VoiceTagsEditorView(tags: $tags)

                DSHairlineDivider()

                VoiceIconPickerView(
                    voiceName: trimmedName.isEmpty ? "复刻音色" : trimmedName,
                    sourceKind: .replicated,
                    selectedSymbol: $selectedIconSymbol,
                    selectedPaletteIndex: $selectedIconPaletteIndex
                )
            }
        }
    }

    private var sampleScriptAndStorageCard: some View {
        let palette = theme.palette
        let workspaceText = appState.currentWorkspaceText.trimmingCharacters(in: .whitespacesAndNewlines)

        return DSCard(padding: DS.Space.md) {
            VStack(alignment: .leading, spacing: DS.Space.md) {
                VStack(alignment: .leading, spacing: DS.Space.xs) {
                    Text("保存方式")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(palette.textPrimary)

                    Picker("保存方式", selection: $storageMode) {
                        ForEach(StorageMode.allCases) { mode in
                            Text(mode.title).tag(mode)
                        }
                    }
                    .pickerStyle(.segmented)

                    Text(
                        storageMode == .cloudStateful
                            ? "推荐：由 Google 项目托管持久化 Voice ID（voice_…），活跃使用自动续期 1 年，计入 200 个项目配额。"
                            : "零云端声纹留存：仅返回加密临时密钥（voicekey_…）存于本机，固定 7 天后失效，不占用 200 配额。"
                    )
                    .font(.caption)
                    .foregroundStyle(palette.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                }

                DSHairlineDivider()

                VStack(alignment: .leading, spacing: DS.Space.sm) {
                    HStack {
                        Text("复刻后试听台词（可选）")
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

                    TextField("留空时自动用复刻声线朗读一句试听样句；填写后用新声朗读此句", text: $sampleScript, axis: .vertical)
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
    }

    private func errorCard(message: String, hint: String?) -> some View {
        let palette = theme.palette
        return DSCard(padding: DS.Space.md) {
            VStack(alignment: .leading, spacing: DS.Space.xs) {
                HStack(alignment: .top, spacing: DS.Space.sm) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundStyle(palette.danger)
                    Text(message)
                        .font(.caption)
                        .foregroundStyle(palette.textPrimary)
                        .textSelection(.enabled)
                }
                if let hint, !hint.isEmpty {
                    Text(hint)
                        .font(.caption)
                        .foregroundStyle(palette.textSecondary)
                        .padding(.leading, 24)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func replicatedResultCard(_ draft: ReplicatedVoiceDraft) -> some View {
        let palette = theme.palette
        let warm = theme.usesWarmPaperStyle
        let activeKey = abSelection == .replicated ? draft.previewKey : draft.originalPreviewKey
        let isPlayingActive = audioPlayer.isPlayingPreviewAudio(activeKey)
        let displayTitle = voiceName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? "复刻音色"
            : voiceName.trimmingCharacters(in: .whitespacesAndNewlines)

        return DSCard {
            VStack(alignment: .leading, spacing: DS.Space.md) {
                HStack(spacing: DS.Space.md) {
                    VoiceArtwork(
                        voiceName: displayTitle,
                        sourceKind: .replicated,
                        customIconSymbol: selectedIconSymbol,
                        customIconPaletteIndex: selectedIconPaletteIndex
                    )
                    .frame(width: 46, height: 46)

                    VStack(alignment: .leading, spacing: 2) {
                        Text("复刻完成 · A/B 试听")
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

                    Button {
                        if isPlayingActive {
                            appState.stopVoicePreview()
                        } else {
                            playDraftChannel(abSelection, draft: draft)
                        }
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: isPlayingActive ? "stop.fill" : "play.fill")
                                .font(.caption.weight(.semibold))
                                .frame(width: 12)
                            Text(isPlayingActive ? "停止" : "试听")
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

                Picker("对比声道", selection: $abSelection) {
                    Text("复刻新声").tag(ABChannel.replicated)
                    Text("原始参考音频").tag(ABChannel.original)
                }
                .pickerStyle(.segmented)
                .onChange(of: abSelection) { _, newValue in
                    playDraftChannel(newValue, draft: draft)
                }

                DSHairlineDivider()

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
        VStack(spacing: DS.Space.xs) {
            DSPrimaryButton(
                title: draftResult == nil ? "开始复刻音色" : "重新复刻音色",
                systemImage: CustomVoiceSourceKind.replicated.symbolName,
                isLoading: isGenerating,
                loadingText: statusText.isEmpty ? "正在复刻声线…" : statusText,
                isDisabled: !canSubmitReplication
            ) {
                startReplication()
            }
        }
        .padding(.horizontal, DS.Space.lg)
        .padding(.vertical, DS.Space.sm)
        .background(theme.palette.background)
        .overlay(alignment: .top) { DSHairlineDivider() }
    }

    // MARK: - Subviews

    private func slotStatusBadge(isReady: Bool, duration: TimeInterval) -> some View {
        let palette = theme.palette
        return DSBadge(
            text: isReady ? String(format: "已选 %.1fs", duration) : "待提供",
            tint: isReady ? palette.success : palette.textTertiary,
            background: isReady ? palette.success.opacity(0.14) : palette.surfaceSecondary
        )
        .monospacedDigit()
    }

    private func sourceActionButtons(for slot: AudioSlot, recordTitle: String, uploadTitle: String) -> some View {
        let palette = theme.palette
        let warm = theme.usesWarmPaperStyle
        let disabled = recorder.isRecording || loadingSlot != nil || isGenerating

        return HStack(spacing: DS.Space.sm) {
            Button {
                UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                beginRecording(for: slot)
            } label: {
                Label(recordTitle, systemImage: "mic.fill")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(warm ? palette.brandPrimary : palette.accent)
                    .frame(maxWidth: .infinity, minHeight: DS.Touch.minTarget)
                    .background(
                        warm ? palette.brandBadgeBackground : palette.accentSurface,
                        in: RoundedRectangle(cornerRadius: DS.Radius.md, style: .continuous)
                    )
                    .overlay {
                        RoundedRectangle(cornerRadius: DS.Radius.md, style: .continuous)
                            .strokeBorder(
                                (warm ? palette.brandPrimary : palette.accent).opacity(0.25),
                                lineWidth: palette.cardBorderWidth
                            )
                    }
            }
            .buttonStyle(DSButtonStyle(isDisabled: disabled))
            .disabled(disabled)

            Button {
                UIImpactFeedbackGenerator(style: .light).impactOccurred()
                pickAudioFile(for: slot)
            } label: {
                Label(uploadTitle, systemImage: "folder.badge.plus")
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(palette.textPrimary)
                    .frame(maxWidth: .infinity, minHeight: DS.Touch.minTarget)
                    .background(
                        palette.surfaceSecondary,
                        in: RoundedRectangle(cornerRadius: DS.Radius.md, style: .continuous)
                    )
                    .overlay {
                        RoundedRectangle(cornerRadius: DS.Radius.md, style: .continuous)
                            .strokeBorder(palette.hairline, lineWidth: palette.cardBorderWidth)
                    }
            }
            .buttonStyle(DSButtonStyle(isDisabled: disabled))
            .disabled(disabled)
        }
    }

    private func liveRecordingPanel(slot: AudioSlot, guidance: String) -> some View {
        let palette = theme.palette

        return VStack(alignment: .leading, spacing: DS.Space.sm) {
            HStack {
                HStack(spacing: 6) {
                    Circle()
                        .fill(palette.danger)
                        .frame(width: 9, height: 9)
                    Text("正在录音")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(palette.danger)
                }
                Spacer()
                Text(AudioTrimEditorView.formatPreciseTime(recorder.elapsedTime))
                    .font(.system(.subheadline, design: .monospaced).weight(.semibold))
                    .foregroundStyle(palette.textPrimary)
                    .monospacedDigit()
            }

            // 实时麦克风电平波形
            GeometryReader { geo in
                let bars = recorder.liveLevels
                let barCount = 44
                let spacing: CGFloat = 2.5
                let barWidth = max(2, (geo.size.width - spacing * CGFloat(barCount - 1)) / CGFloat(barCount))
                HStack(alignment: .center, spacing: spacing) {
                    ForEach(0..<barCount, id: \.self) { idx in
                        let offset = idx - (barCount - bars.count)
                        let level: CGFloat = (offset >= 0 && offset < bars.count) ? CGFloat(bars[offset]) : 0.08
                        Capsule()
                            .fill(offset >= 0 ? palette.danger.opacity(0.85) : palette.textTertiary.opacity(0.22))
                            .frame(width: barWidth, height: max(4, level * geo.size.height))
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
            }
            .frame(height: 44)

            HStack {
                Text(guidance)
                    .font(.caption2)
                    .foregroundStyle(palette.textSecondary)
                Spacer()
                Button {
                    recorder.cancelRecording()
                    activeRecordingSlot = nil
                } label: {
                    Text("取消")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(palette.textSecondary)
                        .padding(.horizontal, DS.Space.sm)
                        .frame(minHeight: 36)
                }
                .buttonStyle(.plain)

                Button {
                    UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                    finishRecording(for: slot)
                } label: {
                    Label("停止录制", systemImage: "stop.fill")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, DS.Space.md)
                        .frame(minHeight: 36)
                        .background(palette.danger, in: Capsule())
                }
                .buttonStyle(DSButtonStyle())
            }
        }
        .padding(DS.Space.md)
        .background(palette.danger.opacity(0.06), in: RoundedRectangle(cornerRadius: DS.Radius.md, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: DS.Radius.md, style: .continuous)
                .strokeBorder(palette.danger.opacity(0.32), lineWidth: 1)
        }
    }

    private var microphonePermissionCard: some View {
        let palette = theme.palette
        return HStack(spacing: DS.Space.sm) {
            Image(systemName: "mic.slash.fill")
                .foregroundStyle(palette.warning)
            Text("麦克风权限未开启，无法直接录音。")
                .font(.caption)
                .foregroundStyle(palette.textSecondary)
            Spacer()
            Button("去设置") {
                if let url = URL(string: UIApplication.openSettingsURLString) {
                    openURL(url)
                }
            }
            .font(.caption.weight(.semibold))
        }
        .padding(DS.Space.sm)
        .background(palette.surfaceSecondary, in: RoundedRectangle(cornerRadius: DS.Radius.sm, style: .continuous))
    }

    // MARK: - Audio Input & Trim Preview

    private func beginRecording(for slot: AudioSlot) {
        appState.stopVoicePreview()
        errorMessage = nil
        errorHint = nil
        activeRecordingSlot = slot
        let maxDuration = slot == .reference
            ? VoiceReplicationConsentCatalog.maximumReferenceSeconds
            : VoiceReplicationConsentCatalog.maximumConsentSeconds

        Task {
            let started = await recorder.startRecording(maxDuration: maxDuration) { autoStoppedURL in
                Task { @MainActor in
                    activeRecordingSlot = nil
                    loadAudioAsset(from: autoStoppedURL, for: slot)
                }
            }
            if !started {
                if let err = recorder.errorMessage {
                    errorMessage = err
                    errorHint = nil
                }
                if !recorder.permissionDenied {
                    activeRecordingSlot = nil
                }
            }
        }
    }

    private func finishRecording(for slot: AudioSlot) {
        activeRecordingSlot = nil
        guard let url = recorder.stopRecording() else { return }
        loadAudioAsset(from: url, for: slot)
    }

    private func pickAudioFile(for slot: AudioSlot) {
        appState.stopVoicePreview()
        errorMessage = nil
        errorHint = nil
        AudioDocumentPickerPresenter.shared.present { result in
            Task { @MainActor in
                guard let result else { return }
                switch result {
                case .success(let stagedURL):
                    loadAudioAsset(from: stagedURL, for: slot)
                case .failure(let error):
                    errorMessage = "读取音频文件失败：\(error.localizedDescription)"
                    errorHint = nil
                }
            }
        }
    }

    private func loadAudioAsset(from url: URL, for slot: AudioSlot) {
        stagedTempURLs.append(url)
        loadingSlot = slot
        Task {
            defer {
                if loadingSlot == slot {
                    loadingSlot = nil
                }
            }
            do {
                let info = try await VoiceAudioProcessor.inspectAudio(at: url)
                let maxDur = slot == .reference
                    ? VoiceReplicationConsentCatalog.maximumReferenceSeconds
                    : VoiceReplicationConsentCatalog.maximumConsentSeconds
                let defaultEnd: TimeInterval
                if slot == .reference && info.duration > VoiceReplicationConsentCatalog.recommendedReferenceMaxSeconds {
                    defaultEnd = VoiceReplicationConsentCatalog.recommendedReferenceMaxSeconds
                } else {
                    defaultEnd = min(info.duration, maxDur)
                }

                switch slot {
                case .reference:
                    referenceAsset = info
                    referenceTrimStart = 0
                    referenceTrimEnd = defaultEnd
                    if voiceName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        let baseName = url.deletingPathExtension().lastPathComponent
                        if !baseName.hasPrefix("Sonora_Voice") {
                            voiceName = String(baseName.prefix(16))
                        }
                    }
                case .consent:
                    consentAsset = info
                    consentTrimStart = 0
                    consentTrimEnd = defaultEnd
                }
                UINotificationFeedbackGenerator().notificationOccurred(.success)
            } catch {
                errorMessage = error.localizedDescription
                errorHint = nil
                UINotificationFeedbackGenerator().notificationOccurred(.error)
            }
        }
    }

    private func clearSlot(_ slot: AudioSlot) {
        appState.stopVoicePreview()
        switch slot {
        case .reference:
            referenceAsset = nil
            referenceTrimStart = 0
            referenceTrimEnd = 0
        case .consent:
            consentAsset = nil
            consentTrimStart = 0
            consentTrimEnd = 0
        }
    }

    private func toggleTrimPreview(for slot: AudioSlot) {
        let previewKey = "rep_trim_\(slot.rawValue)"
        if audioPlayer.isPlayingPreviewAudio(previewKey) {
            appState.stopVoicePreview()
            return
        }

        let asset = slot == .reference ? referenceAsset : consentAsset
        let start = slot == .reference ? referenceTrimStart : consentTrimStart
        let end = slot == .reference ? referenceTrimEnd : consentTrimEnd
        guard let asset else { return }

        preparingPreviewSlot = slot
        Task {
            defer {
                if preparingPreviewSlot == slot {
                    preparingPreviewSlot = nil
                }
            }
            do {
                let converted = try await VoiceAudioProcessor.convertToReplicationWAV(
                    sourceURL: asset.url,
                    trimStart: start,
                    trimEnd: end,
                    minimumDuration: 0.2
                )
                appState.toggleTransientSamplePreview(
                    key: previewKey,
                    wavData: converted.wavData,
                    title: slot == .reference ? "参考音频选区试听" : "授权声明选区试听"
                )
            } catch {
                appState.showToast("试听准备失败：\(error.localizedDescription)", style: .error)
            }
        }
    }

    // MARK: - Replication API Execution & Saving

    private func startReplication() {
        guard let refAsset = referenceAsset, let conAsset = consentAsset else { return }
        let keys = apiKeyStore.enabledKeysWithSecrets
        guard !keys.isEmpty else {
            errorMessage = GeminiTTSError.noEnabledKeys.localizedDescription
            errorHint = nil
            return
        }

        let previousDraft = draftResult
        let customScript = sampleScript.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanedName = voiceName.trimmingCharacters(in: .whitespacesAndNewlines)
        let effectiveName = cleanedName.isEmpty ? "我的复刻音色" : cleanedName
        let refStart = referenceTrimStart
        let refEnd = referenceTrimEnd
        let conStart = consentTrimStart
        let conEnd = consentTrimEnd
        let storeRemotely = storageMode.storeRemotely
        let baseURL = appState.customBaseURL
        let langCode = selectedLanguageCode

        appState.stopVoicePreview()
        errorMessage = nil
        errorHint = nil
        isGenerating = true
        statusText = "正在转换并裁剪为 24kHz 单声道 WAV…"

        Task {
            defer {
                isGenerating = false
                statusText = ""
            }
            do {
                let sourceConverted = try await VoiceAudioProcessor.convertToReplicationWAV(
                    sourceURL: refAsset.url,
                    trimStart: refStart,
                    trimEnd: refEnd,
                    minimumDuration: VoiceReplicationConsentCatalog.minimumAudioSeconds
                )
                let consentConverted = try await VoiceAudioProcessor.convertToReplicationWAV(
                    sourceURL: conAsset.url,
                    trimStart: conStart,
                    trimEnd: conEnd,
                    minimumDuration: VoiceReplicationConsentCatalog.minimumAudioSeconds
                )

                statusText = "正在提交声纹校验与复刻音色…"
                let request = VoiceReplicationRequest(
                    sourceAudioWAV: sourceConverted.wavData,
                    consentAudioWAV: consentConverted.wavData,
                    displayName: effectiveName,
                    storeRemotely: storeRemotely
                )

                let remote = try await appState.ttsClient.createReplicatedVoice(
                    request: request,
                    keys: keys,
                    baseURLString: baseURL,
                    onKeyAttempt: { keyID, status, errMsg in
                        Task { @MainActor in
                            apiKeyStore.recordResult(id: keyID, status: status, errorMessage: errMsg)
                        }
                    }
                )

                // 清理前一次未保存的有状态云端草稿
                if let previousDraft, !didSaveDraft, previousDraft.storeRemotely {
                    Task.detached {
                        try? await appState.ttsClient.deleteVoice(
                            voiceID: previousDraft.remote.id,
                            keys: keys,
                            preferredKeyID: previousDraft.remote.usedKeyID,
                            baseURLString: baseURL
                        )
                    }
                }

                // 若用户填写了试听台词，或云端未附带 sample_audio，立即用复刻新声合成一句试听
                var auditionWAV = remote.sampleAudioWAV
                var auditionDuration: TimeInterval = 0
                var scriptUsed: String? = customScript.isEmpty ? nil : customScript

                if !customScript.isEmpty || auditionWAV == nil {
                    let testSentence = customScript.isEmpty
                        ? VoiceReplicationConsentCatalog.defaultAuditionScript(for: langCode)
                        : customScript
                    statusText = "正在合成复刻声线试听…"
                    let synthRequest = TTSRequestPayload(
                        text: testSentence,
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
                        scriptUsed = testSentence
                    }
                }

                if auditionWAV == nil {
                    auditionWAV = sourceConverted.wavData
                    auditionDuration = sourceConverted.duration
                } else if auditionDuration == 0, let wav = auditionWAV {
                    auditionDuration = AudioCodec.extractPCM(from: wav, mimeType: "audio/wav").durationSeconds
                }

                let previewKey = "rep_new_\(remote.id)"
                let origKey = "rep_orig_\(remote.id)"
                didSaveDraft = false
                abSelection = .replicated
                if voiceName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    voiceName = remote.displayName ?? effectiveName
                }

                let draft = ReplicatedVoiceDraft(
                    remote: remote,
                    auditionWAV: auditionWAV,
                    auditionDuration: auditionDuration,
                    sourceTrimmedWAV: sourceConverted.wavData,
                    sampleScriptUsed: scriptUsed,
                    previewKey: previewKey,
                    originalPreviewKey: origKey,
                    storeRemotely: storeRemotely
                )
                draftResult = draft
                UINotificationFeedbackGenerator().notificationOccurred(.success)
                playDraftChannel(.replicated, draft: draft)
            } catch {
                errorMessage = error.localizedDescription
                errorHint = GeminiTTSClient.replicationFailureHint(for: error.localizedDescription)
                UINotificationFeedbackGenerator().notificationOccurred(.error)
            }
        }
    }

    private func playDraftChannel(_ channel: ABChannel, draft: ReplicatedVoiceDraft) {
        switch channel {
        case .replicated:
            guard let wav = draft.auditionWAV else {
                appState.showToast("当前草稿暂无可试听音频", style: .info)
                return
            }
            appState.toggleTransientSamplePreview(
                key: draft.previewKey,
                wavData: wav,
                title: voiceName.isEmpty ? "复刻声线试听" : voiceName
            )
        case .original:
            appState.toggleTransientSamplePreview(
                key: draft.originalPreviewKey,
                wavData: draft.sourceTrimmedWAV,
                title: "原始参考音频"
            )
        }
    }

    private func saveDraft(_ draft: ReplicatedVoiceDraft, openWorkspaceAfter: Bool) {
        let finalName = voiceName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? "我的复刻音色"
            : voiceName.trimmingCharacters(in: .whitespacesAndNewlines)

        do {
            let saved = try customVoiceStore.addVoice(
                remoteVoiceID: draft.remote.id,
                displayName: finalName,
                sourceKind: .replicated,
                prompt: nil,
                baseVoiceID: nil,
                baseVoiceDisplayName: nil,
                genderHint: draft.remote.gender,
                languageCode: selectedLanguageCode,
                modelID: draft.remote.model ?? GeminiTTSModel.flash38.rawValue,
                sampleAudioData: draft.auditionWAV ?? draft.sourceTrimmedWAV,
                sampleScript: draft.sampleScriptUsed,
                boundKeyID: draft.remote.usedKeyID,
                boundKeyLabel: draft.remote.usedKeyLabel,
                expireTime: draft.remote.expireTime,
                tags: tags,
                customIconSymbol: selectedIconSymbol,
                customIconPaletteIndex: selectedIconPaletteIndex
            )
            didSaveDraft = true
            appState.stopVoicePreview()
            UINotificationFeedbackGenerator().notificationOccurred(.success)
            dismiss()
            if openWorkspaceAfter {
                appState.applyVoiceToWorkspace(.custom(saved))
                appState.showToast("已保存复刻音色「\(saved.displayName)」并应用到工作台", style: .success)
            } else {
                appState.showToast("已保存复刻音色「\(saved.displayName)」", style: .success)
            }
        } catch {
            errorMessage = "保存失败：\(error.localizedDescription)"
            errorHint = nil
        }
    }

    private func cleanupUnsavedDraftIfNeeded() {
        guard let draft = draftResult, !didSaveDraft, draft.storeRemotely else { return }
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

    private func cleanupStagedTempFiles() {
        let fm = FileManager.default
        for url in stagedTempURLs {
            try? fm.removeItem(at: url)
        }
        stagedTempURLs.removeAll()
    }
}
