import SwiftUI

struct LanguagePickerSheet: View {
    @Binding var selectedLanguage: TTSLanguage
    let detectedLanguageName: String?

    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var scheme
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
        NavigationStack {
            ZStack {
                DS.ColorToken.background.ignoresSafeArea()

                VStack(spacing: 0) {
                    HStack(spacing: DS.Space.sm) {
                        Image(systemName: "magnifyingglass")
                            .font(.system(size: 14))
                            .foregroundStyle(DS.ColorToken.textSecondary)
                        TextField("搜索语言（中文、粤语、英语、日语…）", text: $searchText)
                            .font(DS.Typography.body(scheme))
                            .submitLabel(.search)
                        if !searchText.isEmpty {
                            Button { searchText = "" } label: {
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
                    .padding(.horizontal, DS.Space.lg)
                    .padding(.vertical, DS.Space.md)

                    DSHairlineDivider()

                    ScrollView {
                        LazyVStack(spacing: DS.Space.sm) {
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
                                                    .foregroundStyle(DS.ColorToken.textPrimary)
                                                if lang.isAuto, let detected = detectedLanguageName {
                                                    DSBadge(
                                                        text: "当前文本：\(detected)",
                                                        tint: DS.ColorToken.accent,
                                                        background: DS.ColorToken.accent.opacity(0.10)
                                                    )
                                                }
                                            }
                                            Text(lang.isAuto ? "由 Gemini TTS 模型自动判定文本语种" : "\(lang.nativeName) · \(lang.code)")
                                                .font(DS.Typography.caption(scheme))
                                                .foregroundStyle(DS.ColorToken.textSecondary)
                                        }
                                        Spacer(minLength: 0)
                                        Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                                            .font(.system(size: 20))
                                            .foregroundStyle(isSelected ? DS.ColorToken.accent : DS.ColorToken.hairline)
                                    }
                                    .padding(.horizontal, DS.Space.lg)
                                    .padding(.vertical, DS.Space.md)
                                    .frame(minHeight: 56)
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
                                .buttonStyle(DSButtonStyle())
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
        .presentationDetents([.fraction(0.62), .fraction(0.85)])
        .presentationDragIndicator(.visible)
    }
}
