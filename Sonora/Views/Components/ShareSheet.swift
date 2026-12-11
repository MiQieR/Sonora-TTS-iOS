import SwiftUI
import UIKit

/// 原生分享 / 保存到「文件」App 面板
struct ShareSheet: UIViewControllerRepresentable {
    let payload: ExportPayload

    func makeUIViewController(context: Context) -> UIActivityViewController {
        let controller = UIActivityViewController(activityItems: payload.fileURLs, applicationActivities: nil)
        controller.completionWithItemsHandler = { _, _, _, _ in payload.removeCopies() }
        return controller
    }

    func updateUIViewController(_ uiViewController: UIActivityViewController, context: Context) {}
}

/// 全局底部迷你播放浮条（阴影仅留给浮条与 Bottom Sheet，符合去 AI 味纯平规范）
struct MiniPlayerBar: View {
    @EnvironmentObject private var appState: AppState
    @EnvironmentObject private var audioPlayer: AudioPlayerManager
    @EnvironmentObject private var library: SpeechLibraryStore
    @Environment(\.colorScheme) private var scheme
    @Environment(\.appTheme) private var theme

    var body: some View {
        let palette = theme.palette
        let warm = theme.usesWarmPaperStyle
        if case .speechItem(let source) = audioPlayer.activeSource,
           let item = library.items.first(where: { $0.id == source.id }) {
            VStack(spacing: 0) {
                // LTR 细进度条
                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        Rectangle()
                            .fill(palette.surfaceSecondary)
                        Rectangle()
                            .fill(palette.accent)
                            .frame(width: geo.size.width * audioPlayer.progress)
                    }
                }
                .frame(height: 2)
                .environment(\.layoutDirection, .leftToRight)

                HStack(spacing: DS.Space.md) {
                    Button {
                        appState.playerSheetItem = item
                    } label: {
                        HStack(spacing: DS.Space.md) {
                            ZStack {
                                RoundedRectangle(cornerRadius: DS.Radius.sm, style: .continuous)
                                    .fill(warm ? palette.brandBadgeBackground : palette.accent.opacity(0.12))
                                Image(systemName: "waveform")
                                    .font(.system(size: 16, weight: .semibold))
                                    .foregroundStyle(warm ? palette.brandBadgeForeground : palette.accent)
                            }
                            .frame(width: 36, height: 36)

                            VStack(alignment: .leading, spacing: 2) {
                                Text(item.title)
                                    .font(DS.Typography.body(scheme))
                                    .fontWeight(.medium)
                                    .foregroundStyle(palette.textPrimary)
                                    .lineLimit(1)
                                HStack(spacing: DS.Space.sm) {
                                    Text(item.voiceName)
                                    Text("·")
                                    Text("\(GeneratedSpeechItem.formatTime(audioPlayer.currentTime)) / \(GeneratedSpeechItem.formatTime(audioPlayer.duration))")
                                        .monospacedDigit()
                                }
                                .font(DS.Typography.caption(scheme))
                                .foregroundStyle(palette.textSecondary)
                                .lineLimit(1)
                            }
                            Spacer(minLength: 0)
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)

                    DSIconButton(
                        systemImage: audioPlayer.isPlaying ? "pause.fill" : "play.fill",
                        accessibilityLabel: audioPlayer.isPlaying ? "暂停" : "播放",
                        tint: palette.textPrimary
                    ) {
                        audioPlayer.togglePlayPause()
                    }

                    DSIconButton(
                        systemImage: "xmark",
                        accessibilityLabel: "关闭播放器",
                        tint: palette.textSecondary
                    ) {
                        audioPlayer.stop()
                    }
                }
                .padding(.horizontal, DS.Space.md)
                .padding(.vertical, DS.Space.xs)
            }
            .background(
                RoundedRectangle(cornerRadius: DS.Radius.lg, style: .continuous)
                    .fill(palette.surface)
                    .shadow(
                        color: scheme == .dark ? .clear : palette.cardShadowLightColor,
                        radius: palette.cardShadowRadius,
                        y: palette.cardShadowYOffset
                    )
            )
            .overlay(
                RoundedRectangle(cornerRadius: DS.Radius.lg, style: .continuous)
                    .strokeBorder(palette.hairline, lineWidth: palette.cardBorderWidth)
            )
            .clipShape(RoundedRectangle(cornerRadius: DS.Radius.lg, style: .continuous))
            .padding(.horizontal, DS.Space.lg)
            .padding(.bottom, DS.Space.sm)
            .transition(.move(edge: .bottom).combined(with: .opacity))
        }
    }
}
