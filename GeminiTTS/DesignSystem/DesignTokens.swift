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
        static let accent = Color("AccentColor")
        static let accentFill = Color(red: 0.451, green: 0.318, blue: 0.851)
        static let accentSurface = adaptive(light: 0xF2EDFB, dark: 0x332A47)

        static let background = adaptive(light: 0xF7F7FA, dark: 0x15131B)
        static let surface = adaptive(light: 0xFFFFFF, dark: 0x211E29)
        static let surfaceSecondary = adaptive(light: 0xF8F7FA, dark: 0x292532)
        static let textPrimary = adaptive(light: 0x262433, dark: 0xF5F1FB)
        static let textSecondary = adaptive(light: 0x625D70, dark: 0xC4BDCF)
        static let textTertiary = adaptive(light: 0x706A7B, dark: 0xACA4B9)
        static let hairline = adaptive(light: 0xDCD8E5, dark: 0x494352)

        private static func adaptive(light: UInt32, dark: UInt32) -> Color {
            Color(uiColor: UIColor { trait in
                let rgb = trait.userInterfaceStyle == .dark ? dark : light
                return UIColor(red: CGFloat((rgb >> 16) & 255) / 255,
                               green: CGFloat((rgb >> 8) & 255) / 255,
                               blue: CGFloat(rgb & 255) / 255, alpha: 1)
            })
        }

        static let success = Color(uiColor: UIColor { trait in
            trait.userInterfaceStyle == .dark
                ? UIColor(red: 0.20, green: 0.78, blue: 0.45, alpha: 1)
                : UIColor(red: 0.07, green: 0.55, blue: 0.28, alpha: 1)
        })

        static let warning = Color(uiColor: UIColor { trait in
            trait.userInterfaceStyle == .dark
                ? UIColor(red: 0.96, green: 0.68, blue: 0.18, alpha: 1)
                : UIColor(red: 0.76, green: 0.46, blue: 0.02, alpha: 1)
        })

        static let danger = Color(uiColor: UIColor { trait in
            trait.userInterfaceStyle == .dark
                ? UIColor(red: 0.96, green: 0.35, blue: 0.35, alpha: 1)
                : UIColor(red: 0.80, green: 0.15, blue: 0.15, alpha: 1)
        })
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
