import SwiftUI
import UIKit
import os

/// Sonora 内置视觉主题（面向未来扩展多套设计语言）
enum AppTheme: String, CaseIterable, Identifiable, Codable {
    case tech = "tech"
    case forestPaper = "forest_paper"

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .tech: return "科技"
        case .forestPaper: return "森纸"
        }
    }

    var subtitle: String {
        switch self {
        case .tech: return "深紫声波 · 俐落纯平"
        case .forestPaper: return "暖米纸面 · 深森与陶红"
        }
    }

    var palette: ThemePalette {
        switch self {
        case .tech: return .tech
        case .forestPaper: return .forestPaper
        }
    }

    var usesWarmPaperStyle: Bool {
        self == .forestPaper
    }

    // MARK: - 进程级活跃主题（供 UIKit 桥接与 DS.ColorToken 静态入口同步读取）

    private static let lock = OSAllocatedUnfairLock(initialState: AppTheme.tech)

    static var current: AppTheme {
        get { lock.withLock { $0 } }
        set { lock.withLock { $0 = newValue } }
    }
}

// MARK: - SwiftUI Environment Integration

private struct AppThemeEnvironmentKey: EnvironmentKey {
    static let defaultValue: AppTheme = .tech
}

extension EnvironmentValues {
    var appTheme: AppTheme {
        get { self[AppThemeEnvironmentKey.self] }
        set { self[AppThemeEnvironmentKey.self] = newValue }
    }
}

// MARK: - Theme Palette

struct ThemePalette {
    let accent: Color
    let accentDark: Color
    let accentFillTop: Color
    let accentFill: Color
    let accentSurface: Color

    let background: Color
    let surface: Color
    let surfaceSecondary: Color
    let surfaceStrong: Color
    let textPrimary: Color
    let textSecondary: Color
    let textTertiary: Color
    let hairline: Color
    let hairlineStrong: Color

    /// 结构品牌色（科技主题为紫调；森纸主题为深森绿 / 暗色下嫩青柠）
    let brandPrimary: Color
    let brandFill: Color
    let brandForeground: Color
    let brandHighlight: Color
    let brandBadgeBackground: Color
    let brandBadgeForeground: Color

    let success: Color
    let warning: Color
    let danger: Color

    let cardBorderWidth: CGFloat
    let cardShadowRadius: CGFloat
    let cardShadowYOffset: CGFloat
    let cardShadowLightColor: Color

    /// 预览卡片用色（用于设置页主题选择器，不随当前全局主题改变）
    let previewBackground: Color
    let previewSurface: Color
    let previewAccent: Color
    let previewBrand: Color
    let previewHighlight: Color
    let previewBorder: Color

    // MARK: - Presets

    static let tech = ThemePalette(
        accent: adaptive(light: 0x7351D9, dark: 0xC1A6FF),
        accentDark: adaptive(light: 0x5B3BB8, dark: 0xD3BEFF),
        accentFillTop: Color(hex: 0x7351D9),
        accentFill: Color(hex: 0x7351D9),
        accentSurface: adaptive(light: 0xF2EDFB, dark: 0x332A47),
        background: adaptive(light: 0xF7F7FA, dark: 0x15131B),
        surface: adaptive(light: 0xFFFFFF, dark: 0x211E29),
        surfaceSecondary: adaptive(light: 0xF8F7FA, dark: 0x292532),
        surfaceStrong: adaptive(light: 0xEFEDF5, dark: 0x332E3F),
        textPrimary: adaptive(light: 0x262433, dark: 0xF5F1FB),
        textSecondary: adaptive(light: 0x625D70, dark: 0xC4BDCF),
        textTertiary: adaptive(light: 0x706A7B, dark: 0xACA4B9),
        hairline: adaptive(light: 0xDCD8E5, dark: 0x494352),
        hairlineStrong: adaptive(light: 0xC7C1D6, dark: 0x5B5368),
        brandPrimary: adaptive(light: 0x7351D9, dark: 0xC1A6FF),
        brandFill: Color(hex: 0x7351D9),
        brandForeground: .white,
        brandHighlight: Color(red: 0.80, green: 0.72, blue: 1.0),
        brandBadgeBackground: adaptive(light: 0xF2EDFB, dark: 0x332A47),
        brandBadgeForeground: adaptive(light: 0x7351D9, dark: 0xC1A6FF),
        success: Color(uiColor: UIColor { trait in
            trait.userInterfaceStyle == .dark
                ? UIColor(red: 0.20, green: 0.78, blue: 0.45, alpha: 1)
                : UIColor(red: 0.07, green: 0.55, blue: 0.28, alpha: 1)
        }),
        warning: Color(uiColor: UIColor { trait in
            trait.userInterfaceStyle == .dark
                ? UIColor(red: 0.96, green: 0.68, blue: 0.18, alpha: 1)
                : UIColor(red: 0.76, green: 0.46, blue: 0.02, alpha: 1)
        }),
        danger: Color(uiColor: UIColor { trait in
            trait.userInterfaceStyle == .dark
                ? UIColor(red: 0.96, green: 0.35, blue: 0.35, alpha: 1)
                : UIColor(red: 0.80, green: 0.15, blue: 0.15, alpha: 1)
        }),
        cardBorderWidth: 0.5,
        cardShadowRadius: 0,
        cardShadowYOffset: 0,
        cardShadowLightColor: .clear,
        previewBackground: adaptive(light: 0xF7F7FA, dark: 0x15131B),
        previewSurface: adaptive(light: 0xFFFFFF, dark: 0x211E29),
        previewAccent: Color(hex: 0x7351D9),
        previewBrand: Color(hex: 0x261B40),
        previewHighlight: Color(hex: 0xCCB8FF),
        previewBorder: adaptive(light: 0xDCD8E5, dark: 0x494352)
    )

    static let forestPaper = ThemePalette(
        accent: adaptive(light: 0xE45532, dark: 0xF07250),
        accentDark: adaptive(light: 0xC74324, dark: 0xFF967A),
        accentFillTop: adaptive(light: 0xEA6443, dark: 0xF06E4B),
        accentFill: adaptive(light: 0xE45532, dark: 0xD95332),
        accentSurface: adaptive(light: 0xFBE9E2, dark: 0x33201B),
        background: adaptive(light: 0xF2F0E9, dark: 0x0F1815),
        surface: adaptive(light: 0xFFFDF8, dark: 0x172520),
        surfaceSecondary: adaptive(light: 0xF7F5EE, dark: 0x1F312B),
        surfaceStrong: adaptive(light: 0xF0EDE4, dark: 0x263B34),
        textPrimary: adaptive(light: 0x1B1E1A, dark: 0xF1EFE8),
        textSecondary: adaptive(light: 0x5E6359, dark: 0xB5C0B6),
        textTertiary: adaptive(light: 0x7C8075, dark: 0x89968B),
        hairline: adaptive(light: 0xE4E0D3, dark: 0x2A3F38),
        hairlineStrong: adaptive(light: 0xD5D0BF, dark: 0x3A544B),
        brandPrimary: adaptive(light: 0x123B30, dark: 0xD8F59C),
        brandFill: adaptive(light: 0x123B30, dark: 0x1D5748),
        brandForeground: Color(hex: 0xF7FDF2),
        brandHighlight: Color(hex: 0xD8F59C),
        brandBadgeBackground: adaptive(light: 0xE8F4CF, dark: 0x1D3F35),
        brandBadgeForeground: adaptive(light: 0x123B30, dark: 0xD8F59C),
        success: adaptive(light: 0x2D7A58, dark: 0x55C891),
        warning: adaptive(light: 0xA96A18, dark: 0xE8AE55),
        danger: adaptive(light: 0xBB3528, dark: 0xF26A5E),
        cardBorderWidth: 1.0,
        cardShadowRadius: 10,
        cardShadowYOffset: 4,
        cardShadowLightColor: Color(red: 0.10, green: 0.13, blue: 0.10).opacity(0.06),
        previewBackground: adaptive(light: 0xF2F0E9, dark: 0x0F1815),
        previewSurface: adaptive(light: 0xFFFDF8, dark: 0x172520),
        previewAccent: Color(hex: 0xE45532),
        previewBrand: Color(hex: 0x123B30),
        previewHighlight: Color(hex: 0xD8F59C),
        previewBorder: adaptive(light: 0xDDD8C8, dark: 0x2E463E)
    )

    static func adaptive(light: UInt32, dark: UInt32) -> Color {
        Color(uiColor: UIColor { trait in
            let rgb = trait.userInterfaceStyle == .dark ? dark : light
            return UIColor(
                red: CGFloat((rgb >> 16) & 255) / 255,
                green: CGFloat((rgb >> 8) & 255) / 255,
                blue: CGFloat(rgb & 255) / 255,
                alpha: 1
            )
        })
    }
}

extension Color {
    init(hex: UInt32, alpha: Double = 1.0) {
        self.init(
            .sRGB,
            red: Double((hex >> 16) & 255) / 255,
            green: Double((hex >> 8) & 255) / 255,
            blue: Double(hex & 255) / 255,
            opacity: alpha
        )
    }
}
