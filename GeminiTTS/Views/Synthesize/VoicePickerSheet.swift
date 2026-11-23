import SwiftUI

struct VoicePickerSheet: View {
    @Binding var selectedVoice: TTSVoice
    @EnvironmentObject private var appState: AppState
    @EnvironmentObject private var audioPlayer: AudioPlayerManager
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var scheme

    @State private var searchText: String = ""
    @State private var selectedGender: VoiceGender = .all

    private var filteredVoices: [TTSVoice] {
        TTSVoice.allVoices.filter { voice in
            let matchesGender = selectedGender == .all || voice.gender == selectedGender
            guard matchesGender else { return false }
            let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            guard !query.isEmpty else { return true }
            return voice.name.lowercased().contains(query)
                || voice.styleCN.lowercased().contains(query)
                || voice.styleEN.lowercased().contains(query)
                || voice.descriptionCN.lowercased().contains(query)
        }
    }

    var body: some View {
        NavigationStack {
            ZStack {
                DS.ColorToken.background.ignoresSafeArea()

                VStack(spacing: 0) {
                    VStack(spacing: DS.Space.md) {
                        HStack(spacing: DS.Space.sm) {
                            Image(systemName: "magnifyingglass")
                                .font(.system(size: 14))
                                .foregroundStyle(DS.ColorToken.textSecondary)
                            TextField("搜索音色名称或风格（如 Kore、温暖）", text: $searchText)
                                .font(DS.Typography.body(scheme))
                                .submitLabel(.search)
                            if !searchText.isEmpty {
                                Button {
                                    searchText = ""
                                } label: {
                                    Image(systemName: "xmark.circle.fill")
                                        .foregroundStyle(DS.ColorToken.textTertiary)
                                        .frame(width: 28, height: 28)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(.horizontal, DS.Space.md)
                        .frame(height: 44)
                        .background(
                            RoundedRectangle(cornerRadius: DS.Radius.md, style: .continuous)
                                .fill(DS.ColorToken.surface)
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: DS.Radius.md, style: .continuous)
                                .strokeBorder(DS.ColorToken.hairline, lineWidth: 0.5)
                        )

                        Picker("性别", selection: $selectedGender) {
                            ForEach(VoiceGender.allCases) { gender in
                                Text(gender.rawValue).tag(gender)
                            }
                        }
                        .pickerStyle(.segmented)
                    }
                    .padding(.horizontal, DS.Space.lg)
                    .padding(.vertical, DS.Space.md)

                    DSHairlineDivider()

                    ScrollView {
                        LazyVStack(spacing: DS.Space.sm) {
                            ForEach(filteredVoices) { voice in
                                voiceRow(voice)
                            }

                            if filteredVoices.isEmpty {
                                VStack(spacing: DS.Space.sm) {
                                    Image(systemName: "waveform.slash")
                                        .font(.system(size: 28))
                                        .foregroundStyle(DS.ColorToken.textTertiary)
                                    Text("未找到匹配的音色")
                                        .font(DS.Typography.body(scheme))
                                        .foregroundStyle(DS.ColorToken.textSecondary)
                                }
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, DS.Space.xxl)
                            }
                        }
                        .padding(DS.Space.lg)
                    }
                    .scrollDismissesKeyboard(.interactively)
                }
            }
            .navigationTitle("预设音色（30）")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("完成") { dismiss() }
                        .font(DS.Typography.body(scheme))
                        .fontWeight(.medium)
                }
            }
        }
        .presentationDetents([.fraction(0.65), .fraction(0.88)])
        .presentationDragIndicator(.visible)
        .preferredColorScheme(appState.appearanceMode.colorScheme)
        .onDisappear {
            if case .voiceSample = audioPlayer.activeSource {
                audioPlayer.stop()
            }
        }
    }

    private func voiceRow(_ voice: TTSVoice) -> some View {
        let isSelected = voice.name == selectedVoice.name
        let isPlaying = audioPlayer.isPlayingVoiceSample(voice.name)
        let isLoading = appState.loadingSampleVoiceName == voice.name

        return HStack(spacing: DS.Space.md) {
            Button {
                UIImpactFeedbackGenerator(style: .light).impactOccurred()
                selectedVoice = voice
                dismiss()
            } label: {
                HStack(spacing: DS.Space.md) {
                    ZStack {
                        RoundedRectangle(cornerRadius: DS.Radius.sm, style: .continuous)
                            .fill(isSelected ? DS.ColorToken.accent : DS.ColorToken.surfaceSecondary)
                        Text(String(voice.name.prefix(1)))
                            .font(DS.Typography.title(scheme))
                            .foregroundStyle(isSelected ? .white : DS.ColorToken.textPrimary)
                    }
                    .frame(width: 40, height: 40)

                    VStack(alignment: .leading, spacing: 3) {
                        HStack(spacing: DS.Space.sm) {
                            Text(voice.name)
                                .font(DS.Typography.title(scheme))
                                .foregroundStyle(DS.ColorToken.textPrimary)
                            DSBadge(
                                text: voice.styleCN,
                                tint: isSelected ? DS.ColorToken.accent : DS.ColorToken.textSecondary,
                                background: isSelected ? DS.ColorToken.accent.opacity(0.12) : DS.ColorToken.surfaceSecondary
                            )
                            Text(voice.gender.rawValue)
                                .font(DS.Typography.caption(scheme))
                                .foregroundStyle(DS.ColorToken.textTertiary)
                        }
                        Text("\(voice.descriptionCN) · 音高\(voice.pitchCN)")
                            .font(DS.Typography.caption(scheme))
                            .foregroundStyle(DS.ColorToken.textSecondary)
                            .lineLimit(1)
                    }
                    Spacer(minLength: 0)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            DSIconButton(
                systemImage: isPlaying ? "stop.fill" : "play.fill",
                accessibilityLabel: isPlaying ? "停止试听 \(voice.name)" : "试听 \(voice.name)",
                tint: isPlaying ? .white : DS.ColorToken.accent,
                background: isPlaying ? DS.ColorToken.accent : DS.ColorToken.accent.opacity(0.10),
                isLoading: isLoading
            ) {
                appState.toggleVoiceSample(voice)
            }
        }
        .padding(.horizontal, DS.Space.md)
        .padding(.vertical, DS.Space.sm)
        .background(
            RoundedRectangle(cornerRadius: DS.Radius.lg, style: .continuous)
                .fill(DS.ColorToken.surface)
        )
        .overlay(
            RoundedRectangle(cornerRadius: DS.Radius.lg, style: .continuous)
                .strokeBorder(
                    isSelected ? DS.ColorToken.accent : DS.ColorToken.hairline,
                    lineWidth: isSelected ? 1.5 : 0.5
                )
        )
    }
}
