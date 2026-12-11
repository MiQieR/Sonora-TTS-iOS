import SwiftUI

struct LanguagePickerSheet: View {
    @Binding var selectedLanguage: TTSLanguage
    let detectedLanguageName: String?

    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var scheme
    @Environment(\.appTheme) private var theme
    @State private var searchText: String = ""

    private var filteredLanguages: [TTSLanguage] {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !query.isEmpty else { return TTSLanguage.allLanguages }
        return TTSLanguage.allLanguages.filter {
            $0.displayName.lowercased().contains(query)
                || $0.nativeName.lowercased().contains(query)
                || $0.code.lowercased().contains(query)
        }
    }

    var body: some View {
        let palette = theme.palette
        let warm = theme.usesWarmPaperStyle
        NavigationStack {
            ZStack {
                StudioAmbientBackground()

                VStack(spacing: 0) {
                    DSSearchField(prompt: "搜索语言名称或代码", text: $searchText)
                        .padding(.horizontal, DS.Space.lg)
                        .padding(.vertical, DS.Space.md)

                    DSHairlineDivider()

                    ScrollView {
                        LazyVStack(spacing: DS.Space.sm) {
                            if filteredLanguages.isEmpty {
                                ContentUnavailableView {
                                    Label("未找到匹配的语言", systemImage: "magnifyingglass")
                                } actions: {
                                    Button("清除搜索") { searchText = "" }
                                }
                            }
                            ForEach(filteredLanguages) { lang in
                                let isSelected = lang.code == selectedLanguage.code
                                Button {
                                    UIImpactFeedbackGenerator(style: .light).impactOccurred()
                                    selectedLanguage = lang
                                    dismiss()
                                } label: {
                                    HStack(spacing: DS.Space.md) {
                                        VStack(alignment: .leading, spacing: 2) {
                                            HStack(spacing: DS.Space.sm) {
                                                Text(lang.displayName)
                                                    .font(DS.Typography.title(scheme))
                                                    .foregroundStyle(palette.textPrimary)
                                                if lang.isAuto, let detected = detectedLanguageName {
                                                    DSBadge(
                                                        text: "当前文本：\(detected)",
                                                        tint: palette.accentDark,
                                                        background: palette.accentSurface
                                                    )
                                                }
                                            }
                                            Text(lang.isAuto ? "由 Gemini TTS 模型自动判定文本语种" : "\(lang.nativeName) · \(lang.code)")
                                                .font(DS.Typography.caption(scheme))
                                                .foregroundStyle(palette.textSecondary)
                                        }
                                        Spacer(minLength: 0)
                                        Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                                            .font(.system(size: 20))
                                            .foregroundStyle(isSelected ? palette.brandPrimary : palette.hairlineStrong)
                                    }
                                    .padding(.horizontal, DS.Space.lg)
                                    .padding(.vertical, DS.Space.md)
                                    .frame(minHeight: 56)
                                    .background(
                                        RoundedRectangle(cornerRadius: warm ? 16 : DS.Radius.lg, style: .continuous)
                                            .fill(palette.surface)
                                    )
                                    .overlay(
                                        RoundedRectangle(cornerRadius: warm ? 16 : DS.Radius.lg, style: .continuous)
                                            .strokeBorder(
                                                isSelected ? palette.brandPrimary : palette.hairline,
                                                lineWidth: isSelected ? 1.5 : palette.cardBorderWidth
                                            )
                                    )
                                }
                                .buttonStyle(DSButtonStyle())
                                .accessibilityAddTraits(isSelected ? .isSelected : [])
                            }
                        }
                        .padding(DS.Space.lg)
                    }
                    .scrollDismissesKeyboard(.interactively)
                }
            }
            .navigationTitle("选择语言")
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
    }
}
