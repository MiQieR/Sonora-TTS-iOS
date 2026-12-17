import SwiftUI
import UIKit

/// 未来「声音复刻」能力预览弹窗：展示官方三步流程、双存储模式与各语言逐字授权声明规范
struct VoiceReplicationPreviewSheet: View {
    @EnvironmentObject private var appState: AppState
    @Environment(\.dismiss) private var dismiss
    @Environment(\.appTheme) private var theme

    @State private var selectedChannel: VoiceReplicationAPIChannel = .googleCloud
    @State private var selectedLanguageCode: String = "zh-CN"

    private var availableStatements: [VoiceReplicationConsentStatement] {
        VoiceReplicationConsentCatalog.statements(for: selectedChannel)
    }

    private var currentStatement: VoiceReplicationConsentStatement {
        VoiceReplicationConsentCatalog.statement(for: selectedLanguageCode, channel: selectedChannel)
    }

    var body: some View {
        let palette = theme.palette
        let warm = theme.usesWarmPaperStyle

        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: DS.Space.md) {
                    DSCard {
                        VStack(alignment: .leading, spacing: DS.Space.md) {
                            HStack(spacing: DS.Space.sm) {
                                StudioPanelTitle(title: "声音复刻", symbol: CustomVoiceSourceKind.replicated.symbolName)
                                Spacer()
                                DSBadge(
                                    text: "即将推出",
                                    tint: warm ? palette.accentDark : palette.accent,
                                    background: palette.accentSurface
                                )
                            }

                            Text("通过一段本人参考录音和逐字朗读的授权声明，即可创建高度还原的高保真专属声线，并无缝接入工作台朗读。")
                                .font(.subheadline)
                                .foregroundStyle(palette.textSecondary)

                            VStack(alignment: .leading, spacing: DS.Space.sm) {
                                stepRow(number: "1", title: "录制或导入参考音频", detail: "同一位成年说话人的清晰干声，规格 \(VoiceReplicationConsentCatalog.requiredFormatDescription)")
                                stepRow(number: "2", title: "逐字朗读授权声明", detail: "由同一位说话人按所选语言逐字朗读 Google 官方授权文本，用于声纹一致性核验")
                                stepRow(number: "3", title: "选择保存方式并生成", detail: "支持云端托管（voice_…，1年活跃续期）或零服务端存储的临时密钥（voicekey_…）")
                            }
                        }
                    }

                    DSCard {
                        VStack(alignment: .leading, spacing: DS.Space.md) {
                            Text("官方逐字授权声明预览")
                                .font(.headline)
                                .foregroundStyle(palette.textPrimary)

                            Picker("API 渠道", selection: $selectedChannel) {
                                ForEach(VoiceReplicationAPIChannel.allCases) { channel in
                                    Text(channel.displayName).tag(channel)
                                }
                            }
                            .pickerStyle(.segmented)
                            .onChange(of: selectedChannel) { _, _ in
                                if !availableStatements.contains(where: { $0.languageCode == selectedLanguageCode }) {
                                    selectedLanguageCode = availableStatements.first?.languageCode ?? "zh-CN"
                                }
                            }

                            HStack {
                                Text("朗读语言")
                                    .font(.subheadline.weight(.medium))
                                    .foregroundStyle(palette.textPrimary)
                                Spacer()
                                Picker("朗读语言", selection: $selectedLanguageCode) {
                                    ForEach(availableStatements) { item in
                                        Text(item.languageDisplayName).tag(item.languageCode)
                                    }
                                }
                                .pickerStyle(.menu)
                            }

                            VStack(alignment: .leading, spacing: DS.Space.sm) {
                                Text("“\(currentStatement.statement)”")
                                    .font(.body.weight(.medium))
                                    .foregroundStyle(palette.textPrimary)
                                    .lineSpacing(5)
                                    .fixedSize(horizontal: false, vertical: true)
                                    .textSelection(.enabled)

                                HStack {
                                    Text(selectedChannel.detailSubtitle)
                                        .font(.caption2)
                                        .foregroundStyle(palette.textTertiary)
                                    Spacer()
                                    Button {
                                        UIPasteboard.general.string = currentStatement.statement
                                        appState.showToast("已复制授权声明文本", style: .success)
                                    } label: {
                                        Label("复制", systemImage: "doc.on.doc")
                                            .font(.caption.weight(.medium))
                                    }
                                }
                            }
                            .padding(DS.Space.md)
                            .background(palette.surfaceSecondary, in: RoundedRectangle(cornerRadius: DS.Radius.md, style: .continuous))
                            .overlay {
                                RoundedRectangle(cornerRadius: DS.Radius.md, style: .continuous)
                                    .strokeBorder(palette.hairline, lineWidth: palette.cardBorderWidth)
                            }
                        }
                    }
                }
                .padding(.horizontal, DS.Space.lg)
                .padding(.top, DS.Space.md)
                .padding(.bottom, DS.Space.xl)
            }
            .background { StudioAmbientBackground() }
            .navigationTitle("声音复刻预览")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("知道了") { dismiss() }
                }
            }
        }
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
    }

    private func stepRow(number: String, title: String, detail: String) -> some View {
        let palette = theme.palette
        let warm = theme.usesWarmPaperStyle
        return HStack(alignment: .top, spacing: DS.Space.md) {
            Text(number)
                .font(.caption.weight(.bold))
                .monospacedDigit()
                .foregroundStyle(warm ? palette.brandPrimary : palette.accent)
                .frame(width: 24, height: 24)
                .background(warm ? palette.brandBadgeBackground : palette.accentSurface, in: Circle())
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(palette.textPrimary)
                Text(detail)
                    .font(.caption)
                    .foregroundStyle(palette.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}
