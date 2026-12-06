import SwiftUI

/// 纯平卡片：0.5pt Retina 微边框 + 连续曲率圆角 + 对称内边距
struct DSCard<Content: View>: View {
    var padding: CGFloat = DS.Space.lg
    var radius: CGFloat = DS.Radius.lg
    @ViewBuilder let content: () -> Content

    var body: some View {
        content()
            .padding(padding)
            .background(
                RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .fill(DS.ColorToken.surface)
            )
            .overlay(
                RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .strokeBorder(DS.ColorToken.hairline, lineWidth: 0.5)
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

    private var effectivelyDisabled: Bool { isDisabled || isLoading }

    var body: some View {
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
            .background(
                RoundedRectangle(cornerRadius: DS.Radius.md, style: .continuous)
                    .fill(isDisabled && !isLoading ? DS.ColorToken.textTertiary : DS.ColorToken.accentFill)
            )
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
    var tint: Color = DS.ColorToken.textPrimary
    var background: Color = .clear
    var isLoading: Bool = false
    let action: () -> Void

    var body: some View {
        Button {
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            action()
        } label: {
            ZStack {
                if isLoading {
                    ProgressView()
                        .scaleEffect(0.8)
                        .tint(tint)
                } else {
                    Image(systemName: systemImage)
                        .font(.system(size: 16, weight: .medium))
                        .foregroundStyle(tint)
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
    var tint: Color = DS.ColorToken.textSecondary
    var background: Color = DS.ColorToken.surfaceSecondary

    @Environment(\.colorScheme) private var scheme

    var body: some View {
        Text(text)
            .font(DS.Typography.caption(scheme))
            .foregroundStyle(tint)
            .padding(.horizontal, DS.Space.sm)
            .padding(.vertical, DS.Space.xs)
            .background(
                RoundedRectangle(cornerRadius: DS.Radius.sm, style: .continuous)
                    .fill(background)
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

    private var iconName: String {
        switch toast.style {
        case .info: return "info.circle.fill"
        case .success: return "checkmark.circle.fill"
        case .error: return "exclamationmark.triangle.fill"
        }
    }

    private var iconColor: Color {
        switch toast.style {
        case .info: return DS.ColorToken.accent
        case .success: return DS.ColorToken.success
        case .error: return DS.ColorToken.danger
        }
    }

    var body: some View {
        HStack(spacing: DS.Space.sm) {
            Image(systemName: iconName)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(iconColor)
            Text(toast.text)
                .font(DS.Typography.body(scheme))
                .foregroundStyle(DS.ColorToken.textPrimary)
                .lineLimit(2)
        }
        .padding(.horizontal, DS.Space.lg)
        .padding(.vertical, DS.Space.md)
        .background(
            Capsule(style: .continuous)
                .fill(DS.ColorToken.surface)
                .shadow(color: .black.opacity(scheme == .dark ? 0.45 : 0.12), radius: 14, y: 6)
        )
        .overlay(
            Capsule(style: .continuous)
                .strokeBorder(DS.ColorToken.hairline, lineWidth: 0.5)
        )
        .allowsHitTesting(false)
    }
}

struct DSSearchField: View {
    let prompt: String
    @Binding var text: String

    var body: some View {
        HStack(spacing: DS.Space.sm) {
            Image(systemName: "magnifyingglass")
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)
            TextField(prompt, text: $text)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .submitLabel(.search)
            if !text.isEmpty {
                DSIconButton(systemImage: "xmark.circle.fill", accessibilityLabel: "清除搜索", tint: DS.ColorToken.textSecondary) {
                    text = ""
                }
            }
        }
        .font(.subheadline)
        .padding(.leading, DS.Space.md)
        .padding(.trailing, DS.Space.xs)
        .frame(minHeight: DS.Touch.minTarget)
        .background(DS.ColorToken.surface, in: RoundedRectangle(cornerRadius: DS.Radius.md))
        .overlay {
            RoundedRectangle(cornerRadius: DS.Radius.md)
                .strokeBorder(DS.ColorToken.hairline, lineWidth: 0.5)
        }
    }
}

/// 0.5pt 水平分割线
struct DSHairlineDivider: View {
    var body: some View {
        Rectangle()
            .fill(DS.ColorToken.hairline)
            .frame(height: 0.5)
    }
}
