import SwiftUI
import UIKit

/// 原生分享 / 保存到「文件」App 面板
struct ShareSheet: UIViewControllerRepresentable {
    let activityItems: [Any]

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: activityItems, applicationActivities: nil)
    }

    func updateUIViewController(_ uiViewController: UIActivityViewController, context: Context) {}
}

/// 全局底部迷你播放浮条（阴影仅留给浮条与 Bottom Sheet，符合去 AI 味纯平规范）
struct MiniPlayerBar: View {
    @EnvironmentObject private var appState: AppState
    @EnvironmentObject private var audioPlayer: AudioPlayerManager
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        if case .speechItem(let item) = audioPlayer.activeSource {
            VStack(spacing: 0) {
                // LTR 细进度条
                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        Rectangle()
                            .fill(DS.ColorToken.surfaceSecondary)
                        Rectangle()
                            .fill(DS.ColorToken.accent)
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
                                    .fill(DS.ColorToken.accent.opacity(0.12))
                                Image(systemName: "waveform")
                                    .font(.system(size: 16, weight: .semibold))
                                    .foregroundStyle(DS.ColorToken.accent)
                            }
                            .frame(width: 36, height: 36)

                            VStack(alignment: .leading, spacing: 2) {
                                Text(item.title)
                                    .font(DS.Typography.body(scheme))
                                    .fontWeight(.medium)
                                    .foregroundStyle(DS.ColorToken.textPrimary)
                                    .lineLimit(1)
                                HStack(spacing: DS.Space.sm) {
                                    Text(item.voiceName)
                                    Text("·")
                                    Text("\(GeneratedSpeechItem.formatTime(audioPlayer.currentTime)) / \(GeneratedSpeechItem.formatTime(audioPlayer.duration))")
                                        .monospacedDigit()
                                }
                                .font(DS.Typography.caption(scheme))
                                .foregroundStyle(DS.ColorToken.textSecondary)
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
                        tint: DS.ColorToken.textPrimary
                    ) {
                        audioPlayer.togglePlayPause()
                    }

                    DSIconButton(
                        systemImage: "xmark",
                        accessibilityLabel: "关闭播放器",
                        tint: DS.ColorToken.textSecondary
                    ) {
                        audioPlayer.stop()
                    }
                }
                .padding(.horizontal, DS.Space.md)
                .padding(.vertical, DS.Space.xs)
            }
            .background(
                RoundedRectangle(cornerRadius: DS.Radius.lg, style: .continuous)
                    .fill(DS.ColorToken.surface)
                    .shadow(color: .black.opacity(scheme == .dark ? 0.40 : 0.10), radius: 12, y: 4)
            )
            .overlay(
                RoundedRectangle(cornerRadius: DS.Radius.lg, style: .continuous)
                    .strokeBorder(DS.ColorToken.hairline, lineWidth: 0.5)
            )
            .clipShape(RoundedRectangle(cornerRadius: DS.Radius.lg, style: .continuous))
            .padding(.horizontal, DS.Space.lg)
            .padding(.bottom, DS.Space.sm)
            .transition(.move(edge: .bottom).combined(with: .opacity))
        }
    }
}
