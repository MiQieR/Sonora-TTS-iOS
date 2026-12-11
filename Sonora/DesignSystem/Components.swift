import SwiftUI

/// 纯平/纸面自适应卡片：科技主题保持 0.5pt 纯平微框，森纸主题呈现 1pt 暖线与柔和纸面投影
struct DSCard<Content: View>: View {
    var padding: CGFloat = DS.Space.lg
    var radius: CGFloat = DS.Radius.lg
    @ViewBuilder let content: () -> Content

    @Environment(\.appTheme) private var theme
    @Environment(\.colorScheme) private var scheme

    private var effectiveRadius: CGFloat {
        if theme.usesWarmPaperStyle && radius == DS.Radius.lg {
            return 18
        }
        return radius
    }

    var body: some View {
        let palette = theme.palette
        content()
            .padding(padding)
            .background(
                RoundedRectangle(cornerRadius: effectiveRadius, style: .continuous)
                    .fill(palette.surface)
                    .shadow(
                        color: scheme == .dark ? .clear : palette.cardShadowLightColor,
                        radius: palette.cardShadowRadius,
                        y: palette.cardShadowYOffset
                    )
            )
            .overlay(
                RoundedRectangle(cornerRadius: effectiveRadius, style: .continuous)
                    .strokeBorder(palette.hairline, lineWidth: palette.cardBorderWidth)
            )
    }
}

/// 完整 6 态按钮样式：按压下沉缩放到 0.98 实感
struct DSButtonStyle: ButtonStyle {
    var isDisabled: Bool = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed && !isDisabled ? 0.98 : 1.0)
            .opacity(configuration.isPressed && !isDisabled ? 0.90 : 1.0)
            .animation(DS.Motion.quick, value: configuration.isPressed)
    }
}

/// 底部单一主行动按钮（CTA）：完整状态（Default / Active / Disabled / Loading 锁死防重）
struct DSPrimaryButton: View {
    let title: String
    var systemImage: String? = nil
    var isLoading: Bool = false
    var loadingText: String? = nil
    var isDisabled: Bool = false
    let action: () -> Void

    @Environment(\.colorScheme) private var scheme
    @Environment(\.appTheme) private var theme

    private var effectivelyDisabled: Bool { isDisabled || isLoading }

    var body: some View {
        let palette = theme.palette
        let disabledAppearance = isDisabled && !isLoading

        Button {
            guard !effectivelyDisabled else { return }
            UIImpactFeedbackGenerator(style: .medium).impactOccurred()
            action()
        } label: {
            HStack(spacing: DS.Space.sm) {
                if isLoading {
                    ProgressView()
                        .progressViewStyle(.circular)
                        .tint(.white)
                        .scaleEffect(0.9)
                    Text(loadingText ?? title)
                        .font(DS.Typography.title(scheme))
                        .monospacedDigit()
                        .multilineTextAlignment(.center)
                } else {
                    if let systemImage {
                        Image(systemName: systemImage)
                            .font(.system(size: 16, weight: .semibold))
                    }
                    Text(title)
                        .font(DS.Typography.title(scheme))
                }
            }
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity)
            .padding(.vertical, DS.Space.sm)
            .frame(minHeight: DS.Touch.primaryButtonHeight)
            .background {
                if disabledAppearance {
                    RoundedRectangle(cornerRadius: DS.Radius.md, style: .continuous)
                        .fill(palette.textTertiary)
                } else if theme.usesWarmPaperStyle {
                    RoundedRectangle(cornerRadius: DS.Radius.md, style: .continuous)
                        .fill(
                            LinearGradient(
                                colors: [palette.accentFillTop, palette.accentFill],
                                startPoint: .top,
                                endPoint: .bottom
                            )
                        )
                        .shadow(
                            color: scheme == .dark ? .clear : palette.accentDark.opacity(0.28),
                            radius: 10,
                            y: 5
                        )
                } else {
                    RoundedRectangle(cornerRadius: DS.Radius.md, style: .continuous)
                        .fill(palette.accentFill)
                }
            }
            .overlay {
                if theme.usesWarmPaperStyle && !disabledAppearance {
                    RoundedRectangle(cornerRadius: DS.Radius.md, style: .continuous)
                        .strokeBorder(.white.opacity(0.18), lineWidth: 0.75)
                }
            }
        }
        .buttonStyle(DSButtonStyle(isDisabled: effectivelyDisabled))
        .disabled(effectivelyDisabled)
        .accessibilityAddTraits(.isButton)
    }
}

/// 严格满足 >= 44x44pt 触控热区的图标按钮
struct DSIconButton: View {
    let systemImage: String
    var accessibilityLabel: String
    var tint: Color? = nil
    var background: Color = .clear
    var isLoading: Bool = false
    let action: () -> Void

    @Environment(\.appTheme) private var theme

    var body: some View {
        let resolvedTint = tint ?? theme.palette.textPrimary
        Button {
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            action()
        } label: {
            ZStack {
                if isLoading {
                    ProgressView()
                        .scaleEffect(0.8)
                        .tint(resolvedTint)
                } else {
                    Image(systemName: systemImage)
                        .font(.system(size: 16, weight: .medium))
                        .foregroundStyle(resolvedTint)
                }
            }
            .frame(width: DS.Touch.minTarget, height: DS.Touch.minTarget)
            .background(
                RoundedRectangle(cornerRadius: DS.Radius.md, style: .continuous)
                    .fill(background)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(DSButtonStyle())
        .accessibilityLabel(accessibilityLabel)
    }
}

/// 语义标签胶囊
struct DSBadge: View {
    let text: String
    var tint: Color? = nil
    var background: Color? = nil

    @Environment(\.colorScheme) private var scheme
    @Environment(\.appTheme) private var theme

    var body: some View {
        let palette = theme.palette
        Text(text)
            .font(DS.Typography.caption(scheme))
            .foregroundStyle(tint ?? palette.textSecondary)
            .padding(.horizontal, DS.Space.sm)
            .padding(.vertical, DS.Space.xs)
            .background(
                RoundedRectangle(cornerRadius: theme.usesWarmPaperStyle ? DS.Radius.full : DS.Radius.sm, style: .continuous)
                    .fill(background ?? palette.surfaceSecondary)
            )
    }
}

/// 轻量 Toast（1.8s-2.2s 自动消失，不含可点击按钮，不阻断底层操作）
struct ToastMessage: Equatable, Identifiable {
    enum Style {
        case info, success, error
    }
    let id = UUID()
    let text: String
    let style: Style
}

struct DSToastBanner: View {
    let toast: ToastMessage
    @Environment(\.colorScheme) private var scheme
    @Environment(\.appTheme) private var theme

    private var iconName: String {
        switch toast.style {
        case .info: return "info.circle.fill"
        case .success: return "checkmark.circle.fill"
        case .error: return "exclamationmark.triangle.fill"
        }
    }

    private func indicatorColor(_ palette: ThemePalette) -> Color {
        switch toast.style {
        case .info: return palette.accent
        case .success: return palette.success
        case .error: return palette.danger
        }
    }

    var body: some View {
        let palette = theme.palette
        let color = indicatorColor(palette)

        HStack(spacing: DS.Space.sm) {
            if theme.usesWarmPaperStyle {
                Circle()
                    .fill(color)
                    .frame(width: 7, height: 7)
                    .overlay {
                        Circle()
                            .stroke(color.opacity(0.24), lineWidth: 3)
                    }
            } else {
                Image(systemName: iconName)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(color)
            }
            Text(toast.text)
                .font(DS.Typography.body(scheme))
                .foregroundStyle(palette.textPrimary)
                .lineLimit(2)
        }
        .padding(.horizontal, DS.Space.lg)
        .padding(.vertical, DS.Space.md)
        .background {
            if theme.usesWarmPaperStyle {
                RoundedRectangle(cornerRadius: 13, style: .continuous)
                    .fill(palette.surface.opacity(0.97))
                    .shadow(color: .black.opacity(scheme == .dark ? 0.45 : 0.14), radius: 16, y: 8)
            } else {
                Capsule(style: .continuous)
                    .fill(palette.surface)
                    .shadow(color: .black.opacity(scheme == .dark ? 0.45 : 0.12), radius: 14, y: 6)
            }
        }
        .overlay {
            if theme.usesWarmPaperStyle {
                RoundedRectangle(cornerRadius: 13, style: .continuous)
                    .strokeBorder(palette.hairline, lineWidth: 1)
            } else {
                Capsule(style: .continuous)
                    .strokeBorder(palette.hairline, lineWidth: 0.5)
            }
        }
        .allowsHitTesting(false)
    }
}

struct DSSearchField: View {
    let prompt: String
    @Binding var text: String

    @Environment(\.appTheme) private var theme

    var body: some View {
        let palette = theme.palette
        HStack(spacing: DS.Space.sm) {
            Image(systemName: "magnifyingglass")
                .foregroundStyle(palette.textTertiary)
                .accessibilityHidden(true)
            TextField(prompt, text: $text)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .submitLabel(.search)
            if !text.isEmpty {
                DSIconButton(systemImage: "xmark.circle.fill", accessibilityLabel: "清除搜索", tint: palette.textSecondary) {
                    text = ""
                }
            }
        }
        .font(.subheadline)
        .padding(.leading, DS.Space.md)
        .padding(.trailing, DS.Space.xs)
        .frame(minHeight: DS.Touch.minTarget)
        .background(palette.surface, in: RoundedRectangle(cornerRadius: DS.Radius.md, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: DS.Radius.md, style: .continuous)
                .strokeBorder(palette.hairline, lineWidth: palette.cardBorderWidth)
        }
    }
}

/// 精细水平分割线
struct DSHairlineDivider: View {
    @Environment(\.appTheme) private var theme

    var body: some View {
        Rectangle()
            .fill(theme.palette.hairline)
            .frame(height: theme.usesWarmPaperStyle ? 0.75 : 0.5)
    }
}
