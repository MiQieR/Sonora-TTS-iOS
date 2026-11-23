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
        /// 单一强调色（克制靛蓝，禁用彩虹/紫蓝渐变）
        static let accent = Color("AccentColor")

        static let background = Color(uiColor: UIColor { trait in
            trait.userInterfaceStyle == .dark
                ? UIColor(red: 0.055, green: 0.055, blue: 0.065, alpha: 1)
                : UIColor(red: 0.965, green: 0.967, blue: 0.975, alpha: 1)
        })

        static let surface = Color(uiColor: UIColor { trait in
            trait.userInterfaceStyle == .dark
                ? UIColor(red: 0.102, green: 0.104, blue: 0.118, alpha: 1)
                : UIColor.white
        })

        static let surfaceSecondary = Color(uiColor: UIColor { trait in
            trait.userInterfaceStyle == .dark
                ? UIColor(red: 0.145, green: 0.148, blue: 0.168, alpha: 1)
                : UIColor(red: 0.945, green: 0.949, blue: 0.961, alpha: 1)
        })

        /// 强光可读主文字（对比度 >= 4.5:1）
        static let textPrimary = Color(uiColor: UIColor { trait in
            trait.userInterfaceStyle == .dark
                ? UIColor(red: 0.96, green: 0.965, blue: 0.98, alpha: 1)
                : UIColor(red: 0.09, green: 0.10, blue: 0.13, alpha: 1)
        })

        static let textSecondary = Color(uiColor: UIColor { trait in
            trait.userInterfaceStyle == .dark
                ? UIColor(red: 0.68, green: 0.70, blue: 0.76, alpha: 1)
                : UIColor(red: 0.34, green: 0.37, blue: 0.44, alpha: 1)
        })

        static let textTertiary = Color(uiColor: UIColor { trait in
            trait.userInterfaceStyle == .dark
                ? UIColor(red: 0.54, green: 0.56, blue: 0.62, alpha: 1)
                : UIColor(red: 0.44, green: 0.47, blue: 0.54, alpha: 1)
        })

        /// 0.5pt Retina 精细微边框
        static let hairline = Color(uiColor: UIColor { trait in
            trait.userInterfaceStyle == .dark
                ? UIColor.white.withAlphaComponent(0.11)
                : UIColor(red: 0.09, green: 0.12, blue: 0.20, alpha: 0.09)
        })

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
            .system(size: 24, weight: scheme == .dark ? .semibold : .bold, design: .default)
        }

        static func title(_ scheme: ColorScheme) -> Font {
            .system(size: 16, weight: scheme == .dark ? .medium : .semibold, design: .default)
        }

        static func body(_ scheme: ColorScheme) -> Font {
            .system(size: 14, weight: .regular, design: .default)
        }

        static func caption(_ scheme: ColorScheme) -> Font {
            .system(size: 12, weight: scheme == .dark ? .regular : .medium, design: .default)
        }
    }

    enum Motion {
        /// 有质量的弹簧物理曲线（阻尼比 ~0.78，无多余晃荡）
        static let spring = Animation.spring(response: 0.28, dampingFraction: 0.78)
        static let quick = Animation.easeOut(duration: 0.16)
    }
}
