import SwiftUI

struct StudioVoiceTile: View {
    let voice: TTSVoice
    let isSelected: Bool
    var showsDetails = false
    let select: () -> Void

    var body: some View {
        ZStack(alignment: .topTrailing) {
            Button(action: select) {
                VStack(alignment: .leading, spacing: DS.Space.xs) {
                    HStack {
                        VoiceArtwork(voiceName: voice.name).frame(width: 48, height: 48)
                        Spacer(minLength: DS.Touch.minTarget)
                    }
                    .padding(.bottom, DS.Space.xs)
                    HStack(alignment: .firstTextBaseline, spacing: DS.Space.xs) {
                        Text(voice.name).font(.headline)
                        if isSelected {
                            Image(systemName: "checkmark.circle.fill")
                                .font(.caption).foregroundStyle(DS.ColorToken.accent)
                                .accessibilityHidden(true)
                        }
                    }
                    Text("\(voice.gender.rawValue) · \(voice.styleCN)")
                        .font(.caption.weight(.medium)).foregroundStyle(DS.ColorToken.textSecondary)
                    if showsDetails {
                        DSHairlineDivider().padding(.vertical, DS.Space.xs)
                        Text("\(voice.descriptionCN) · 音高\(voice.pitchCN)")
                            .font(.caption).foregroundStyle(DS.ColorToken.textSecondary)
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
        .background(isSelected ? DS.ColorToken.accentSurface : DS.ColorToken.surface,
                    in: RoundedRectangle(cornerRadius: DS.Radius.md))
        .overlay {
            RoundedRectangle(cornerRadius: DS.Radius.md)
                .strokeBorder(isSelected ? DS.ColorToken.accent : DS.ColorToken.hairline,
                              lineWidth: isSelected ? 1 : 0.5)
                .allowsHitTesting(false)
        }
    }
}

struct VoicePreviewButton: View {
    let voice: TTSVoice
    var showsTitle = false
    @EnvironmentObject private var appState: AppState
    @EnvironmentObject private var player: AudioPlayerManager

    var body: some View {
        let playing = player.isPlayingVoiceSample(voice.name)
        let loading = appState.loadingSampleVoiceName == voice.name
        Button { appState.toggleVoiceSample(voice) } label: {
            HStack(spacing: DS.Space.xs) {
                if loading {
                    ProgressView().controlSize(.small)
                } else {
                    Image(systemName: playing ? "stop.fill" : "play.fill").font(.caption)
                }
                if showsTitle { Text(playing ? "停止" : "试听").font(.subheadline.weight(.medium)) }
            }
            .foregroundStyle(DS.ColorToken.accent)
            .padding(.horizontal, showsTitle ? DS.Space.md : 0)
            .frame(minWidth: 32, minHeight: 32)
            .background(DS.ColorToken.surface, in: Capsule())
            .overlay { Capsule().strokeBorder(DS.ColorToken.hairline, lineWidth: 0.5) }
            .frame(minWidth: DS.Touch.minTarget, minHeight: DS.Touch.minTarget)
            .contentShape(Rectangle())
        }
        .buttonStyle(DSButtonStyle(isDisabled: loading))
        .disabled(loading)
        .accessibilityLabel("\(playing ? "停止试听" : "试听") \(voice.name)")
    }
}
