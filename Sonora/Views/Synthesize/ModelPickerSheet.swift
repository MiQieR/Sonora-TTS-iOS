import SwiftUI

struct ModelPickerSheet: View {
    @Binding var selectedModel: GeminiTTSModel
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        NavigationStack {
            ZStack {
                DS.ColorToken.background.ignoresSafeArea()

                ScrollView {
                    VStack(spacing: DS.Space.md) {
                        ForEach(GeminiTTSModel.allCases) { model in
                            let isSelected = model == selectedModel
                            Button {
                                UIImpactFeedbackGenerator(style: .light).impactOccurred()
                                selectedModel = model
                                dismiss()
                            } label: {
                                HStack(alignment: .top, spacing: DS.Space.md) {
                                    VStack(alignment: .leading, spacing: DS.Space.xs) {
                                        HStack(spacing: DS.Space.sm) {
                                            Text(model.displayName)
                                                .font(DS.Typography.title(scheme))
                                                .foregroundStyle(DS.ColorToken.textPrimary)
                                            DSBadge(
                                                text: model.badgeText,
                                                tint: isSelected ? DS.ColorToken.accent : DS.ColorToken.textSecondary,
                                                background: isSelected ? DS.ColorToken.accent.opacity(0.12) : DS.ColorToken.surfaceSecondary
                                            )
                                        }

                                        Text(model.summary)
                                            .font(DS.Typography.body(scheme))
                                            .foregroundStyle(DS.ColorToken.textSecondary)
                                            .lineSpacing(4)
                                            .fixedSize(horizontal: false, vertical: true)

                                        Text(model.rawValue)
                                            .font(.system(size: 12, weight: .regular, design: .monospaced))
                                            .foregroundStyle(DS.ColorToken.textTertiary)
                                            .padding(.top, 2)
                                    }

                                    Spacer(minLength: 0)

                                    Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                                        .font(.system(size: 20))
                                        .foregroundStyle(isSelected ? DS.ColorToken.accent : DS.ColorToken.hairline)
                                        .padding(.top, 2)
                                }
                                .padding(DS.Space.lg)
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
                            .accessibilityAddTraits(isSelected ? .isSelected : [])
                        }
                    }
                    .padding(DS.Space.lg)
                }
            }
            .navigationTitle("选择模型")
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
