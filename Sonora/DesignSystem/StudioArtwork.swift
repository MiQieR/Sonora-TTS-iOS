import SwiftUI

/// 森纸主题暖沙/森绿环境柔光画布；科技主题保持纯色背景
struct StudioAmbientBackground: View {
    @Environment(\.appTheme) private var theme
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let palette = theme.palette
        ZStack {
            palette.background
            if theme.usesWarmPaperStyle {
                GeometryReader { proxy in
                    ZStack {
                        Circle()
                            .fill(
                                scheme == .dark
                                    ? Color(hex: 0xD8F59C, alpha: 0.06)
                                    : Color(hex: 0xE7C69B, alpha: 0.30)
                            )
                            .frame(width: 340, height: 340)
                            .blur(radius: 72)
                            .position(x: proxy.size.width * 0.90, y: 40)

                        Circle()
                            .fill(
                                scheme == .dark
                                    ? Color(hex: 0xE45532, alpha: 0.06)
                                    : Color(hex: 0xAEC4A5, alpha: 0.24)
                            )
                            .frame(width: 360, height: 360)
                            .blur(radius: 80)
                            .position(x: proxy.size.width * 0.14, y: proxy.size.height * 0.84)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .allowsHitTesting(false)
                }
            }
        }
        .ignoresSafeArea()
    }
}

struct StudioMasthead: View {
    let keyStatus: String
    let hasEnabledKey: Bool
    let openSettings: () -> Void

    @Environment(\.appTheme) private var theme
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack {
                wordmark.fixedSize()
                Spacer(minLength: DS.Space.sm)
                keyButton.fixedSize()
            }
            VStack(alignment: .leading, spacing: DS.Space.xs) { wordmark; keyButton }
        }
    }

    private var wordmark: some View {
        let palette = theme.palette
        return HStack(spacing: DS.Space.sm) {
            if theme.usesWarmPaperStyle {
                HStack(spacing: 2.5) {
                    ForEach([5, 13, 20, 13, 5], id: \.self) { height in
                        Capsule()
                            .fill(Color(hex: 0xD8F59C))
                            .frame(width: 2.6, height: CGFloat(height))
                    }
                }
                .frame(width: 32, height: 32)
                .background(
                    LinearGradient(
                        colors: [Color(hex: 0x154034), Color(hex: 0x0D2E26)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ),
                    in: RoundedRectangle(cornerRadius: 10, style: .continuous)
                )
                .shadow(color: scheme == .dark ? .clear : Color(hex: 0x123B30, alpha: 0.22), radius: 6, y: 3)
                .accessibilityHidden(true)

                (Text("Sonora") + Text(".").foregroundColor(palette.accent))
                    .font(.system(.title2, design: .serif, weight: .semibold))
                    .tracking(-0.4)
                    .foregroundStyle(palette.textPrimary)
                    .accessibilityLabel("Sonora 声屿")
            } else {
                HStack(spacing: 2) {
                    ForEach([7, 15, 21, 11, 5], id: \.self) { height in
                        Capsule().fill(.white).frame(width: 2.5, height: CGFloat(height))
                    }
                }
                .frame(width: 32, height: 32)
                .background(palette.accentFill.gradient, in: RoundedRectangle(cornerRadius: 9))
                .accessibilityHidden(true)

                (Text("Sonora") + Text(".").foregroundColor(palette.accent))
                    .font(.system(.title2, design: .rounded, weight: .bold))
                    .tracking(-1)
                    .foregroundStyle(palette.textPrimary)
                    .accessibilityLabel("Sonora 声屿")
            }
        }
    }

    private var keyButton: some View {
        let palette = theme.palette
        let dotColor = hasEnabledKey ? palette.success : palette.warning
        return Button(action: openSettings) {
            HStack(spacing: 6) {
                Circle()
                    .fill(dotColor)
                    .frame(width: 6, height: 6)
                    .overlay {
                        if theme.usesWarmPaperStyle && hasEnabledKey {
                            Circle()
                                .stroke(dotColor.opacity(0.24), lineWidth: 3)
                        }
                    }
                Text(keyStatus)
                    .font(.caption.weight(.medium))
                    .foregroundStyle(palette.textSecondary)
            }
            .padding(.horizontal, DS.Space.md)
            .padding(.vertical, 6)
            .background(palette.surface, in: Capsule())
            .overlay { Capsule().strokeBorder(palette.hairline, lineWidth: palette.cardBorderWidth) }
            .frame(minHeight: DS.Touch.minTarget)
            .contentShape(Rectangle())
        }
        .buttonStyle(DSButtonStyle())
        .accessibilityHint("打开 API 密钥设置")
    }
}

struct StudioHero: View {
    let modelName: String
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.appTheme) private var theme
    @Environment(\.colorScheme) private var scheme

    private let lilac = Color(red: 0.80, green: 0.72, blue: 1)

    var body: some View {
        if theme.usesWarmPaperStyle {
            forestPaperHero
        } else {
            techHero
        }
    }

    private var techHero: some View {
        VStack(alignment: .leading, spacing: DS.Space.sm) {
            if !typeSize.isAccessibilitySize {
                HStack(spacing: DS.Space.sm) {
                    Capsule().fill(lilac).frame(width: 14, height: 2)
                    Text(verbatim: "GEMINI AUDIO ENGINE")
                        .font(.system(.caption2, design: .monospaced, weight: .semibold))
                        .tracking(1.3)
                }
                .foregroundStyle(lilac)
                .accessibilityHidden(true)
            }
            HStack(alignment: .lastTextBaseline, spacing: 3) {
                Text("语音工作台")
                Circle().fill(lilac).frame(width: 7, height: 7)
                    .accessibilityHidden(true)
            }
            .font(.largeTitle.bold())
            .foregroundStyle(.white)
            .accessibilityAddTraits(.isHeader)
            Text(modelName)
                .font(.system(.caption, design: .monospaced))
                .foregroundStyle(.white.opacity(0.85))
        }
        .padding(DS.Space.lg)
        .frame(maxWidth: .infinity, minHeight: 120, alignment: .leading)
        .background {
            ZStack {
                LinearGradient(
                    colors: [Color(red: 0.13, green: 0.105, blue: 0.19),
                             Color(red: 0.22, green: 0.16, blue: 0.36)],
                    startPoint: .leading,
                    endPoint: .trailing
                )
                SignalPlot().opacity(typeSize.isAccessibilitySize ? 0.4 : 1)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: DS.Radius.lg))
    }

    private var forestPaperHero: some View {
        let lime = Color(hex: 0xD8F59C)
        let terracotta = Color(hex: 0xEA6443)
        return VStack(alignment: .leading, spacing: DS.Space.sm) {
            if !typeSize.isAccessibilitySize {
                HStack(spacing: DS.Space.sm) {
                    Capsule().fill(terracotta).frame(width: 18, height: 1.5)
                    Text(verbatim: "SONORA VOICE STUDIO")
                        .font(.system(.caption2, design: .monospaced, weight: .semibold))
                        .tracking(1.6)
                }
                .foregroundStyle(Color(hex: 0xE8F6E2, alpha: 0.72))
                .accessibilityHidden(true)
            }

            HStack(alignment: .firstTextBaseline, spacing: 0) {
                Text("把文字，")
                    .font(.system(.title, weight: .semibold))
                    .foregroundStyle(Color(hex: 0xF5FAF1))
                Text("读成声音。")
                    .font(.system(.title, design: .serif, weight: .medium))
                    .foregroundStyle(lime)
                    .overlay(alignment: .bottomLeading) {
                        Capsule()
                            .fill(
                                LinearGradient(
                                    colors: [terracotta.opacity(0.75), .clear],
                                    startPoint: .leading,
                                    endPoint: .trailing
                                )
                            )
                            .frame(height: 2.5)
                            .offset(y: 3)
                    }
            }
            .accessibilityLabel("把文字，读成声音。")
            .accessibilityAddTraits(.isHeader)

            HStack(spacing: 6) {
                Circle()
                    .fill(lime)
                    .frame(width: 5, height: 5)
                Text(modelName)
                    .font(.system(.caption, design: .monospaced))
                    .foregroundStyle(Color(hex: 0xEDF5E9, alpha: 0.86))
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 4)
            .background(Color.white.opacity(0.08), in: Capsule())
            .overlay { Capsule().strokeBorder(Color.white.opacity(0.12), lineWidth: 0.75) }
            .padding(.top, 2)
        }
        .padding(DS.Space.lg)
        .frame(maxWidth: .infinity, minHeight: 126, alignment: .leading)
        .background {
            ZStack {
                LinearGradient(
                    colors: [Color(hex: 0x154034), Color(hex: 0x0D2E26)],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )

                RadialGradient(
                    colors: [Color(hex: 0xD8F59C, alpha: 0.22), .clear],
                    center: .topTrailing,
                    startRadius: 8,
                    endRadius: 170
                )

                RadialGradient(
                    colors: [Color(hex: 0xE45532, alpha: 0.22), .clear],
                    center: .bottomTrailing,
                    startRadius: 8,
                    endRadius: 140
                )

                ForestDotMatrixAndBars()
                    .opacity(typeSize.isAccessibilitySize ? 0.35 : 0.92)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .strokeBorder(Color.white.opacity(scheme == .dark ? 0.12 : 0.08), lineWidth: 1)
        }
        .shadow(color: scheme == .dark ? .clear : Color(hex: 0x0D2D25, alpha: 0.22), radius: 14, y: 6)
    }
}

private struct ForestDotMatrixAndBars: View {
    private static let barHeights: [CGFloat] = [0.34, 0.56, 0.28, 0.72, 0.48, 0.86, 0.62, 0.38, 0.78, 0.52, 0.68, 0.42]

    var body: some View {
        Canvas { context, size in
            // 柔和点阵纹理
            let step: CGFloat = 10
            var dots = Path()
            for x in stride(from: step / 2, to: size.width, by: step) {
                for y in stride(from: step / 2, to: size.height, by: step) {
                    dots.addEllipse(in: CGRect(x: x, y: y, width: 1.1, height: 1.1))
                }
            }
            context.fill(dots, with: .color(.white.opacity(0.08)))

            // 右侧青柠音频柱状装饰
            let barWidth: CGFloat = 3.5
            let spacing: CGFloat = 4.5
            let totalWidth = CGFloat(Self.barHeights.count) * barWidth + CGFloat(Self.barHeights.count - 1) * spacing
            let startX = size.width - totalWidth - 18
            let maxBarHeight = size.height * 0.54
            let centerY = size.height * 0.52

            let barGradient = Gradient(colors: [
                Color(hex: 0xD8F59C, alpha: 0.75),
                Color(hex: 0x7EBB96, alpha: 0.28),
            ])

            for (index, ratio) in Self.barHeights.enumerated() {
                let h = max(8, maxBarHeight * ratio)
                let rect = CGRect(
                    x: startX + CGFloat(index) * (barWidth + spacing),
                    y: centerY - h / 2,
                    width: barWidth,
                    height: h
                )
                let pill = Path(roundedRect: rect, cornerRadius: barWidth / 2)
                context.fill(
                    pill,
                    with: .linearGradient(
                        barGradient,
                        startPoint: CGPoint(x: rect.midX, y: rect.minY),
                        endPoint: CGPoint(x: rect.midX, y: rect.maxY)
                    )
                )
            }
        }
        .mask(
            LinearGradient(
                stops: [
                    .init(color: .clear, location: 0.42),
                    .init(color: .white, location: 0.78),
                ],
                startPoint: .leading,
                endPoint: .trailing
            )
        )
        .accessibilityHidden(true)
    }
}

private struct SignalPlot: View {
    private static let curves = Path { path in
        for band in 0..<36 {
            let depth = Double(band) / 35
            for sample in 0...100 {
                let time = Double(sample) / 100
                let envelope = 0.14 + 0.9 * exp(-pow((time - 0.60) / 0.31, 2))
                let wave = sin(time * 13 - 1.8 + depth * 2.85) * (39 + depth * 22)
                    + sin(time * 22 + depth * 4.4) * 15 + (depth - 0.5) * 59
                let point = CGPoint(x: time * 360, y: 90 + envelope * wave)
                if sample == 0 { path.move(to: point) } else { path.addLine(to: point) }
            }
        }
    }

    var body: some View {
        Canvas { context, size in
            var grid = Path()
            for offset in stride(from: 0, to: size.width, by: 18) {
                grid.move(to: CGPoint(x: offset, y: 0))
                grid.addLine(to: CGPoint(x: offset, y: size.height))
            }
            for offset in stride(from: 0, to: size.height, by: 18) {
                grid.move(to: CGPoint(x: 0, y: offset))
                grid.addLine(to: CGPoint(x: size.width, y: offset))
            }
            context.stroke(grid, with: .color(.white.opacity(0.10)), lineWidth: 0.5)
            context.translateBy(x: size.width * 0.36, y: 0)
            context.scaleBy(x: size.width * 0.72 / 360, y: size.height / 180)
            let ink = Gradient(colors: [.clear, Color(red: 0.66, green: 0.53, blue: 1),
                                        Color(red: 0.84, green: 0.73, blue: 1)])
            context.stroke(Self.curves, with: .linearGradient(ink, startPoint: .zero, endPoint: CGPoint(x: 360, y: 0)), lineWidth: 0.95)
        }
        .mask(LinearGradient(stops: [.init(color: .clear, location: 0.25),
                                     .init(color: .white, location: 0.68)],
                             startPoint: .leading, endPoint: .trailing))
        .accessibilityHidden(true)
    }
}

struct VoiceArtwork: View {
    let voiceName: String
    var sourceKind: CustomVoiceSourceKind? = nil
    var customIconSymbol: String? = nil
    var customIconPaletteIndex: Int? = nil

    @Environment(\.appTheme) private var theme
    @Environment(\.colorScheme) private var scheme

    static func iconPalette(index: Int, scheme: ColorScheme) -> (background: Color, ink: Color) {
        let dark = scheme == .dark
        let buckets: [(background: Color, ink: Color)] = [
            dark ? (Color(hex: 0x312546), Color(hex: 0xCEB8F5)) : (Color(hex: 0xEAE2FB), Color(hex: 0x6238A8)),
            dark ? (Color(hex: 0x1E352D), Color(hex: 0x9AD9C2)) : (Color(hex: 0xDCECE4), Color(hex: 0x20604A)),
            dark ? (Color(hex: 0x3E261B), Color(hex: 0xF4AE92)) : (Color(hex: 0xF9E1D2), Color(hex: 0xA84724)),
            dark ? (Color(hex: 0x1F2E46), Color(hex: 0x9BC2F8)) : (Color(hex: 0xDCE8FA), Color(hex: 0x27549A)),
            dark ? (Color(hex: 0x3E222E), Color(hex: 0xF3A6C4)) : (Color(hex: 0xF9DFE8), Color(hex: 0xA63664)),
            dark ? (Color(hex: 0x1E3339), Color(hex: 0x97CFD9)) : (Color(hex: 0xDDECEF), Color(hex: 0x265F6C)),
        ]
        let safeIndex = ((index % buckets.count) + buckets.count) % buckets.count
        return buckets[safeIndex]
    }

    private static let palettes: [(paper: Color, ink: Color)] = [
        (Color(red: 0.88, green: 0.83, blue: 0.98), Color(red: 0.42, green: 0.25, blue: 0.66)),
        (Color(red: 0.80, green: 0.91, blue: 0.85), Color(red: 0.21, green: 0.49, blue: 0.41)),
        (Color(red: 0.97, green: 0.87, blue: 0.77), Color(red: 0.63, green: 0.37, blue: 0.18)),
        (Color(red: 0.81, green: 0.87, blue: 0.97), Color(red: 0.26, green: 0.38, blue: 0.64))
    ]

    private static let contours: [Path] = (0..<4).map { family in
        Path { path in
            for band in 0..<21 {
                let depth = Double(band) / 20
                for sample in 0...64 {
                    let angle = Double(sample) * .pi / 32
                    let point: CGPoint
                    switch family {
                    case 0:
                        let radius = 24 + 6 * cos(angle * 3 + depth * 3)
                        point = CGPoint(x: (radius + 8 * depth) * cos(angle + depth * 0.65),
                                        y: radius * sin(angle + depth * 0.65) + (depth - 0.5) * 26)
                    case 1:
                        point = CGPoint(x: 29 * cos(angle + depth * 2) + 8 * cos(angle * 3 + depth * 4),
                                        y: 13 * sin(angle + depth * 2) + (depth - 0.5) * 48)
                    case 2:
                        point = CGPoint(x: (16 + depth * 18) * cos(angle) + 8 * sin(angle * 3 + depth * 3),
                                        y: (28 + depth * 9) * sin(angle + depth * 1.6))
                    default:
                        point = CGPoint(x: 33 * cos(angle) * cos(depth * 3.5) - 12 * sin(angle),
                                        y: 31 * sin(angle) + (depth - 0.5) * 12 + 7 * cos(angle))
                    }
                    if sample == 0 { path.move(to: point) } else { path.addLine(to: point) }
                }
            }
        }
    }

    var body: some View {
        let palette = theme.palette
        let warm = theme.usesWarmPaperStyle
        Group {
            if let symbol = customIconSymbol, !symbol.isEmpty {
                customSymbolArtwork(symbol: symbol, warm: warm)
            } else if warm {
                forestPaperOrb
            } else {
                techContourArtwork
            }
        }
        .overlay(alignment: .bottomTrailing) {
            if let sourceKind {
                Image(systemName: sourceKind.symbolName)
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundStyle(warm ? palette.brandPrimary : palette.accent)
                    .frame(width: 18, height: 18)
                    .background(palette.surface, in: Circle())
                    .overlay {
                        Circle().strokeBorder(palette.hairline, lineWidth: 0.75)
                    }
                    .offset(x: 3, y: 3)
                    .accessibilityHidden(true)
            }
        }
    }

    private static func stableHash(_ text: String) -> Int {
        var hash: UInt64 = 5381
        for scalar in text.unicodeScalars {
            hash = ((hash << 5) &+ hash) &+ UInt64(scalar.value)
        }
        return Int(hash & 0x7FFF_FFFF)
    }

    private func customSymbolArtwork(symbol: String, warm: Bool) -> some View {
        let index = customIconPaletteIndex ?? (Self.stableHash(voiceName) % CustomVoiceIconOption.paletteLabels.count)
        let mood = Self.iconPalette(index: index, scheme: scheme)
        return GeometryReader { proxy in
            let side = min(proxy.size.width, proxy.size.height)
            let cornerRadius = warm ? max(9, side * 0.28) : DS.Radius.sm
            ZStack {
                mood.background
                RadialGradient(
                    colors: [
                        Color.white.opacity(scheme == .dark ? 0.14 : 0.62),
                        .clear
                    ],
                    center: UnitPoint(x: 0.25, y: 0.20),
                    startRadius: 1,
                    endRadius: side * 0.72
                )
                Image(systemName: symbol)
                    .font(.system(size: max(14, side * 0.42), weight: .semibold))
                    .foregroundStyle(mood.ink)
            }
            .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .strokeBorder(
                        scheme == .dark ? mood.ink.opacity(0.22) : mood.ink.opacity(0.14),
                        lineWidth: 0.75
                    )
            }
        }
        .aspectRatio(1, contentMode: .fit)
        .accessibilityHidden(true)
    }

    private var techContourArtwork: some View {
        let index = TTSVoice.allVoices.firstIndex { $0.name.caseInsensitiveCompare(voiceName) == .orderedSame }
            ?? (Self.stableHash(voiceName) % 24)
        let family = index % Self.palettes.count
        let palette = Self.palettes[family]
        return Canvas { context, size in
            context.translateBy(x: size.width / 2, y: size.height / 2)
            context.scaleBy(x: size.width / 100, y: size.height / 100)
            context.rotate(by: .degrees(Double(index / 4) * 17))
            context.stroke(Self.contours[family], with: .color(palette.ink), lineWidth: 1.1)
        }
        .aspectRatio(1, contentMode: .fit)
        .background(palette.paper)
        .clipShape(RoundedRectangle(cornerRadius: DS.Radius.sm))
        .accessibilityHidden(true)
    }

    private var forestPaperOrb: some View {
        let mood = Self.moodPalette(for: voiceName, scheme: scheme)
        let trimmed = voiceName.trimmingCharacters(in: .whitespacesAndNewlines)
        let initial = trimmed.isEmpty ? "S" : String(trimmed.prefix(1)).uppercased()
        return GeometryReader { proxy in
            let side = min(proxy.size.width, proxy.size.height)
            let cornerRadius = max(9, side * 0.28)
            ZStack {
                mood.background
                RadialGradient(
                    colors: [
                        Color.white.opacity(scheme == .dark ? 0.14 : 0.72),
                        .clear
                    ],
                    center: UnitPoint(x: 0.26, y: 0.20),
                    startRadius: 1,
                    endRadius: side * 0.65
                )
                Text(initial)
                    .font(.system(size: max(15, side * 0.44), weight: .semibold, design: .serif))
                    .foregroundStyle(mood.ink)
            }
            .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .strokeBorder(
                        scheme == .dark ? mood.ink.opacity(0.18) : Color.white.opacity(0.45),
                        lineWidth: 0.75
                    )
            }
        }
        .aspectRatio(1, contentMode: .fit)
        .accessibilityHidden(true)
    }

    private static func moodPalette(for voiceName: String, scheme: ColorScheme) -> (background: Color, ink: Color) {
        let dark = scheme == .dark
        let buckets: [(background: Color, ink: Color)] = [
            dark ? (Color(hex: 0x3A311C), Color(hex: 0xF3D081)) : (Color(hex: 0xF8E8BD), Color(hex: 0x8A5A0F)),
            dark ? (Color(hex: 0x3D251C), Color(hex: 0xF3A68D)) : (Color(hex: 0xF8D7C8), Color(hex: 0x9A3F22)),
            dark ? (Color(hex: 0x22332B), Color(hex: 0xA8CBB9)) : (Color(hex: 0xDCE3DC), Color(hex: 0x355446)),
            dark ? (Color(hex: 0x3A2A1E), Color(hex: 0xEBBF9B)) : (Color(hex: 0xF3DCC8), Color(hex: 0x81502E)),
            dark ? (Color(hex: 0x1E352F), Color(hex: 0x9CD6C5)) : (Color(hex: 0xD9E8E3), Color(hex: 0x256254)),
            dark ? (Color(hex: 0x2F273B), Color(hex: 0xCCB9E7)) : (Color(hex: 0xE4DCED), Color(hex: 0x5C4773)),
        ]

        if let voice = TTSVoice.allVoices.first(where: { $0.name.caseInsensitiveCompare(voiceName) == .orderedSame }) {
            switch voice.styleCN {
            case "明亮", "欢快", "年轻", "进取": return buckets[0]
            case "热情", "活泼", "沙哑": return buckets[1]
            case "坚定", "平稳", "成熟", "博学": return buckets[2]
            case "温暖", "柔和", "温柔", "友好": return buckets[3]
            case "清晰", "轻松", "随和", "休闲": return buckets[4]
            default: return buckets[5]
            }
        }

        return buckets[stableHash(voiceName) % buckets.count]
    }
}

struct StudioPanelTitle: View {
    let title: String
    let symbol: String

    @Environment(\.appTheme) private var theme

    var body: some View {
        let palette = theme.palette
        HStack(spacing: DS.Space.sm) {
            Image(systemName: symbol)
                .font(.subheadline.weight(.medium))
                .foregroundStyle(theme.usesWarmPaperStyle ? palette.brandBadgeForeground : palette.accent)
                .frame(width: 30, height: 30)
                .background(
                    theme.usesWarmPaperStyle ? palette.brandBadgeBackground : palette.accentSurface,
                    in: RoundedRectangle(cornerRadius: DS.Radius.sm, style: .continuous)
                )
                .accessibilityHidden(true)
            Text(title)
                .font(.headline)
                .foregroundStyle(palette.textPrimary)
        }
        .accessibilityAddTraits(.isHeader)
    }
}
