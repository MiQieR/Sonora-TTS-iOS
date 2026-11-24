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

    private let speedOptions: [Float] = [0.75, 1.0, 1.25, 1.5, 2.0]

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

    /// 将原文按段落拆解，结合当前播放进度计算近似朗读段落高亮
    private var paragraphs: [String] {
        let raw = liveItem.originalText
            .components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
        return raw.isEmpty ? [liveItem.originalText] : raw
    }

    private var activeParagraphIndex: Int? {
        guard isCurrent && (isPlaying || displayedTime > 0.05) else { return nil }
        let totalChars = max(1, paragraphs.reduce(0) { $0 + $1.count })
        let progress = min(1.0, max(0.0, displayedTime / displayedDuration))
        let targetCharOffset = Int(Double(totalChars) * progress)
        var running = 0
        for (idx, p) in paragraphs.enumerated() {
            running += p.count
            if targetCharOffset <= running {
                return idx
            }
        }
        return paragraphs.count - 1
    }

    var body: some View {
        ZStack {
            DS.ColorToken.background.ignoresSafeArea()

            VStack(spacing: 0) {
                // 原文阅读滚动区
                ScrollView {
                    VStack(alignment: .leading, spacing: DS.Space.lg) {
                        metadataHeader
                        transcriptCard
                    }
                    .padding(DS.Space.lg)
                    .padding(.bottom, DS.Space.xl)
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

    private var transcriptCard: some View {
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

                VStack(alignment: .leading, spacing: DS.Space.md) {
                    ForEach(Array(paragraphs.enumerated()), id: \.offset) { index, paragraph in
                        let highlighted = activeParagraphIndex == index
                        Text(paragraph)
                            .font(.system(size: readerFontSize, weight: highlighted ? .medium : .regular))
                            .lineSpacing(readerFontSize * 0.55)
                            .foregroundStyle(
                                highlighted
                                    ? DS.ColorToken.textPrimary
                                    : (activeParagraphIndex == nil ? DS.ColorToken.textPrimary : DS.ColorToken.textSecondary)
                            )
                            .padding(.horizontal, highlighted ? DS.Space.md : 0)
                            .padding(.vertical, highlighted ? DS.Space.sm : 0)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(
                                RoundedRectangle(cornerRadius: DS.Radius.sm, style: .continuous)
                                    .fill(highlighted ? DS.ColorToken.accent.opacity(0.10) : Color.clear)
                            )
                            .textSelection(.enabled)
                            .animation(DS.Motion.quick, value: highlighted)
                    }
                }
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
                            if !isCurrent {
                                appState.togglePlayLibraryItem(liveItem)
                            }
                            audioPlayer.seek(to: scrubTime)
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
                // 倍速按钮
                Menu {
                    ForEach(speedOptions, id: \.self) { rate in
                        Button {
                            audioPlayer.playbackRate = rate
                        } label: {
                            HStack {
                                Text(String(format: "%.2gx", rate))
                                if abs(audioPlayer.playbackRate - rate) < 0.01 {
                                    Image(systemName: "checkmark")
                                }
                            }
                        }
                    }
                } label: {
                    Text(String(format: "%.2gx", audioPlayer.playbackRate))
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

                DSIconButton(
                    systemImage: "gobackward.10",
                    accessibilityLabel: "快退 10 秒",
                    tint: DS.ColorToken.textPrimary
                ) {
                    if isCurrent {
                        audioPlayer.skip(by: -10)
                    }
                }

                Button {
                    UIImpactFeedbackGenerator(style: .medium).impactOccurred()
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
}
