import SwiftUI

struct SettingsView: View {
    @EnvironmentObject private var appState: AppState
    @EnvironmentObject private var apiKeyStore: APIKeyStore
    @EnvironmentObject private var libraryStore: SpeechLibraryStore
    @EnvironmentObject private var stylePresetStore: StylePresetStore
    @Environment(\.colorScheme) private var scheme

    @State private var showAddKeySheet = false
    @State private var showBatchImportSheet = false
    @State private var editingKey: APIKeyItem?
    @State private var testingKeyID: UUID?
    @State private var sampleCacheSizeBytes: Int64 = 0
    @State private var showBaseURLSheet = false

    private var appVersionLabel: String {
        let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0.1"
        let build = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "2"
        return "v\(version) (\(build))"
    }

    var body: some View {
        NavigationStack {
            ZStack {
                DS.ColorToken.background.ignoresSafeArea()

                ScrollView {
                    VStack(spacing: DS.Space.lg) {
                        apiKeyPoolSection
                        appearanceAndTemplatesSection
                        preferencesSection
                        storageSection
                    }
                    .padding(.horizontal, DS.Space.lg)
                    .padding(.top, DS.Space.md)
                    .padding(.bottom, 100)
                }
            }
            .navigationTitle("设置")
            .navigationBarTitleDisplayMode(.large)
            .task {
                await refreshCacheSize()
            }
            .sheet(isPresented: $showAddKeySheet) {
                AddOrEditKeySheet(existingItem: nil)
            }
            .sheet(item: $editingKey) { item in
                AddOrEditKeySheet(existingItem: item)
            }
            .sheet(isPresented: $showBatchImportSheet) {
                BatchImportKeysSheet()
            }
            .sheet(isPresented: $showBaseURLSheet) {
                BaseURLEditorSheet(baseURL: $appState.customBaseURL)
            }
        }
    }

    // MARK: - Multi-API Key Failover Pool

    private var apiKeyPoolSection: some View {
        VStack(alignment: .leading, spacing: DS.Space.sm) {
            HStack {
                Text("API 密钥池")
                    .font(DS.Typography.title(scheme))
                    .foregroundStyle(DS.ColorToken.textPrimary)
                Spacer()
                Text("出错自动顺延下一个")
                    .font(DS.Typography.caption(scheme))
                    .foregroundStyle(DS.ColorToken.textSecondary)
            }
            .padding(.horizontal, DS.Space.xs)

            DSCard(padding: DS.Space.lg) {
                VStack(spacing: DS.Space.md) {
                    if apiKeyStore.keys.isEmpty {
                        VStack(spacing: DS.Space.sm) {
                            Image(systemName: "key.horizontal")
                                .font(.system(size: 28, weight: .light))
                                .foregroundStyle(DS.ColorToken.textTertiary)
                            Text("暂未添加 Gemini API Key")
                                .font(DS.Typography.body(scheme))
                                .foregroundStyle(DS.ColorToken.textSecondary)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, DS.Space.md)
                    } else {
                        ForEach(Array(apiKeyStore.keys.enumerated()), id: \.element.id) { index, item in
                            keyRow(item, index: index)
                            if index < apiKeyStore.keys.count - 1 {
                                DSHairlineDivider()
                            }
                        }
                    }

                    DSHairlineDivider()

                    HStack(spacing: DS.Space.sm) {
                        Button {
                            showAddKeySheet = true
                        } label: {
                            Label("添加密钥", systemImage: "plus")
                                .font(DS.Typography.body(scheme))
                                .fontWeight(.semibold)
                                .foregroundStyle(.white)
                                .frame(maxWidth: .infinity)
                                .frame(height: 44)
                                .background(
                                    RoundedRectangle(cornerRadius: DS.Radius.sm, style: .continuous)
                                        .fill(DS.ColorToken.accent)
                                )
                        }
                        .buttonStyle(DSButtonStyle())

                        Button {
                            showBatchImportSheet = true
                        } label: {
                            Label("批量导入", systemImage: "text.badge.plus")
                                .font(DS.Typography.body(scheme))
                                .fontWeight(.medium)
                                .foregroundStyle(DS.ColorToken.textPrimary)
                                .frame(maxWidth: .infinity)
                                .frame(height: 44)
                                .background(
                                    RoundedRectangle(cornerRadius: DS.Radius.sm, style: .continuous)
                                        .fill(DS.ColorToken.surfaceSecondary)
                                )
                        }
                        .buttonStyle(DSButtonStyle())
                    }
                }
            }
        }
    }

    private func keyRow(_ item: APIKeyItem, index: Int) -> some View {
        VStack(alignment: .leading, spacing: DS.Space.sm) {
            HStack(spacing: DS.Space.sm) {
                Text("#\(index + 1)")
                    .font(.system(size: 12, weight: .semibold, design: .monospaced))
                    .foregroundStyle(DS.ColorToken.textTertiary)
                    .frame(width: 24, alignment: .leading)

                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: DS.Space.sm) {
                        Text(item.label)
                            .font(DS.Typography.body(scheme))
                            .fontWeight(.medium)
                            .foregroundStyle(item.isEnabled ? DS.ColorToken.textPrimary : DS.ColorToken.textTertiary)

                        statusBadge(item.lastStatus)
                    }

                    Text(item.maskedKey)
                        .font(.system(size: 12, design: .monospaced))
                        .foregroundStyle(DS.ColorToken.textSecondary)
                }

                Spacer(minLength: 0)

                Toggle("", isOn: Binding(
                    get: { item.isEnabled },
                    set: { _ in apiKeyStore.toggleEnabled(id: item.id) }
                ))
                .labelsHidden()
                .tint(DS.ColorToken.accent)
            }

            if let err = item.lastErrorMessage, !err.isEmpty {
                Text(err)
                    .font(DS.Typography.caption(scheme))
                    .foregroundStyle(DS.ColorToken.danger)
                    .lineLimit(2)
                    .padding(.leading, 32)
            }

            HStack(spacing: DS.Space.sm) {
                Spacer(minLength: 32)

                Button {
                    testKey(item)
                } label: {
                    HStack(spacing: 4) {
                        if testingKeyID == item.id {
                            ProgressView().scaleEffect(0.7)
                        } else {
                            Image(systemName: "bolt.horizontal")
                        }
                        Text("测试")
                    }
                    .font(DS.Typography.caption(scheme))
                    .foregroundStyle(DS.ColorToken.accent)
                    .padding(.horizontal, DS.Space.md)
                    .frame(height: 32)
                    .background(
                        RoundedRectangle(cornerRadius: DS.Radius.sm, style: .continuous)
                            .fill(DS.ColorToken.accent.opacity(0.10))
                    )
                }
                .buttonStyle(DSButtonStyle())
                .disabled(testingKeyID != nil)

                if index > 0 {
                    Button {
                        withAnimation(DS.Motion.spring) {
                            apiKeyStore.moveUp(id: item.id)
                        }
                    } label: {
                        Text("上移")
                            .font(DS.Typography.caption(scheme))
                            .foregroundStyle(DS.ColorToken.textPrimary)
                            .padding(.horizontal, DS.Space.md)
                            .frame(height: 32)
                            .background(
                                RoundedRectangle(cornerRadius: DS.Radius.sm, style: .continuous)
                                    .fill(DS.ColorToken.surfaceSecondary)
                            )
                    }
                    .buttonStyle(DSButtonStyle())
                }

                Button {
                    editingKey = item
                } label: {
                    Text("编辑")
                        .font(DS.Typography.caption(scheme))
                        .foregroundStyle(DS.ColorToken.textPrimary)
                        .padding(.horizontal, DS.Space.md)
                        .frame(height: 32)
                        .background(
                            RoundedRectangle(cornerRadius: DS.Radius.sm, style: .continuous)
                                .fill(DS.ColorToken.surfaceSecondary)
                        )
                }
                .buttonStyle(DSButtonStyle())

                Button(role: .destructive) {
                    withAnimation(DS.Motion.spring) {
                        apiKeyStore.delete(id: item.id)
                    }
                    appState.showToast("已删除密钥", style: .info)
                } label: {
                    Text("删除")
                        .font(DS.Typography.caption(scheme))
                        .foregroundStyle(DS.ColorToken.danger)
                        .padding(.horizontal, DS.Space.md)
                        .frame(height: 32)
                        .background(
                            RoundedRectangle(cornerRadius: DS.Radius.sm, style: .continuous)
                                .fill(DS.ColorToken.danger.opacity(0.10))
                        )
                }
                .buttonStyle(DSButtonStyle())
            }
        }
    }

    private func statusBadge(_ status: APIKeyStatus) -> some View {
        let color: Color
        switch status {
        case .healthy: color = DS.ColorToken.success
        case .rateLimited: color = DS.ColorToken.warning
        case .invalid, .failed: color = DS.ColorToken.danger
        case .untested: color = DS.ColorToken.textSecondary
        }
        return DSBadge(
            text: status.label,
            tint: color,
            background: color.opacity(0.12)
        )
    }

    // MARK: - Appearance & Style Templates Section

    private var appearanceAndTemplatesSection: some View {
        VStack(alignment: .leading, spacing: DS.Space.sm) {
            Text("外观与样板")
                .font(DS.Typography.title(scheme))
                .foregroundStyle(DS.ColorToken.textPrimary)
                .padding(.horizontal, DS.Space.xs)

            DSCard(padding: 0) {
                VStack(spacing: 0) {
                    VStack(alignment: .leading, spacing: DS.Space.sm) {
                        Text("界面主题")
                            .font(DS.Typography.body(scheme))
                            .foregroundStyle(DS.ColorToken.textPrimary)

                        Picker("界面主题", selection: $appState.appearanceMode) {
                            ForEach(AppAppearanceMode.allCases) { mode in
                                Text(mode.displayName).tag(mode)
                            }
                        }
                        .pickerStyle(.segmented)
                    }
                    .padding(.horizontal, DS.Space.lg)
                    .padding(.vertical, DS.Space.md)

                    DSHairlineDivider().padding(.leading, DS.Space.lg)

                    NavigationLink {
                        StylePresetManagerView()
                    } label: {
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("语气与表达样板")
                                    .font(DS.Typography.body(scheme))
                                    .foregroundStyle(DS.ColorToken.textPrimary)
                                Text("自定义合成页中快捷填入的语气按钮")
                                    .font(DS.Typography.caption(scheme))
                                    .foregroundStyle(DS.ColorToken.textSecondary)
                            }
                            Spacer()
                            Text("\(stylePresetStore.presets.count) 个")
                                .font(DS.Typography.caption(scheme))
                                .monospacedDigit()
                                .foregroundStyle(DS.ColorToken.textSecondary)
                            Image(systemName: "chevron.right")
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(DS.ColorToken.textTertiary)
                        }
                        .padding(.horizontal, DS.Space.lg)
                        .padding(.vertical, DS.Space.md)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    // MARK: - Preferences Section

    private var preferencesSection: some View {
        VStack(alignment: .leading, spacing: DS.Space.sm) {
            Text("音频与网络")
                .font(DS.Typography.title(scheme))
                .foregroundStyle(DS.ColorToken.textPrimary)
                .padding(.horizontal, DS.Space.xs)

            DSCard(padding: 0) {
                VStack(spacing: 0) {
                    Toggle(isOn: $appState.autoSaveToLibrary) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("生成后自动保存到语音库")
                                .font(DS.Typography.body(scheme))
                                .foregroundStyle(DS.ColorToken.textPrimary)
                            Text("关闭后可在生成结果中按需手动保存")
                                .font(DS.Typography.caption(scheme))
                                .foregroundStyle(DS.ColorToken.textSecondary)
                        }
                    }
                    .tint(DS.ColorToken.accent)
                    .padding(.horizontal, DS.Space.lg)
                    .padding(.vertical, DS.Space.md)

                    DSHairlineDivider().padding(.leading, DS.Space.lg)

                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("默认导出格式")
                                .font(DS.Typography.body(scheme))
                                .foregroundStyle(DS.ColorToken.textPrimary)
                            Text(appState.exportFormat.detailText)
                                .font(DS.Typography.caption(scheme))
                                .foregroundStyle(DS.ColorToken.textSecondary)
                        }
                        Spacer()
                        Picker("导出格式", selection: $appState.exportFormat) {
                            ForEach(ExportAudioFormat.allCases) { fmt in
                                Text(fmt.displayName).tag(fmt)
                            }
                        }
                        .pickerStyle(.menu)
                    }
                    .padding(.horizontal, DS.Space.lg)
                    .padding(.vertical, DS.Space.md)

                    DSHairlineDivider().padding(.leading, DS.Space.lg)

                    Button {
                        showBaseURLSheet = true
                    } label: {
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("API 服务器地址")
                                    .font(DS.Typography.body(scheme))
                                    .foregroundStyle(DS.ColorToken.textPrimary)
                                Text(appState.customBaseURL)
                                    .font(.system(size: 12, design: .monospaced))
                                    .foregroundStyle(DS.ColorToken.textSecondary)
                                    .lineLimit(1)
                            }
                            Spacer()
                            Image(systemName: "chevron.right")
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(DS.ColorToken.textTertiary)
                        }
                        .padding(.horizontal, DS.Space.lg)
                        .padding(.vertical, DS.Space.md)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    // MARK: - Storage & Version Section

    private var storageSection: some View {
        VStack(alignment: .leading, spacing: DS.Space.sm) {
            Text("存储与版本")
                .font(DS.Typography.title(scheme))
                .foregroundStyle(DS.ColorToken.textPrimary)
                .padding(.horizontal, DS.Space.xs)

            DSCard(padding: 0) {
                VStack(spacing: 0) {
                    HStack {
                        Text("已保存语音（\(libraryStore.items.count) 条）")
                            .font(DS.Typography.body(scheme))
                            .monospacedDigit()
                            .foregroundStyle(DS.ColorToken.textPrimary)
                        Spacer()
                        Text(ByteCountFormatter.string(fromByteCount: libraryStore.totalStorageBytes, countStyle: .file))
                            .font(DS.Typography.caption(scheme))
                            .monospacedDigit()
                            .foregroundStyle(DS.ColorToken.textSecondary)
                    }
                    .padding(.horizontal, DS.Space.lg)
                    .frame(minHeight: 50)

                    DSHairlineDivider().padding(.leading, DS.Space.lg)

                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("预设音色试听")
                                .font(DS.Typography.body(scheme))
                                .foregroundStyle(DS.ColorToken.textPrimary)
                            let bundledCount = VoiceSampleService.bundledVoiceCount()
                            Text("已内置 \(bundledCount) 种官方试听音频（离线可用）")
                                .font(DS.Typography.caption(scheme))
                                .monospacedDigit()
                                .foregroundStyle(DS.ColorToken.textSecondary)
                        }
                        Spacer()
                        if sampleCacheSizeBytes > 0 {
                            Button {
                                Task {
                                    await appState.voiceSampleService.clearCache()
                                    await refreshCacheSize()
                                    appState.showToast("已清理额外试听缓存", style: .success)
                                }
                            } label: {
                                Text("清理缓存")
                                    .font(DS.Typography.caption(scheme))
                                    .fontWeight(.medium)
                                    .foregroundStyle(DS.ColorToken.accent)
                                    .padding(.horizontal, DS.Space.md)
                                    .frame(height: 36)
                                    .background(
                                        RoundedRectangle(cornerRadius: DS.Radius.sm, style: .continuous)
                                            .fill(DS.ColorToken.accent.opacity(0.10))
                                    )
                            }
                            .buttonStyle(DSButtonStyle())
                        }
                    }
                    .padding(.horizontal, DS.Space.lg)
                    .padding(.vertical, DS.Space.md)

                    DSHairlineDivider().padding(.leading, DS.Space.lg)

                    HStack {
                        Text("应用版本")
                            .font(DS.Typography.body(scheme))
                            .foregroundStyle(DS.ColorToken.textPrimary)
                        Spacer()
                        Text(appVersionLabel)
                            .font(DS.Typography.caption(scheme))
                            .monospacedDigit()
                            .foregroundStyle(DS.ColorToken.textSecondary)
                    }
                    .padding(.horizontal, DS.Space.lg)
                    .frame(minHeight: 50)
                }
            }
        }
    }

    private func testKey(_ item: APIKeyItem) {
        guard let secret = apiKeyStore.secret(for: item.id) else {
            appState.showToast("未在 Keychain 中找到密钥内容", style: .error)
            return
        }
        testingKeyID = item.id
        Task {
            let result = await appState.ttsClient.testAPIKey(secret, baseURLString: appState.customBaseURL)
            apiKeyStore.recordResult(
                id: item.id,
                status: result.status,
                errorMessage: result.status == .healthy ? nil : result.message
            )
            testingKeyID = nil
            appState.showToast(
                "\(item.label)：\(result.message)",
                style: result.status == .healthy ? .success : .error
            )
        }
    }

    private func refreshCacheSize() async {
        sampleCacheSizeBytes = await appState.voiceSampleService.totalCacheSizeBytes()
    }
}

// MARK: - Add / Edit Key Sheet (防误触关闭保护)

private struct AddOrEditKeySheet: View {
    let existingItem: APIKeyItem?

    @EnvironmentObject private var appState: AppState
    @EnvironmentObject private var apiKeyStore: APIKeyStore
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var scheme

    @State private var label: String = ""
    @State private var rawKey: String = ""
    @State private var revealKey: Bool = false

    private var hasUnsavedInput: Bool {
        !label.trimmingCharacters(in: .whitespaces).isEmpty || !rawKey.trimmingCharacters(in: .whitespaces).isEmpty
    }

    var body: some View {
        NavigationStack {
            ZStack {
                DS.ColorToken.background.ignoresSafeArea()

                ScrollView {
                    VStack(alignment: .leading, spacing: DS.Space.lg) {
                        VStack(alignment: .leading, spacing: DS.Space.sm) {
                            Text("备注名称")
                                .font(DS.Typography.caption(scheme))
                                .foregroundStyle(DS.ColorToken.textSecondary)
                            TextField("例如：主力账号、备用 Key", text: $label)
                                .font(DS.Typography.body(scheme))
                                .padding(.horizontal, DS.Space.md)
                                .frame(height: 46)
                                .background(
                                    RoundedRectangle(cornerRadius: DS.Radius.sm, style: .continuous)
                                        .fill(DS.ColorToken.surface)
                                )
                                .overlay(
                                    RoundedRectangle(cornerRadius: DS.Radius.sm, style: .continuous)
                                        .strokeBorder(DS.ColorToken.hairline, lineWidth: 0.5)
                                )
                        }

                        VStack(alignment: .leading, spacing: DS.Space.sm) {
                            Text(existingItem == nil ? "Gemini API Key" : "更新 API Key（留空则保持不变）")
                                .font(DS.Typography.caption(scheme))
                                .foregroundStyle(DS.ColorToken.textSecondary)

                            HStack(spacing: DS.Space.xs) {
                                Group {
                                    if revealKey {
                                        TextField("AIzaSy...", text: $rawKey)
                                    } else {
                                        SecureField("AIzaSy...", text: $rawKey)
                                    }
                                }
                                .font(.system(size: 14, design: .monospaced))
                                .textInputAutocapitalization(.never)
                                .autocorrectionDisabled()

                                DSIconButton(
                                    systemImage: revealKey ? "eye.slash" : "eye",
                                    accessibilityLabel: revealKey ? "隐藏密钥" : "显示密钥",
                                    tint: DS.ColorToken.textSecondary
                                ) {
                                    revealKey.toggle()
                                }
                            }
                            .padding(.leading, DS.Space.md)
                            .padding(.trailing, DS.Space.xs)
                            .frame(height: 46)
                            .background(
                                RoundedRectangle(cornerRadius: DS.Radius.sm, style: .continuous)
                                    .fill(DS.ColorToken.surface)
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: DS.Radius.sm, style: .continuous)
                                    .strokeBorder(DS.ColorToken.hairline, lineWidth: 0.5)
                            )

                            Text("密钥加密保存在本机 iOS Keychain 中，仅用于直连您配置的 Gemini API 端点。")
                                .font(DS.Typography.caption(scheme))
                                .foregroundStyle(DS.ColorToken.textSecondary)
                        }

                        DSPrimaryButton(
                            title: existingItem == nil ? "保存密钥" : "更新密钥",
                            isDisabled: existingItem == nil && rawKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                        ) {
                            save()
                        }
                    }
                    .padding(DS.Space.lg)
                }
            }
            .navigationTitle(existingItem == nil ? "添加 API Key" : "编辑 API Key")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("取消") { dismiss() }
                }
            }
            .onAppear {
                if let existingItem {
                    label = existingItem.label
                }
            }
        }
        .presentationDetents([.fraction(0.60)])
        .presentationDragIndicator(.visible)
        .interactiveDismissDisabled(hasUnsavedInput)
        .preferredColorScheme(appState.appearanceMode.colorScheme)
    }

    private func save() {
        do {
            if let existingItem {
                try apiKeyStore.updateKey(id: existingItem.id, label: label, newRawKey: rawKey)
                appState.showToast("密钥已更新", style: .success)
            } else {
                try apiKeyStore.addKey(label: label, rawKey: rawKey)
                appState.showToast("已添加到密钥池", style: .success)
            }
            dismiss()
        } catch {
            appState.showToast(error.localizedDescription, style: .error)
        }
    }
}

// MARK: - Batch Import Keys Sheet (防误触关闭保护)

private struct BatchImportKeysSheet: View {
    @EnvironmentObject private var appState: AppState
    @EnvironmentObject private var apiKeyStore: APIKeyStore
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var scheme

    @State private var multilineKeys: String = ""

    var body: some View {
        NavigationStack {
            ZStack {
                DS.ColorToken.background.ignoresSafeArea()

                ScrollView {
                    VStack(alignment: .leading, spacing: DS.Space.lg) {
                        Text("每行输入一个 API Key，也支持“备注名: AIza...”格式。")
                            .font(DS.Typography.caption(scheme))
                            .foregroundStyle(DS.ColorToken.textSecondary)

                        TextEditor(text: $multilineKeys)
                            .font(.system(size: 13, design: .monospaced))
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .scrollContentBackground(.hidden)
                            .padding(DS.Space.md)
                            .frame(minHeight: 160)
                            .background(
                                RoundedRectangle(cornerRadius: DS.Radius.md, style: .continuous)
                                    .fill(DS.ColorToken.surface)
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: DS.Radius.md, style: .continuous)
                                    .strokeBorder(DS.ColorToken.hairline, lineWidth: 0.5)
                            )

                        DSPrimaryButton(
                            title: "导入到密钥池",
                            isDisabled: multilineKeys.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                        ) {
                            do {
                                let count = try apiKeyStore.addBatchKeys(from: multilineKeys)
                                appState.showToast("已成功导入 \(count) 个密钥", style: .success)
                                dismiss()
                            } catch {
                                appState.showToast(error.localizedDescription, style: .error)
                            }
                        }
                    }
                    .padding(DS.Space.lg)
                }
            }
            .navigationTitle("批量导入密钥")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("取消") { dismiss() }
                }
            }
        }
        .presentationDetents([.fraction(0.65)])
        .presentationDragIndicator(.visible)
        .interactiveDismissDisabled(!multilineKeys.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        .preferredColorScheme(appState.appearanceMode.colorScheme)
    }
}

// MARK: - Base URL Sheet

private struct BaseURLEditorSheet: View {
    @Binding var baseURL: String
    @EnvironmentObject private var appState: AppState
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var scheme

    @State private var draftURL: String = ""

    var body: some View {
        NavigationStack {
            ZStack {
                DS.ColorToken.background.ignoresSafeArea()

                VStack(alignment: .leading, spacing: DS.Space.lg) {
                    TextField("https://generativelanguage.googleapis.com", text: $draftURL)
                        .font(.system(size: 14, design: .monospaced))
                        .keyboardType(.URL)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .padding(.horizontal, DS.Space.md)
                        .frame(height: 46)
                        .background(
                            RoundedRectangle(cornerRadius: DS.Radius.sm, style: .continuous)
                                .fill(DS.ColorToken.surface)
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: DS.Radius.sm, style: .continuous)
                                .strokeBorder(DS.ColorToken.hairline, lineWidth: 0.5)
                        )

                    Button("恢复默认官方地址") {
                        draftURL = GeminiTTSClient.defaultBaseURL
                    }
                    .font(DS.Typography.caption(scheme))
                    .foregroundStyle(DS.ColorToken.accent)

                    DSPrimaryButton(title: "保存地址") {
                        let cleaned = draftURL.trimmingCharacters(in: .whitespacesAndNewlines)
                        baseURL = cleaned.isEmpty ? GeminiTTSClient.defaultBaseURL : cleaned
                        dismiss()
                    }

                    Spacer()
                }
                .padding(DS.Space.lg)
            }
            .navigationTitle("API 服务器地址")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("取消") { dismiss() }
                }
            }
            .onAppear {
                draftURL = baseURL
            }
        }
        .presentationDetents([.fraction(0.45)])
        .presentationDragIndicator(.visible)
        .preferredColorScheme(appState.appearanceMode.colorScheme)
    }
}
