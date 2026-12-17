import SwiftUI

struct VoicePickerSheet: View {
    let selectedSelection: VoiceSelection
    let onSelect: (VoiceSelection) -> Void

    @EnvironmentObject private var appState: AppState
    @EnvironmentObject private var customVoiceStore: CustomVoiceStore
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var scheme
    @Environment(\.appTheme) private var theme
    @Environment(\.dynamicTypeSize) private var typeSize

    @State private var searchText: String = ""
    @State private var selectedGender: VoiceGender = .all

    private var trimmedQuery: String {
        searchText.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var filteredCustomVoices: [CustomVoice] {
        customVoiceStore.filteredVoices(matching: trimmedQuery)
    }

    private var filteredVoices: [TTSVoice] {
        let query = trimmedQuery.lowercased()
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
        let palette = theme.palette

        NavigationStack {
            ZStack {
                StudioAmbientBackground()

                VStack(spacing: 0) {
                    VStack(spacing: DS.Space.md) {
                        DSSearchField(prompt: "搜索官方或我的定制音色", text: $searchText)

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
                        VStack(alignment: .leading, spacing: DS.Space.lg) {
                            if filteredCustomVoices.isEmpty && filteredVoices.isEmpty {
                                ContentUnavailableView {
                                    Label("未找到匹配的音色", systemImage: "magnifyingglass")
                                } actions: {
                                    Button("清除筛选") {
                                        searchText = ""
                                        selectedGender = .all
                                    }
                                }
                            } else {
                                if !filteredCustomVoices.isEmpty {
                                    VStack(alignment: .leading, spacing: DS.Space.sm) {
                                        Text("我的定制音色")
                                            .font(.subheadline.weight(.semibold))
                                            .foregroundStyle(palette.textSecondary)
                                        LazyVGrid(
                                            columns: [GridItem(typeSize.isAccessibilitySize ? .flexible() : .adaptive(minimum: 148), spacing: DS.Space.md)],
                                            spacing: DS.Space.md
                                        ) {
                                            ForEach(filteredCustomVoices) { custom in
                                                let selection = VoiceSelection.custom(custom)
                                                StudioSelectionTile(
                                                    selection: selection,
                                                    isSelected: selection == selectedSelection,
                                                    showsDetails: true
                                                ) {
                                                    UIImpactFeedbackGenerator(style: .light).impactOccurred()
                                                    onSelect(selection)
                                                    dismiss()
                                                }
                                            }
                                        }
                                    }
                                }

                                if !filteredVoices.isEmpty {
                                    VStack(alignment: .leading, spacing: DS.Space.sm) {
                                        if !filteredCustomVoices.isEmpty {
                                            Text("官方音色库")
                                                .font(.subheadline.weight(.semibold))
                                                .foregroundStyle(palette.textSecondary)
                                        }
                                        LazyVGrid(
                                            columns: [GridItem(typeSize.isAccessibilitySize ? .flexible() : .adaptive(minimum: 148), spacing: DS.Space.md)],
                                            spacing: DS.Space.md
                                        ) {
                                            ForEach(filteredVoices) { voice in
                                                let selection = VoiceSelection.prebuilt(voice)
                                                StudioVoiceTile(
                                                    voice: voice,
                                                    isSelected: selection == selectedSelection,
                                                    showsDetails: true
                                                ) {
                                                    UIImpactFeedbackGenerator(style: .light).impactOccurred()
                                                    onSelect(selection)
                                                    dismiss()
                                                }
                                            }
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
            .navigationTitle("选择音色")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button {
                        dismiss()
                        appState.selectedTab = .voices
                    } label: {
                        Label("音色工坊", systemImage: CustomVoiceSourceKind.designed.symbolName)
                            .font(.subheadline)
                    }
                }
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
