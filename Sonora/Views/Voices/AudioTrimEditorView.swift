import SwiftUI
import UIKit

/// 带真实波形、左右双拖动手柄与选区试听的音频手动裁剪编辑器
struct AudioTrimEditorView: View {
    let asset: ImportedAudioAssetInfo
    @Binding var trimStart: TimeInterval
    @Binding var trimEnd: TimeInterval
    let recommendedRange: ClosedRange<TimeInterval>?
    let maxSelectionDuration: TimeInterval
    let isPlayingPreview: Bool
    let isPreparingPreview: Bool
    let onTogglePreview: () -> Void
    let onClear: () -> Void

    @Environment(\.appTheme) private var theme
    @Environment(\.colorScheme) private var scheme

    @State private var dragBaseStart: TimeInterval?
    @State private var dragBaseEnd: TimeInterval?

    private let minSelectionDuration = VoiceReplicationConsentCatalog.minimumAudioSeconds
    private let handleVisualWidth: CGFloat = 14

    private var selectedDuration: TimeInterval {
        max(0, trimEnd - trimStart)
    }

    private var isTrimmed: Bool {
        trimStart > 0.05 || (asset.duration - trimEnd) > 0.05
    }

    private var durationStatusColor: Color {
        let palette = theme.palette
        if selectedDuration < minSelectionDuration {
            return palette.danger
        }
        if let range = recommendedRange {
            if range.contains(selectedDuration) {
                return palette.success
            }
            return palette.warning
        }
        return selectedDuration <= maxSelectionDuration ? palette.success : palette.warning
    }

    private var durationHintText: String {
        if selectedDuration < minSelectionDuration {
            return String(format: "至少 %.1f 秒", minSelectionDuration)
        }
        if let range = recommendedRange {
            if selectedDuration < range.lowerBound {
                return "建议 \(Int(range.lowerBound))–\(Int(range.upperBound)) 秒"
            }
            if selectedDuration > range.upperBound {
                return "偏长，建议裁剪至 \(Int(range.upperBound)) 秒内"
            }
            return "时长理想"
        }
        return selectedDuration > maxSelectionDuration ? "建议裁剪至 \(Int(maxSelectionDuration)) 秒内" : "时长可用"
    }

    var body: some View {
        let palette = theme.palette
        let warm = theme.usesWarmPaperStyle

        VStack(alignment: .leading, spacing: DS.Space.sm) {
            // 源文件信息与自动转码提示
            HStack(spacing: DS.Space.xs) {
                Image(systemName: "waveform.circle.fill")
                    .font(.subheadline)
                    .foregroundStyle(warm ? palette.brandPrimary : palette.accent)
                Text(asset.formatSummaryLine)
                    .font(.caption)
                    .foregroundStyle(palette.textSecondary)
                    .lineLimit(1)
                    .truncationMode(.tail)
                Spacer(minLength: DS.Space.xs)
                DSBadge(
                    text: asset.needsConversion ? "自动转 24kHz WAV" : "24kHz WAV",
                    tint: asset.needsConversion
                        ? (warm ? palette.brandPrimary : palette.accent)
                        : palette.success,
                    background: asset.needsConversion
                        ? (warm ? palette.brandBadgeBackground : palette.accentSurface)
                        : palette.success.opacity(0.14)
                )
                .fixedSize(horizontal: true, vertical: false)
            }

            // 交互式波形裁剪轨道
            waveformTrimmerTrack
                .frame(height: 76)

            // 起点 / 已选时长 / 终点读数
            HStack(spacing: DS.Space.xs) {
                Text("起点 \(Self.formatPreciseTime(trimStart))")
                    .font(.system(.caption2, design: .monospaced))
                    .foregroundStyle(palette.textSecondary)
                    .monospacedDigit()

                Spacer(minLength: 4)

                HStack(spacing: 4) {
                    Circle()
                        .fill(durationStatusColor)
                        .frame(width: 6, height: 6)
                    Text("已选 \(String(format: "%.1fs", selectedDuration)) · \(durationHintText)")
                        .font(.caption2.weight(.medium))
                        .foregroundStyle(durationStatusColor)
                        .monospacedDigit()
                        .lineLimit(1)
                }

                Spacer(minLength: 4)

                Text("终点 \(Self.formatPreciseTime(trimEnd))")
                    .font(.system(.caption2, design: .monospaced))
                    .foregroundStyle(palette.textSecondary)
                    .monospacedDigit()
            }

            // 试听选区 / 重置裁剪 / 移除
            HStack(spacing: DS.Space.sm) {
                Button(action: onTogglePreview) {
                    HStack(spacing: 5) {
                        if isPreparingPreview {
                            ProgressView().controlSize(.mini)
                        } else {
                            Image(systemName: isPlayingPreview ? "stop.fill" : "play.fill")
                                .font(.caption2.weight(.semibold))
                                .frame(width: 11)
                        }
                        Text(isPlayingPreview ? "停止试听" : "试听选区")
                            .font(.caption.weight(.semibold))
                    }
                    .foregroundStyle(warm ? palette.brandPrimary : palette.accent)
                    .padding(.horizontal, DS.Space.md)
                    .frame(minWidth: 96, minHeight: 36)
                    .background(
                        warm ? palette.brandBadgeBackground : palette.accentSurface,
                        in: Capsule()
                    )
                }
                .fixedSize(horizontal: true, vertical: false)
                .buttonStyle(DSButtonStyle())
                .disabled(isPreparingPreview || selectedDuration < minSelectionDuration)

                if isTrimmed {
                    Button {
                        UIImpactFeedbackGenerator(style: .light).impactOccurred()
                        trimStart = 0
                        trimEnd = min(asset.duration, maxSelectionDuration)
                    } label: {
                        Label("重置范围", systemImage: "arrow.counterclockwise")
                            .font(.caption.weight(.medium))
                            .foregroundStyle(palette.textSecondary)
                            .padding(.horizontal, DS.Space.sm)
                            .frame(minHeight: 36)
                    }
                    .buttonStyle(.plain)
                }

                Spacer(minLength: 0)

                Button(role: .destructive, action: onClear) {
                    Label("清除", systemImage: "trash")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(palette.danger)
                        .padding(.horizontal, DS.Space.sm)
                        .frame(minHeight: 36)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(DS.Space.md)
        .background(palette.surfaceSecondary, in: RoundedRectangle(cornerRadius: DS.Radius.md, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: DS.Radius.md, style: .continuous)
                .strokeBorder(palette.hairline, lineWidth: palette.cardBorderWidth)
        }
    }

    private var waveformTrimmerTrack: some View {
        let palette = theme.palette
        let warm = theme.usesWarmPaperStyle
        let accentColor = warm ? palette.brandPrimary : palette.accent
        let total = max(0.1, asset.duration)

        return GeometryReader { geo in
            let trackInset = handleVisualWidth
            let usableWidth = max(1, geo.size.width - trackInset * 2)
            let startRatio = max(0, min(1, trimStart / total))
            let endRatio = max(startRatio, min(1, trimEnd / total))
            let startX = trackInset + CGFloat(startRatio) * usableWidth
            let endX = trackInset + CGFloat(endRatio) * usableWidth
            let activeWidth = max(4, endX - startX)

            ZStack(alignment: .leading) {
                // 轨道底板
                RoundedRectangle(cornerRadius: DS.Radius.sm, style: .continuous)
                    .fill(palette.surface)
                    .overlay {
                        RoundedRectangle(cornerRadius: DS.Radius.sm, style: .continuous)
                            .strokeBorder(palette.hairline, lineWidth: palette.cardBorderWidth)
                    }

                // 真实波形柱（选区内高亮，选区外弱化）
                Canvas { context, size in
                    let bars = asset.waveformSamples
                    guard !bars.isEmpty else { return }
                    let innerWidth = max(1, size.width - trackInset * 2)
                    let step = innerWidth / CGFloat(bars.count)
                    let barWidth = max(1.6, min(3.2, step * 0.62))
                    let maxBarHeight = size.height * 0.72
                    let midY = size.height / 2

                    for (index, amp) in bars.enumerated() {
                        let ratio = (Double(index) + 0.5) / Double(bars.count)
                        let inRange = ratio >= startRatio && ratio <= endRatio
                        let barH = max(5, CGFloat(amp) * maxBarHeight)
                        let x = trackInset + (CGFloat(index) + 0.5) * step - barWidth / 2
                        let rect = CGRect(x: x, y: midY - barH / 2, width: barWidth, height: barH)
                        let pill = Path(roundedRect: rect, cornerRadius: barWidth / 2)
                        context.fill(
                            pill,
                            with: .color(inRange ? accentColor : palette.textTertiary.opacity(0.28))
                        )
                    }
                }
                .allowsHitTesting(false)

                // 选区外遮罩
                if startX > 0 {
                    Rectangle()
                        .fill((scheme == .dark ? Color.black : Color.black).opacity(scheme == .dark ? 0.36 : 0.08))
                        .frame(width: max(0, startX))
                        .clipShape(RoundedRectangle(cornerRadius: DS.Radius.sm, style: .continuous))
                        .allowsHitTesting(false)
                }
                if endX < geo.size.width {
                    Rectangle()
                        .fill((scheme == .dark ? Color.black : Color.black).opacity(scheme == .dark ? 0.36 : 0.08))
                        .frame(width: max(0, geo.size.width - endX))
                        .offset(x: endX)
                        .clipShape(RoundedRectangle(cornerRadius: DS.Radius.sm, style: .continuous))
                        .allowsHitTesting(false)
                }

                // 选中框上下高亮边框
                Rectangle()
                    .fill(accentColor.opacity(0.08))
                    .frame(width: activeWidth, height: geo.size.height)
                    .overlay(alignment: .top) {
                        Rectangle().fill(accentColor).frame(height: 2.5)
                    }
                    .overlay(alignment: .bottom) {
                        Rectangle().fill(accentColor).frame(height: 2.5)
                    }
                    .offset(x: startX)
                    .allowsHitTesting(false)

                // 左裁剪手柄（起点）
                trimHandle(isLeading: true, color: accentColor, height: geo.size.height)
                    .position(x: startX - handleVisualWidth / 2, y: geo.size.height / 2)
                    .gesture(
                        DragGesture(minimumDistance: 0)
                            .onChanged { value in
                                if dragBaseStart == nil {
                                    dragBaseStart = trimStart
                                    UIImpactFeedbackGenerator(style: .light).impactOccurred()
                                }
                                let base = dragBaseStart ?? trimStart
                                let deltaSeconds = Double(value.translation.width / usableWidth) * total
                                let minSpan = min(minSelectionDuration, total)
                                let maxStart = max(0, trimEnd - minSpan)
                                let minAllowedStart = max(0, trimEnd - maxSelectionDuration)
                                trimStart = min(maxStart, max(minAllowedStart, base + deltaSeconds))
                            }
                            .onEnded { _ in
                                dragBaseStart = nil
                            }
                    )
                    .accessibilityLabel("调整裁剪起点")

                // 右裁剪手柄（终点）
                trimHandle(isLeading: false, color: accentColor, height: geo.size.height)
                    .position(x: endX + handleVisualWidth / 2, y: geo.size.height / 2)
                    .gesture(
                        DragGesture(minimumDistance: 0)
                            .onChanged { value in
                                if dragBaseEnd == nil {
                                    dragBaseEnd = trimEnd
                                    UIImpactFeedbackGenerator(style: .light).impactOccurred()
                                }
                                let base = dragBaseEnd ?? trimEnd
                                let deltaSeconds = Double(value.translation.width / usableWidth) * total
                                let minSpan = min(minSelectionDuration, total)
                                let minEnd = min(total, trimStart + minSpan)
                                let maxAllowedEnd = min(total, trimStart + maxSelectionDuration)
                                trimEnd = max(minEnd, min(maxAllowedEnd, base + deltaSeconds))
                            }
                            .onEnded { _ in
                                dragBaseEnd = nil
                            }
                    )
                    .accessibilityLabel("调整裁剪终点")
            }
        }
    }

    private func trimHandle(isLeading: Bool, color: Color, height: CGFloat) -> some View {
        let palette = theme.palette
        let warm = theme.usesWarmPaperStyle
        let gripColor = warm ? palette.brandForeground : Color.white

        return ZStack {
            UnevenRoundedRectangle(
                cornerRadii: RectangleCornerRadii(
                    topLeading: isLeading ? 6 : 0,
                    bottomLeading: isLeading ? 6 : 0,
                    bottomTrailing: isLeading ? 0 : 6,
                    topTrailing: isLeading ? 0 : 6
                ),
                style: .continuous
            )
            .fill(color)
            .frame(width: handleVisualWidth, height: height)

            Capsule()
                .fill(gripColor.opacity(0.92))
                .frame(width: 2.5, height: 22)
        }
        .frame(width: DS.Touch.minTarget, height: height)
        .contentShape(Rectangle())
    }

    static func formatPreciseTime(_ seconds: TimeInterval) -> String {
        guard seconds.isFinite, seconds >= 0 else { return "00:00.0" }
        let mins = Int(seconds) / 60
        let secs = Int(seconds) % 60
        let tenths = Int((seconds - floor(seconds)) * 10)
        return String(format: "%02d:%02d.%d", mins, secs, tenths)
    }
}
