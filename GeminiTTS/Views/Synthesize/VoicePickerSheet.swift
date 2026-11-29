import SwiftUI

struct VoicePickerSheet: View {
    @Binding var selectedVoice: TTSVoice
    @EnvironmentObject private var appState: AppState
    @EnvironmentObject private var audioPlayer: AudioPlayerManager
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var scheme
    @Environment(\.dynamicTypeSize) private var typeSize

    @State private var searchText: String = ""
    @State private var selectedGender: VoiceGender = .all

    private var filteredVoices: [TTSVoice] {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return TTSVoice.allVoices.filter { voice in
            let matchesGender = selectedGender == .all || voice.gender == selectedGender
            guard matchesGender else { return false }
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
                        DSSearchField(prompt: "搜索音色名称或风格", text: $searchText)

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
                                ContentUnavailableView {
                                    Label("未找到匹配的音色", systemImage: "magnifyingglass")
                                } actions: {
                                    Button("清除筛选") {
                                        searchText = ""
                                        selectedGender = .all
                                    }
                                }
                            }
                        }
                        .padding(DS.Space.lg)
                    }
                    .scrollDismissesKeyboard(.interactively)
                }
            }
            .navigationTitle("选择音色")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("完成") { dismiss() }
                        .font(DS.Typography.body(scheme))
                        .fontWeight(.medium)
                }
            }
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
        .preferredColorScheme(appState.appearanceMode.colorScheme)
        .onDisappear { appState.stopVoicePreview() }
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
                    if !typeSize.isAccessibilitySize {
                        ZStack {
                            RoundedRectangle(cornerRadius: DS.Radius.sm, style: .continuous)
                                .fill(isSelected ? DS.ColorToken.accent : DS.ColorToken.surfaceSecondary)
                            Text(String(voice.name.prefix(1)))
                                .font(DS.Typography.title(scheme))
                                .foregroundStyle(isSelected ? .white : DS.ColorToken.textPrimary)
                        }
                        .frame(width: 40, height: 40)
                        .accessibilityHidden(true)
                    }

                    VStack(alignment: .leading, spacing: 3) {
                        HStack(spacing: DS.Space.xs) {
                            Text(voice.name)
                                .font(DS.Typography.title(scheme))
                                .foregroundStyle(DS.ColorToken.textPrimary)
                            if isSelected {
                                Image(systemName: "checkmark.circle.fill")
                                    .font(.caption).foregroundStyle(DS.ColorToken.accent)
                                    .accessibilityHidden(true)
                            }
                        }
                        Text("\(voice.styleCN) · \(voice.gender.rawValue) · 音高\(voice.pitchCN)")
                            .font(DS.Typography.caption(scheme))
                            .foregroundStyle(DS.ColorToken.textSecondary)
                        Text(voice.descriptionCN)
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 0)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .multilineTextAlignment(.leading)
            .accessibilityAddTraits(isSelected ? .isSelected : [])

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
