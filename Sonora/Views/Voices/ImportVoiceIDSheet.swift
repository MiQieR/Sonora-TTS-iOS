import SwiftUI
import UIKit

/// 导入已有 Voice ID 弹窗（支持导入在 Google AI Studio 或其他项目创建的 `voice_...` 持久化 ID）
struct ImportVoiceIDSheet: View {
    @EnvironmentObject private var appState: AppState
    @EnvironmentObject private var apiKeyStore: APIKeyStore
    @EnvironmentObject private var customVoiceStore: CustomVoiceStore
    @Environment(\.dismiss) private var dismiss
    @Environment(\.appTheme) private var theme

    @State private var rawVoiceID: String = ""
    @State private var displayName: String = ""
    @State private var verifyOnline: Bool = true
    @State private var isImporting: Bool = false
    @State private var errorMessage: String?

    private var cleanedID: String {
        GeminiTTSClient.normalizedVoicePathID(rawVoiceID)
    }

    private var looksValidID: Bool {
        let lower = cleanedID.lowercased()
        return lower.hasPrefix("voice_") || lower.hasPrefix("voicekey_")
    }

    var body: some View {
        let palette = theme.palette

        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: DS.Space.md) {
                    DSCard {
                        VStack(alignment: .leading, spacing: DS.Space.md) {
                            StudioPanelTitle(title: "导入 Voice ID", symbol: CustomVoiceSourceKind.imported.symbolName)

                            Text("粘贴你在 Google AI Studio 或 Gemini Voices API 创建的持久化音色 ID（通常以 voice_ 开头），导入后可直接在工作台选用。")
                                .font(.caption)
                                .foregroundStyle(palette.textSecondary)

                            VStack(alignment: .leading, spacing: DS.Space.xs) {
                                HStack {
                                    Text("Voice ID")
                                        .font(.caption.weight(.medium))
                                        .foregroundStyle(palette.textSecondary)
                                    Spacer()
                                    Button {
                                        if let pasted = UIPasteboard.general.string {
                                            rawVoiceID = pasted.trimmingCharacters(in: .whitespacesAndNewlines)
                                        }
                                    } label: {
                                        Label("粘贴", systemImage: "doc.on.clipboard")
                                            .font(.caption.weight(.medium))
                                    }
                                }
                                TextField("voice_abc123...", text: $rawVoiceID)
                                    .font(.system(.subheadline, design: .monospaced))
                                    .textInputAutocapitalization(.never)
                                    .autocorrectionDisabled()
                                    .textFieldStyle(.roundedBorder)
                            }

                            VStack(alignment: .leading, spacing: DS.Space.xs) {
                                Text("显示名称（可选）")
                                    .font(.caption.weight(.medium))
                                    .foregroundStyle(palette.textSecondary)
                                TextField("留空时自动读取云端名称或使用 ID", text: $displayName)
                                    .textFieldStyle(.roundedBorder)
                            }

                            DSHairlineDivider()

                            Toggle(isOn: $verifyOnline) {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("联网校验并同步试听样例")
                                        .font(.subheadline.weight(.medium))
                                        .foregroundStyle(palette.textPrimary)
                                    Text("自动拉取云端名称、描述与离线试听 WAV（需当前 Key 所属项目一致）")
                                        .font(.caption)
                                        .foregroundStyle(palette.textSecondary)
                                }
                            }
                            .tint(palette.accent)
                            .disabled(!apiKeyStore.hasEnabledKey)
                        }
                    }

                    if let errorMessage {
                        DSCard(padding: DS.Space.md) {
                            HStack(alignment: .top, spacing: DS.Space.sm) {
                                Image(systemName: "exclamationmark.triangle.fill")
                                    .foregroundStyle(palette.danger)
                                Text(errorMessage)
                                    .font(.caption)
                                    .foregroundStyle(palette.textPrimary)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                }
                .padding(.horizontal, DS.Space.lg)
                .padding(.top, DS.Space.md)
                .padding(.bottom, DS.Space.xl)
            }
            .scrollDismissesKeyboard(.interactively)
            .background { StudioAmbientBackground() }
            .navigationTitle("导入 Voice ID")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("取消") { dismiss() }
                }
            }
            .safeAreaInset(edge: .bottom, spacing: 0) {
                VStack(spacing: DS.Space.xs) {
                    DSPrimaryButton(
                        title: "导入到我的定制音色",
                        systemImage: CustomVoiceSourceKind.imported.symbolName,
                        isLoading: isImporting,
                        loadingText: "正在校验 Voice ID…",
                        isDisabled: cleanedID.isEmpty
                    ) {
                        importVoice()
                    }
                }
                .padding(.horizontal, DS.Space.lg)
                .padding(.vertical, DS.Space.sm)
                .background(palette.background)
                .overlay(alignment: .top) { DSHairlineDivider() }
            }
            .onAppear {
                if !apiKeyStore.hasEnabledKey {
                    verifyOnline = false
                }
            }
        }
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
    }

    private func importVoice() {
        errorMessage = nil
        let targetID = cleanedID
        guard !targetID.isEmpty else { return }

        if !looksValidID {
            errorMessage = "Voice ID 格式应以 voice_ 或 voicekey_ 开头，请检查是否复制完整。"
            return
        }

        if let existing = customVoiceStore.voice(withRemoteID: targetID) {
            errorMessage = "该 Voice ID 已存在（当前名称：「\(existing.displayName)」）。"
            return
        }

        let customName = displayName.trimmingCharacters(in: .whitespacesAndNewlines)

        let isStatelessKey = targetID.lowercased().hasPrefix("voicekey_")

        if verifyOnline && !isStatelessKey && apiKeyStore.hasEnabledKey {
            let keys = apiKeyStore.enabledKeysWithSecrets
            let baseURL = appState.customBaseURL
            isImporting = true
            Task {
                defer { isImporting = false }
                do {
                    let remote = try await appState.ttsClient.fetchVoice(
                        voiceID: targetID,
                        keys: keys,
                        preferredKeyID: nil,
                        baseURLString: baseURL,
                        onKeyAttempt: { keyID, status, errMsg in
                            Task { @MainActor in
                                apiKeyStore.recordResult(id: keyID, status: status, errorMessage: errMsg)
                            }
                        }
                    )
                    let resolvedName = customName.isEmpty
                        ? (remote.displayName?.isEmpty == false ? remote.displayName! : targetID)
                        : customName
                    let saved = try customVoiceStore.addVoice(
                        remoteVoiceID: remote.id,
                        displayName: resolvedName,
                        sourceKind: .imported,
                        prompt: remote.promptInput,
                        baseVoiceID: remote.baseVoice,
                        baseVoiceDisplayName: remote.baseVoice,
                        genderHint: remote.gender,
                        languageCode: remote.languageCode,
                        modelID: remote.model ?? GeminiTTSModel.flash38.rawValue,
                        sampleAudioData: remote.sampleAudioWAV,
                        boundKeyID: remote.usedKeyID,
                        boundKeyLabel: remote.usedKeyLabel,
                        expireTime: remote.expireTime
                    )
                    UINotificationFeedbackGenerator().notificationOccurred(.success)
                    dismiss()
                    appState.showToast("已导入「\(saved.displayName)」", style: .success)
                } catch {
                    errorMessage = "云端校验失败：\(error.localizedDescription)\n可关闭“联网校验”改为直接保存。"
                    UINotificationFeedbackGenerator().notificationOccurred(.error)
                }
            }
        } else {
            do {
                let resolvedName = customName.isEmpty ? targetID : customName
                let saved = try customVoiceStore.addVoice(
                    remoteVoiceID: targetID,
                    displayName: resolvedName,
                    sourceKind: .imported
                )
                UINotificationFeedbackGenerator().notificationOccurred(.success)
                dismiss()
                appState.showToast("已导入「\(saved.displayName)」", style: .success)
            } catch {
                errorMessage = "保存失败：\(error.localizedDescription)"
            }
        }
    }
}
