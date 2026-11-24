import SwiftUI
import UIKit

/// 语音详情与原文同步阅读播放页（深层页隐藏 TabBar，严格遵循红线）
struct AudioPlayerDetailView: View {
    let item: GeneratedSpeechItem

    @EnvironmentObject private var appState: AppState
    @EnvironmentObject private var libraryStore: SpeechLibraryStore
    @EnvironmentObject private var audioPlayer: AudioPlayerManager
    @Environment(\.colorScheme) private var scheme

    @State private var readerFontSize: CGFloat = 16
    @State private var isScrubbing: Bool = false
    @State private var scrubTime: TimeInterval = 0
    @State private var showSpeedPopover: Bool = false
    /// 用户主动手动滑屏浏览原文时暂时让出控制权，不与用户抢滚动
    @State private var isUserBrowsing: Bool = false
    /// 一次性预计算的原文加权时间轴，避免每 100ms 重复切词
    @State private var timeline: TranscriptTimeline

    private let speedOptions: [Float] = [0.75, 1.0, 1.25, 1.5, 2.0]
    private let scrollAnchor = UnitPoint(x: 0.5, y: 0.36)

    init(item: GeneratedSpeechItem) {
        self.item = item
        self._timeline = State(initialValue: TranscriptTimeline(text: item.originalText))
    }

    private var liveItem: GeneratedSpeechItem {
        libraryStore.items.first(where: { $0.id == item.id }) ?? item
    }

    private var isCurrent: Bool {
        audioPlayer.isCurrentSpeechItem(item.id)
    }

    private var isPlaying: Bool {
        audioPlayer.isPlayingSpeechItem(item.id)
    }

    private var displayedTime: TimeInterval {
        if isScrubbing { return scrubTime }
        return isCurrent ? audioPlayer.currentTime : 0
    }

    private var displayedDuration: TimeInterval {
        let d = isCurrent ? audioPlayer.duration : liveItem.durationSeconds
        return max(0.1, d)
    }

    private var activeParagraphIndex: Int? {
        guard isCurrent && (isPlaying || displayedTime > 0.05) else { return nil }
        return timeline.segmentIndex(at: displayedTime, duration: displayedDuration)
    }

    var body: some View {
        ZStack {
            DS.ColorToken.background.ignoresSafeArea()

            VStack(spacing: 0) {
                ScrollViewReader { proxy in
                    ZStack(alignment: .bottomTrailing) {
                        ScrollView {
                            VStack(alignment: .leading, spacing: DS.Space.lg) {
                                metadataHeader
                                transcriptCard(proxy: proxy)
                            }
                            .padding(DS.Space.lg)
                            .padding(.bottom, DS.Space.xxl)
                        }
                        .simultaneousGesture(
                            DragGesture(minimumDistance: 14)
                                .onChanged { _ in
                                    if activeParagraphIndex != nil && !isUserBrowsing {
                                        withAnimation(DS.Motion.quick) {
                                            isUserBrowsing = true
                                        }
                                    }
                                }
                        )
                        .onChange(of: activeParagraphIndex) { _, newIndex in
                            guard let newIndex, !isUserBrowsing, !isScrubbing else { return }
                            scrollToSegment(newIndex, proxy: proxy, animated: true)
                        }
                        .onChange(of: isPlaying) { _, nowPlaying in
                            if nowPlaying, let idx = activeParagraphIndex, !isUserBrowsing {
                                scrollToSegment(idx, proxy: proxy, animated: true)
                            }
                        }
                        .onChange(of: isScrubbing) { _, scrubbing in
                            if !scrubbing, let idx = activeParagraphIndex {
                                scrollToSegment(idx, proxy: proxy, animated: true)
                            }
                        }

                        // 用户手动滑走浏览别处时，提供轻巧的“回到正在朗读”悬浮按钮
                        if isUserBrowsing, let activeIdx = activeParagraphIndex {
                            Button {
                                UIImpactFeedbackGenerator(style: .light).impactOccurred()
                                withAnimation(DS.Motion.quick) {
                                    isUserBrowsing = false
                                }
                                scrollToSegment(activeIdx, proxy: proxy, animated: true)
                            } label: {
                                HStack(spacing: DS.Space.xs) {
                                    Image(systemName: "waveform")
                                        .font(.system(size: 12, weight: .semibold))
                                    Text("回到正在朗读")
                                        .font(DS.Typography.caption(scheme))
                                        .fontWeight(.semibold)
                                }
                                .foregroundStyle(.white)
                                .padding(.horizontal, DS.Space.md)
                                .frame(height: 36)
                                .background(
                                    Capsule(style: .continuous)
                                        .fill(DS.ColorToken.accent)
                                        .shadow(color: .black.opacity(scheme == .dark ? 0.45 : 0.16), radius: 10, y: 4)
                                )
                            }
                            .buttonStyle(DSButtonStyle())
                            .padding(.trailing, DS.Space.lg)
                            .padding(.bottom, DS.Space.md)
                            .transition(.scale(scale: 0.92).combined(with: .opacity))
                        }
                    }
                }

                // 底部原生音频播放控制台（Safe Area 避让，LTR 进度条）
                playerControlDock
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .navigationTitle(liveItem.title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.hidden, for: .tabBar)
        .onAppear {
            appState.activePlayerDetailCount += 1
        }
        .onDisappear {
            appState.activePlayerDetailCount = max(0, appState.activePlayerDetailCount - 1)
        }
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
                Button {
                    libraryStore.toggleFavorite(id: liveItem.id)
                } label: {
                    Image(systemName: liveItem.isFavorite ? "star.fill" : "star")
                        .foregroundStyle(liveItem.isFavorite ? DS.ColorToken.warning : DS.ColorToken.textPrimary)
                }

                Menu {
                    Button {
                        appState.exportAudioFile(
                            wavURL: libraryStore.audioURL(for: liveItem),
                            title: liveItem.title,
                            formatOverride: .wav
                        )
                    } label: {
                        Label("导出 WAV 无损", systemImage: "square.and.arrow.up")
                    }

                    Button {
                        appState.exportAudioFile(
                            wavURL: libraryStore.audioURL(for: liveItem),
                            title: liveItem.title,
                            formatOverride: .m4a
                        )
                    } label: {
                        Label("导出 M4A 轻量", systemImage: "arrow.down.doc")
                    }

                    Button {
                        UIPasteboard.general.string = liveItem.originalText
                        appState.showToast("已复制全文", style: .success)
                    } label: {
                        Label("复制原文", systemImage: "doc.on.doc")
                    }
                } label: {
                    Image(systemName: "square.and.arrow.up")
                }
            }
        }
    }

    private func scrollToSegment(_ index: Int, proxy: ScrollViewProxy, animated: Bool) {
        if animated {
            withAnimation(.easeInOut(duration: 0.32)) {
                proxy.scrollTo(index, anchor: scrollAnchor)
            }
        } else {
            proxy.scrollTo(index, anchor: scrollAnchor)
        }
    }

    private func jumpToSegment(_ index: Int, proxy: ScrollViewProxy) {
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        let targetTime = timeline.startTime(forSegmentIndex: index, duration: displayedDuration)
        isUserBrowsing = false
        appState.playLibraryItem(liveItem, startingAt: targetTime)
        scrollToSegment(index, proxy: proxy, animated: true)
    }

    private var metadataHeader: some View {
        DSCard(padding: DS.Space.md) {
            VStack(alignment: .leading, spacing: DS.Space.sm) {
                HStack(spacing: DS.Space.sm) {
                    DSBadge(
                        text: liveItem.voiceName,
                        tint: DS.ColorToken.accent,
                        background: DS.ColorToken.accent.opacity(0.10)
                    )
                    DSBadge(text: liveItem.modelName)
                    Spacer(minLength: 0)
                    Text(liveItem.formattedFileSize)
                        .font(DS.Typography.caption(scheme))
                        .monospacedDigit()
                        .foregroundStyle(DS.ColorToken.textTertiary)
                }

                HStack(spacing: DS.Space.md) {
                    Text("语言：\(liveItem.languageName)")
                    Text("·")
                    Text("\(liveItem.originalText.count) 字")
                        .monospacedDigit()
                    if liveItem.chunkCount > 1 {
                        Text("·")
                        Text("\(liveItem.chunkCount) 段拼接")
                            .monospacedDigit()
                    }
                }
                .font(DS.Typography.caption(scheme))
                .foregroundStyle(DS.ColorToken.textSecondary)

                if let style = liveItem.styleInstruction, !style.isEmpty {
                    Text("语气：\(style)")
                        .font(DS.Typography.caption(scheme))
                        .foregroundStyle(DS.ColorToken.textSecondary)
                }
            }
        }
    }

    private func transcriptCard(proxy: ScrollViewProxy) -> some View {
        DSCard(padding: DS.Space.lg) {
            VStack(alignment: .leading, spacing: DS.Space.md) {
                HStack {
                    Text("生成原文")
                        .font(DS.Typography.title(scheme))
                        .foregroundStyle(DS.ColorToken.textPrimary)

                    Spacer(minLength: 0)

                    HStack(spacing: DS.Space.xs) {
                        Button {
                            readerFontSize = max(14, readerFontSize - 2)
                        } label: {
                            Text("A-")
                                .font(DS.Typography.caption(scheme))
                                .foregroundStyle(DS.ColorToken.textPrimary)
                                .frame(width: 36, height: 32)
                                .background(
                                    RoundedRectangle(cornerRadius: DS.Radius.sm, style: .continuous)
                                        .fill(DS.ColorToken.surfaceSecondary)
                                )
                        }
                        .buttonStyle(DSButtonStyle())

                        Button {
                            readerFontSize = min(24, readerFontSize + 2)
                        } label: {
                            Text("A+")
                                .font(DS.Typography.caption(scheme))
                                .foregroundStyle(DS.ColorToken.textPrimary)
                                .frame(width: 36, height: 32)
                                .background(
                                    RoundedRectangle(cornerRadius: DS.Radius.sm, style: .continuous)
                                        .fill(DS.ColorToken.surfaceSecondary)
                                )
                        }
                        .buttonStyle(DSButtonStyle())

                        Button {
                            UIPasteboard.general.string = liveItem.originalText
                            appState.showToast("已复制原文", style: .success)
                        } label: {
                            Image(systemName: "doc.on.doc")
                                .font(.system(size: 13))
                                .foregroundStyle(DS.ColorToken.textPrimary)
                                .frame(width: 36, height: 32)
                                .background(
                                    RoundedRectangle(cornerRadius: DS.Radius.sm, style: .continuous)
                                        .fill(DS.ColorToken.surfaceSecondary)
                                )
                        }
                        .buttonStyle(DSButtonStyle())
                    }
                }

                DSHairlineDivider()

                // 独立 Equatable 视图：仅在 activeParagraphIndex 或字号变化时更新，彻底隔绝 100ms 进度刷新
                TranscriptSegmentsList(
                    segments: timeline.segments,
                    activeIndex: activeParagraphIndex,
                    fontSize: readerFontSize,
                    onTapSegment: { idx in
                        jumpToSegment(idx, proxy: proxy)
                    },
                    onCopySegment: { text in
                        UIPasteboard.general.string = text
                        appState.showToast("已复制该段原文", style: .success)
                    }
                )
                .equatable()
            }
        }
    }

    private var playerControlDock: some View {
        VStack(spacing: DS.Space.md) {
            DSHairlineDivider()

            VStack(spacing: DS.Space.xs) {
                Slider(
                    value: Binding(
                        get: { displayedTime },
                        set: { newVal in
                            scrubTime = newVal
                        }
                    ),
                    in: 0...displayedDuration,
                    onEditingChanged: { editing in
                        isScrubbing = editing
                        if !editing {
                            isUserBrowsing = false
                            if !isCurrent {
                                appState.playLibraryItem(liveItem, startingAt: scrubTime)
                            } else {
                                audioPlayer.seek(to: scrubTime)
                            }
                        }
                    }
                )
                .tint(DS.ColorToken.accent)
                .environment(\.layoutDirection, .leftToRight)

                HStack {
                    Text(GeneratedSpeechItem.formatTime(displayedTime))
                    Spacer()
                    Text(GeneratedSpeechItem.formatTime(displayedDuration))
                }
                .font(DS.Typography.caption(scheme))
                .monospacedDigit()
                .foregroundStyle(DS.ColorToken.textSecondary)
            }
            .padding(.horizontal, DS.Space.lg)

            HStack(spacing: DS.Space.xl) {
                Button {
                    UIImpactFeedbackGenerator(style: .light).impactOccurred()
                    showSpeedPopover.toggle()
                } label: {
                    Text(formatSpeedLabel(audioPlayer.playbackRate))
                        .font(DS.Typography.caption(scheme))
                        .monospacedDigit()
                        .fontWeight(.semibold)
                        .foregroundStyle(DS.ColorToken.textPrimary)
                        .frame(width: DS.Touch.minTarget, height: DS.Touch.minTarget)
                        .background(
                            RoundedRectangle(cornerRadius: DS.Radius.sm, style: .continuous)
                                .fill(DS.ColorToken.surfaceSecondary)
                        )
                }
                .buttonStyle(DSButtonStyle())
                .accessibilityLabel("切换播放倍速")
                .popover(isPresented: $showSpeedPopover, attachmentAnchor: .rect(.bounds), arrowEdge: .bottom) {
                    speedPickerPopover
                        .presentationCompactAdaptation(.popover)
                        .preferredColorScheme(appState.appearanceMode.colorScheme)
                }

                DSIconButton(
                    systemImage: "gobackward.10",
                    accessibilityLabel: "快退 10 秒",
                    tint: DS.ColorToken.textPrimary
                ) {
                    if isCurrent {
                        isUserBrowsing = false
                        audioPlayer.skip(by: -10)
                    }
                }

                Button {
                    UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                    if !isPlaying {
                        isUserBrowsing = false
                    }
                    appState.togglePlayLibraryItem(liveItem)
                } label: {
                    Image(systemName: isPlaying ? "pause.fill" : "play.fill")
                        .font(.system(size: 24, weight: .semibold))
                        .foregroundStyle(.white)
                        .frame(width: 60, height: 60)
                        .background(Circle().fill(DS.ColorToken.accent))
                }
                .buttonStyle(DSButtonStyle())
                .accessibilityLabel(isPlaying ? "暂停" : "播放")

                DSIconButton(
                    systemImage: "goforward.10",
                    accessibilityLabel: "快进 10 秒",
                    tint: DS.ColorToken.textPrimary
                ) {
                    if isCurrent {
                        isUserBrowsing = false
                        audioPlayer.skip(by: 10)
                    }
                }

                DSIconButton(
                    systemImage: "square.and.arrow.down",
                    accessibilityLabel: "导出音频文件",
                    tint: DS.ColorToken.accent,
                    background: DS.ColorToken.accent.opacity(0.10)
                ) {
                    appState.exportAudioFile(
                        wavURL: libraryStore.audioURL(for: liveItem),
                        title: liveItem.title
                    )
                }
            }
            .padding(.bottom, DS.Space.md)
        }
        .background(DS.ColorToken.surface)
    }

    private func formatSpeedLabel(_ rate: Float) -> String {
        let scaled = Int((rate * 100).rounded())
        if scaled % 10 == 0 {
            return String(format: "%.1fx", rate)
        }
        return String(format: "%.2fx", rate)
    }

    /// 紧凑居中对齐的倍速选择 Popover（固定宽度 104pt、所有选项严格居中、当前倍速以高亮胶囊标识）
    private var speedPickerPopover: some View {
        VStack(spacing: DS.Space.xs) {
            ForEach(speedOptions, id: \.self) { rate in
                let isSelected = abs(audioPlayer.playbackRate - rate) < 0.01
                Button {
                    UIImpactFeedbackGenerator(style: .light).impactOccurred()
                    audioPlayer.playbackRate = rate
                    showSpeedPopover = false
                } label: {
                    Text(formatSpeedLabel(rate))
                        .font(.system(size: 14, weight: isSelected ? .semibold : .regular))
                        .monospacedDigit()
                        .foregroundStyle(isSelected ? DS.ColorToken.accent : DS.ColorToken.textPrimary)
                        .frame(width: 88, height: 38)
                        .background(
                            RoundedRectangle(cornerRadius: DS.Radius.sm, style: .continuous)
                                .fill(isSelected ? DS.ColorToken.accent.opacity(0.12) : Color.clear)
                        )
                        .contentShape(Rectangle())
                }
                .buttonStyle(DSButtonStyle())
            }
        }
        .padding(DS.Space.sm)
        .background(DS.ColorToken.surface)
    }
}

// MARK: - 零重排、纯 GPU 合成动效的原文段落列表

private struct TranscriptSegmentsList: View, Equatable {
    let segments: [TranscriptSegment]
    let activeIndex: Int?
    let fontSize: CGFloat
    let onTapSegment: (Int) -> Void
    let onCopySegment: (String) -> Void

    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.segments == rhs.segments
            && lhs.activeIndex == rhs.activeIndex
            && lhs.fontSize == rhs.fontSize
    }

    var body: some View {
        let hasActive = activeIndex != nil
        VStack(alignment: .leading, spacing: DS.Space.xs) {
            ForEach(segments) { segment in
                TranscriptSegmentRow(
                    text: segment.text,
                    fontSize: fontSize,
                    isHighlighted: activeIndex == segment.id,
                    isDimmed: hasActive && activeIndex != segment.id,
                    onTap: { onTapSegment(segment.id) },
                    onCopy: { onCopySegment(segment.text) }
                )
                .equatable()
                .id(segment.id)
            }
        }
    }
}

/// 单段文段行：固定几何尺寸（恒定 padding 与字重）杜绝 CoreText 重排掉帧，全部过渡动效走纯 GPU opacity + transform
private struct TranscriptSegmentRow: View, Equatable {
    let text: String
    let fontSize: CGFloat
    let isHighlighted: Bool
    let isDimmed: Bool
    let onTap: () -> Void
    let onCopy: () -> Void

    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.text == rhs.text
            && lhs.fontSize == rhs.fontSize
            && lhs.isHighlighted == rhs.isHighlighted
            && lhs.isDimmed == rhs.isDimmed
    }

    var body: some View {
        Text(text)
            .font(.system(size: fontSize, weight: .regular))
            .lineSpacing(fontSize * 0.55)
            .foregroundStyle(DS.ColorToken.textPrimary)
            .opacity(isDimmed ? 0.48 : 1.0)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.leading, 14)
            .padding(.trailing, 12)
            .padding(.vertical, 10)
            .background(
                ZStack(alignment: .leading) {
                    RoundedRectangle(cornerRadius: DS.Radius.sm, style: .continuous)
                        .fill(DS.ColorToken.accent.opacity(0.11))
                        .opacity(isHighlighted ? 1.0 : 0.0)

                    Capsule(style: .continuous)
                        .fill(DS.ColorToken.accent)
                        .frame(width: 3)
                        .padding(.vertical, 8)
                        .padding(.leading, 4)
                        .opacity(isHighlighted ? 1.0 : 0.0)
                        .scaleEffect(y: isHighlighted ? 1.0 : 0.35, anchor: .center)
                }
            )
            .contentShape(Rectangle())
            .onTapGesture {
                onTap()
            }
            .contextMenu {
                Button {
                    onTap()
                } label: {
                    Label("从此处播放", systemImage: "play.fill")
                }

                Button {
                    onCopy()
                } label: {
                    Label("复制此段", systemImage: "doc.on.doc")
                }
            }
            .animation(.easeOut(duration: 0.24), value: isHighlighted)
            .animation(.easeOut(duration: 0.24), value: isDimmed)
    }
}
