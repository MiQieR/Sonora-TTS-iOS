import SwiftUI

enum DS {
    enum Space {
        static let xs: CGFloat = 4
        static let sm: CGFloat = 8
        static let md: CGFloat = 12
        static let lg: CGFloat = 16
        static let xl: CGFloat = 24
        static let xxl: CGFloat = 32
    }

    /// 同心圆角体系：满足 R_outer = R_inner + Padding
    enum Radius {
        static let sm: CGFloat = 8
        static let md: CGFloat = 12
        static let lg: CGFloat = 16
        static let xl: CGFloat = 20
        static let full: CGFloat = 999
    }

    enum Touch {
        /// Apple iOS HIG 最小可交互触控热区 44x44pt
        static let minTarget: CGFloat = 44
        /// 底部主 CTA 高度 >= 48pt
        static let primaryButtonHeight: CGFloat = 50
    }

    enum ColorToken {
        private static var active: ThemePalette { AppTheme.current.palette }

        static var accent: Color { active.accent }
        static var accentDark: Color { active.accentDark }
        static var accentFillTop: Color { active.accentFillTop }
        static var accentFill: Color { active.accentFill }
        static var accentSurface: Color { active.accentSurface }

        static var background: Color { active.background }
        static var surface: Color { active.surface }
        static var surfaceSecondary: Color { active.surfaceSecondary }
        static var surfaceStrong: Color { active.surfaceStrong }
        static var textPrimary: Color { active.textPrimary }
        static var textSecondary: Color { active.textSecondary }
        static var textTertiary: Color { active.textTertiary }
        static var hairline: Color { active.hairline }
        static var hairlineStrong: Color { active.hairlineStrong }

        static var brandPrimary: Color { active.brandPrimary }
        static var brandFill: Color { active.brandFill }
        static var brandForeground: Color { active.brandForeground }
        static var brandHighlight: Color { active.brandHighlight }
        static var brandBadgeBackground: Color { active.brandBadgeBackground }
        static var brandBadgeForeground: Color { active.brandBadgeForeground }

        static var success: Color { active.success }
        static var warning: Color { active.warning }
        static var danger: Color { active.danger }
    }

    /// 严格限定 4 档字阶，带暗色模式视网膜字重补偿
    enum Typography {
        static func display(_ scheme: ColorScheme) -> Font {
            .title2.weight(scheme == .dark ? .semibold : .bold)
        }

        static func title(_ scheme: ColorScheme) -> Font {
            .headline.weight(scheme == .dark ? .medium : .semibold)
        }

        static func body(_ scheme: ColorScheme) -> Font {
            .subheadline
        }

        static func caption(_ scheme: ColorScheme) -> Font {
            .caption.weight(scheme == .dark ? .regular : .medium)
        }
    }

    enum Motion {
        /// 有质量的弹簧物理曲线（阻尼比 ~0.78，无多余晃荡）
        static let spring = Animation.spring(response: 0.28, dampingFraction: 0.78)
        static let quick = Animation.easeOut(duration: 0.16)
    }
}
