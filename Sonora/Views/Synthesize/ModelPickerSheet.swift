import SwiftUI

struct ModelPickerSheet: View {
    @Binding var selectedModel: GeminiTTSModel
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var scheme
    @Environment(\.appTheme) private var theme

    var body: some View {
        let palette = theme.palette
        let warm = theme.usesWarmPaperStyle
        NavigationStack {
            ZStack {
                StudioAmbientBackground()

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
                                                .foregroundStyle(palette.textPrimary)
                                            DSBadge(
                                                text: model.badgeText,
                                                tint: isSelected ? palette.accentDark : palette.textSecondary,
                                                background: isSelected ? palette.accentSurface : palette.surfaceSecondary
                                            )
                                        }

                                        Text(model.summary)
                                            .font(DS.Typography.body(scheme))
                                            .foregroundStyle(palette.textSecondary)
                                            .lineSpacing(4)
                                            .fixedSize(horizontal: false, vertical: true)

                                        Text(model.rawValue)
                                            .font(.system(size: 12, weight: .regular, design: .monospaced))
                                            .foregroundStyle(palette.textTertiary)
                                            .padding(.top, 2)
                                    }

                                    Spacer(minLength: 0)

                                    Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                                        .font(.system(size: 20))
                                        .foregroundStyle(isSelected ? palette.brandPrimary : palette.hairlineStrong)
                                        .padding(.top, 2)
                                }
                                .padding(DS.Space.lg)
                                .background(
                                    RoundedRectangle(cornerRadius: warm ? 18 : DS.Radius.lg, style: .continuous)
                                        .fill(palette.surface)
                                )
                                .overlay(
                                    RoundedRectangle(cornerRadius: warm ? 18 : DS.Radius.lg, style: .continuous)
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
