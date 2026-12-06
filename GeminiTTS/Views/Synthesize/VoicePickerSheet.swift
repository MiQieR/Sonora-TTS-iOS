import SwiftUI

struct VoicePickerSheet: View {
    @Binding var selectedVoice: TTSVoice
    @EnvironmentObject private var appState: AppState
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
                        VStack(alignment: .leading, spacing: DS.Space.md) {
                            Label("\(filteredVoices.count) 种音色 · 可离线试听", systemImage: "headphones")
                                .font(.caption).foregroundStyle(DS.ColorToken.textSecondary)
                            if filteredVoices.isEmpty {
                                ContentUnavailableView {
                                    Label("未找到匹配的音色", systemImage: "magnifyingglass")
                                } actions: {
                                    Button("清除筛选") {
                                        searchText = ""
                                        selectedGender = .all
                                    }
                                }
                            } else {
                                LazyVGrid(columns: [GridItem(typeSize.isAccessibilitySize ? .flexible() : .adaptive(minimum: 148), spacing: DS.Space.md)], spacing: DS.Space.md) {
                                    ForEach(filteredVoices) { voice in
                                        StudioVoiceTile(voice: voice, isSelected: voice == selectedVoice, showsDetails: true) {
                                            UIImpactFeedbackGenerator(style: .light).impactOccurred()
                                            selectedVoice = voice
                                            dismiss()
                                        }
                                    }
                                }
                            }
                        }
                        .padding(DS.Space.lg)
                    }
                    .scrollDismissesKeyboard(.interactively)
                }
            }
            .navigationTitle("音色库")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("完成") { dismiss() }
                        .font(DS.Typography.body(scheme))
                        .fontWeight(.medium)
                }
            }
        }
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
        .preferredColorScheme(appState.appearanceMode.colorScheme)
        .onDisappear { appState.stopVoicePreview() }
    }
}
