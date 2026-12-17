import SwiftUI

struct StudioVoiceTile: View {
    let voice: TTSVoice
    let isSelected: Bool
    var showsDetails = false
    let select: () -> Void
    var onRemix: (() -> Void)? = nil

    @Environment(\.appTheme) private var theme
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let palette = theme.palette
        let warm = theme.usesWarmPaperStyle
        let cornerRadius: CGFloat = warm ? 15 : DS.Radius.md
        let cardFill = isSelected && !warm ? palette.accentSurface : palette.surface
        let borderColor = isSelected ? palette.brandPrimary : palette.hairline
        let borderWidth: CGFloat = isSelected ? (warm ? 1.4 : 1.0) : palette.cardBorderWidth

        VStack(alignment: .leading, spacing: 0) {
            ZStack(alignment: .topTrailing) {
                Button(action: select) {
                    VStack(alignment: .leading, spacing: DS.Space.xs) {
                        HStack {
                            VoiceArtwork(voiceName: voice.name).frame(width: 48, height: 48)
                            Spacer(minLength: DS.Touch.minTarget)
                        }
                        .padding(.bottom, DS.Space.xs)
                        HStack(alignment: .center, spacing: DS.Space.xs) {
                            Text(voice.name)
                                .font(.headline)
                                .foregroundStyle(palette.textPrimary)
                            if isSelected {
                                if warm {
                                    Image(systemName: "checkmark")
                                        .font(.system(size: 9, weight: .bold))
                                        .foregroundStyle(Color(hex: 0x123B30))
                                        .frame(width: 18, height: 18)
                                        .background(Color(hex: 0xD8F59C), in: Circle())
                                        .accessibilityHidden(true)
                                } else {
                                    Image(systemName: "checkmark.circle.fill")
                                        .font(.caption)
                                        .foregroundStyle(palette.accent)
                                        .accessibilityHidden(true)
                                }
                            }
                        }
                        Text("\(voice.gender.rawValue) · \(voice.styleCN)")
                            .font(.caption.weight(.medium))
                            .foregroundStyle(palette.textSecondary)
                        if showsDetails {
                            DSHairlineDivider().padding(.vertical, DS.Space.xs)
                            Text("\(voice.descriptionCN) · 音高\(voice.pitchCN)")
                                .font(.caption)
                                .foregroundStyle(palette.textSecondary)
                        }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                    .padding(DS.Space.md)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .multilineTextAlignment(.leading)
                .accessibilityHint("选用此音色")
                .accessibilityAddTraits(isSelected ? .isSelected : [])
                .accessibilityIdentifier("voice.select.\(voice.name)")

                VoicePreviewButton(voice: voice)
                    .padding([.top, .trailing], DS.Space.sm)
            }

            if let onRemix {
                DSHairlineDivider()
                    .padding(.horizontal, DS.Space.md)
                HStack(spacing: DS.Space.xs) {
                    Button(action: onRemix) {
                        Label("混音", systemImage: CustomVoiceSourceKind.remixed.symbolName)
                            .font(.caption.weight(.medium))
                            .foregroundStyle(warm ? palette.brandPrimary : palette.accent)
                            .frame(maxWidth: .infinity, minHeight: 38)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(DSButtonStyle())
                    .accessibilityLabel("基于 \(voice.name) 进行混音")
                }
                .padding(.horizontal, DS.Space.sm)
                .padding(.vertical, 2)
            }
        }
        .background(
            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                .fill(cardFill)
                .shadow(
                    color: scheme == .dark ? .clear : palette.cardShadowLightColor,
                    radius: warm ? 8 : 0,
                    y: warm ? 3 : 0
                )
        )
        .overlay {
            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                .strokeBorder(borderColor, lineWidth: borderWidth)
                .allowsHitTesting(false)
        }
    }
}

/// 统一音色网格卡片（支持官方预构建音色与用户定制音色，定制音色仅通过右下角匹配图标标识来源，无文字标签胶囊）
struct StudioSelectionTile: View {
    let selection: VoiceSelection
    let isSelected: Bool
    var showsDetails = false
    let select: () -> Void

    @Environment(\.appTheme) private var theme
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        switch selection {
        case .prebuilt(let voice):
            StudioVoiceTile(voice: voice, isSelected: isSelected, showsDetails: showsDetails, select: select)
        case .custom(let custom):
            customTile(custom)
        }
    }

    private func customTile(_ voice: CustomVoice) -> some View {
        let palette = theme.palette
        let warm = theme.usesWarmPaperStyle
        let cornerRadius: CGFloat = warm ? 15 : DS.Radius.md
        let cardFill = isSelected && !warm ? palette.accentSurface : palette.surface
        let borderColor = isSelected ? palette.brandPrimary : palette.hairline
        let borderWidth: CGFloat = isSelected ? (warm ? 1.4 : 1.0) : palette.cardBorderWidth

        return ZStack(alignment: .topTrailing) {
            Button(action: select) {
                VStack(alignment: .leading, spacing: DS.Space.xs) {
                    HStack {
                        VoiceArtwork(voiceName: voice.displayName, sourceKind: voice.sourceKind)
                            .frame(width: 48, height: 48)
                        Spacer(minLength: DS.Touch.minTarget)
                    }
                    .padding(.bottom, DS.Space.xs)

                    HStack(alignment: .center, spacing: DS.Space.xs) {
                        Text(voice.displayName)
                            .font(.headline)
                            .foregroundStyle(palette.textPrimary)
                            .lineLimit(1)
                        if isSelected {
                            if warm {
                                Image(systemName: "checkmark")
                                    .font(.system(size: 9, weight: .bold))
                                    .foregroundStyle(Color(hex: 0x123B30))
                                    .frame(width: 18, height: 18)
                                    .background(Color(hex: 0xD8F59C), in: Circle())
                                    .accessibilityHidden(true)
                            } else {
                                Image(systemName: "checkmark.circle.fill")
                                    .font(.caption)
                                    .foregroundStyle(palette.accent)
                                    .accessibilityHidden(true)
                            }
                        }
                    }

                    Text(voice.summaryLine)
                        .font(.caption.weight(.medium))
                        .foregroundStyle(palette.textSecondary)
                        .lineLimit(showsDetails ? 2 : 1)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .padding(DS.Space.md)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .multilineTextAlignment(.leading)
            .accessibilityLabel("\(voice.displayName)，\(voice.sourceKind.accessibilityDescription)")
            .accessibilityHint("选用此定制音色")
            .accessibilityAddTraits(isSelected ? .isSelected : [])

            VoiceSelectionPreviewButton(selection: .custom(voice))
                .padding([.top, .trailing], DS.Space.sm)
        }
        .background(
            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                .fill(cardFill)
                .shadow(
                    color: scheme == .dark ? .clear : palette.cardShadowLightColor,
                    radius: warm ? 8 : 0,
                    y: warm ? 3 : 0
                )
        )
        .overlay {
            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                .strokeBorder(borderColor, lineWidth: borderWidth)
                .allowsHitTesting(false)
        }
    }
}

/// 统一音色试听按钮（支持官方预构建音色与用户定制音色）
struct VoiceSelectionPreviewButton: View {
    let selection: VoiceSelection
    var showsTitle = false
    @EnvironmentObject private var appState: AppState
    @EnvironmentObject private var player: AudioPlayerManager
    @Environment(\.appTheme) private var theme

    private var isPlaying: Bool {
        switch selection {
        case .prebuilt(let voice):
            return player.isPlayingVoiceSample(voice.name)
        case .custom(let voice):
            return player.isPlayingCustomVoiceSample(voice.id)
        }
    }

    private var isLoading: Bool {
        switch selection {
        case .prebuilt(let voice):
            return appState.loadingSampleVoiceName == voice.name
        case .custom(let voice):
            return appState.loadingCustomVoiceID == voice.id
        }
    }

    var body: some View {
        let palette = theme.palette
        let warm = theme.usesWarmPaperStyle
        let pillBackground = warm && isPlaying ? palette.accentSurface : (warm ? palette.surfaceSecondary : palette.surface)
        let pillForeground = warm ? palette.accentDark : palette.accent

        Button { appState.toggleVoiceSample(selection) } label: {
            HStack(spacing: DS.Space.xs) {
                if isLoading {
                    ProgressView().controlSize(.small)
                } else {
                    Image(systemName: isPlaying ? "stop.fill" : "play.fill").font(.caption)
                }
                if showsTitle { Text(isPlaying ? "停止" : "试听").font(.subheadline.weight(.medium)) }
            }
            .foregroundStyle(pillForeground)
            .padding(.horizontal, showsTitle ? DS.Space.md : 0)
            .frame(minWidth: 32, minHeight: 32)
            .background(pillBackground, in: Capsule())
            .overlay {
                Capsule().strokeBorder(
                    warm && isPlaying ? palette.accent.opacity(0.35) : palette.hairline,
                    lineWidth: palette.cardBorderWidth
                )
            }
            .frame(minWidth: DS.Touch.minTarget, minHeight: DS.Touch.minTarget)
            .contentShape(Rectangle())
        }
        .buttonStyle(DSButtonStyle(isDisabled: isLoading))
        .disabled(isLoading)
        .accessibilityLabel("\(isPlaying ? "停止试听" : "试听") \(selection.displayName)")
    }
}

struct VoicePreviewButton: View {
    let voice: TTSVoice
    var showsTitle = false
    @EnvironmentObject private var appState: AppState
    @EnvironmentObject private var player: AudioPlayerManager
    @Environment(\.appTheme) private var theme

    var body: some View {
        let palette = theme.palette
        let playing = player.isPlayingVoiceSample(voice.name)
        let loading = appState.loadingSampleVoiceName == voice.name
        let warm = theme.usesWarmPaperStyle
        let pillBackground = warm && playing ? palette.accentSurface : (warm ? palette.surfaceSecondary : palette.surface)
        let pillForeground = warm ? palette.accentDark : palette.accent

        Button { appState.toggleVoiceSample(voice) } label: {
            HStack(spacing: DS.Space.xs) {
                if loading {
                    ProgressView().controlSize(.small)
                } else {
                    Image(systemName: playing ? "stop.fill" : "play.fill").font(.caption)
                }
                if showsTitle { Text(playing ? "停止" : "试听").font(.subheadline.weight(.medium)) }
            }
            .foregroundStyle(pillForeground)
            .padding(.horizontal, showsTitle ? DS.Space.md : 0)
            .frame(minWidth: 32, minHeight: 32)
            .background(pillBackground, in: Capsule())
            .overlay {
                Capsule().strokeBorder(
                    warm && playing ? palette.accent.opacity(0.35) : palette.hairline,
                    lineWidth: palette.cardBorderWidth
                )
            }
            .frame(minWidth: DS.Touch.minTarget, minHeight: DS.Touch.minTarget)
            .contentShape(Rectangle())
        }
        .buttonStyle(DSButtonStyle(isDisabled: loading))
        .disabled(loading)
        .accessibilityLabel("\(playing ? "停止试听" : "试听") \(voice.name)")
    }
}
