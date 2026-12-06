import SwiftUI

struct StudioMasthead: View {
    let keyStatus: String
    let hasEnabledKey: Bool
    let openSettings: () -> Void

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
        HStack(spacing: DS.Space.sm) {
            HStack(spacing: 2) {
                ForEach([7, 15, 21, 11, 5], id: \.self) { height in
                    Capsule().fill(.white).frame(width: 2.5, height: CGFloat(height))
                }
            }
            .frame(width: 32, height: 32)
            .background(DS.ColorToken.accentFill.gradient, in: RoundedRectangle(cornerRadius: 9))
            .accessibilityHidden(true)

            (Text("Sonora") + Text(".").foregroundColor(DS.ColorToken.accent))
                .font(.system(.title2, design: .rounded, weight: .bold))
                .tracking(-1)
                .foregroundStyle(DS.ColorToken.textPrimary)
                .accessibilityLabel("Sonora 声屿")
        }
    }

    private var keyButton: some View {
        Button(action: openSettings) {
            HStack(spacing: 6) {
                Circle().fill(hasEnabledKey ? DS.ColorToken.success : DS.ColorToken.warning)
                    .frame(width: 6, height: 6)
                Text(keyStatus)
                    .font(.caption.weight(.medium))
                    .foregroundStyle(DS.ColorToken.textSecondary)
            }
            .padding(.horizontal, DS.Space.md)
            .padding(.vertical, 6)
            .background(DS.ColorToken.surface, in: Capsule())
            .overlay { Capsule().strokeBorder(DS.ColorToken.hairline, lineWidth: 0.5) }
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
    private let lilac = Color(red: 0.80, green: 0.72, blue: 1)

    var body: some View {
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
                LinearGradient(colors: [Color(red: 0.13, green: 0.105, blue: 0.19),
                                        Color(red: 0.22, green: 0.16, blue: 0.36)],
                               startPoint: .leading, endPoint: .trailing)
                SignalPlot().opacity(typeSize.isAccessibilitySize ? 0.4 : 1)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: DS.Radius.lg))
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
        let index = TTSVoice.allVoices.firstIndex { $0.name == voiceName } ?? 0
        let family = index % Self.palettes.count
        let palette = Self.palettes[family]
        Canvas { context, size in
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
}

struct StudioPanelTitle: View {
    let title: String
    let symbol: String

    var body: some View {
        HStack(spacing: DS.Space.sm) {
            Image(systemName: symbol)
                .font(.subheadline.weight(.medium))
                .foregroundStyle(DS.ColorToken.accent)
                .frame(width: 30, height: 30)
                .background(DS.ColorToken.accentSurface, in: RoundedRectangle(cornerRadius: DS.Radius.sm))
                .accessibilityHidden(true)
            Text(title).font(.headline).foregroundStyle(DS.ColorToken.textPrimary)
        }
        .accessibilityAddTraits(.isHeader)
    }
}
