import SwiftUI
import UniformTypeIdentifiers

struct SettingsView: View {
    @EnvironmentObject private var appState: AppState
    @EnvironmentObject private var apiKeyStore: APIKeyStore
    @EnvironmentObject private var library: SpeechLibraryStore
    @EnvironmentObject private var presets: StylePresetStore
    @State private var sheet: SettingsSheet?
    @State private var deleteKey: APIKeyItem?
    @State private var testingID: UUID?
    @State private var isCheckingUpdate = false
    @State private var updateStatusText: String?
    @State private var isShowingBackupImporter = false
    @State private var isInspectingBackup = false
    @State private var pendingExportPayload: ExportPayload?
    @State private var activeImportReport: BackupInspectionReport?

    private enum SettingsSheet: Identifiable {
        case add, edit(APIKeyItem), batch, server, update(AppUpdateInfo), exportData, importData(BackupInspectionReport)
        var id: String {
            switch self {
            case .add: "add"
            case .edit(let item): item.id.uuidString
            case .batch: "batch"
            case .server: "server"
            case .update(let info): "update-\(info.id)"
            case .exportData: "exportData"
            case .importData(let report): "importData-\(report.id.uuidString)"
            }
        }
    }

    var body: some View {
        let palette = appState.appTheme.palette
        NavigationStack {
            Form {
                Section {
                    if apiKeyStore.keys.isEmpty {
                        Label {
                            VStack(alignment: .leading, spacing: DS.Space.xs) {
                                Text("尚未配置 API 密钥").font(.headline)
                                Text("合成需要密钥，试听内置音色不需要。")
                                    .font(.subheadline).foregroundStyle(.secondary)
                            }
                        } icon: {
                            Image(systemName: "key.fill")
                                .foregroundStyle(palette.accent)
                                .frame(width: 32, height: 32)
                                .background(palette.accentSurface, in: RoundedRectangle(cornerRadius: DS.Radius.sm))
                        }
                        .padding(.vertical, DS.Space.xs)
                    }
                    ForEach(apiKeyStore.keys) { key in keyRow(key) }
                    Button { sheet = .add } label: { Label("添加密钥", systemImage: "plus") }
                    Button { sheet = .batch } label: { Label("批量导入", systemImage: "text.badge.plus") }
                    Button { sheet = .server } label: {
                        LabeledContent {
                            HStack(spacing: DS.Space.xs) {
                                Text(URL(string: appState.customBaseURL)?.host ?? "检查地址")
                                    .lineLimit(1).truncationMode(.middle)
                                Image(systemName: "chevron.right").font(.caption2)
                            }
                            .foregroundStyle(.secondary)
                        } label: { Text("服务器地址").foregroundStyle(.primary) }
                    }
                } header: {
                    StudioPanelTitle(title: "API 连接", symbol: "antenna.radiowaves.left.and.right")
                } footer: {
                    Text("密钥保存在本机钥匙串。合成时按顺序使用已启用的密钥，失败后尝试下一条。")
                }
                .listRowBackground(palette.surface)

                Section {
                    Toggle("自动保存到语音库", isOn: $appState.autoSaveToLibrary)
                    PlaybackRateSetting()
                    Picker("导出格式", selection: $appState.exportFormat) {
                        ForEach(ExportAudioFormat.allCases) { Text($0.displayName).tag($0) }
                    }
                    NavigationLink {
                        StylePresetManagerView()
                    } label: {
                        LabeledContent("语气样板", value: "\(presets.presets.count) 个")
                    }
                } header: { StudioPanelTitle(title: "合成与播放", symbol: "waveform") }
                .listRowBackground(palette.surface)
                Section {
                    ThemeSelectorRow(selection: $appState.appTheme)
                        .listRowInsets(EdgeInsets(top: 12, leading: 14, bottom: 12, trailing: 14))
                    Picker("外观模式", selection: $appState.appearanceMode) {
                        ForEach(AppAppearanceMode.allCases) { Text($0.displayName).tag($0) }
                    }
                } header: { StudioPanelTitle(title: "外观", symbol: "circle.lefthalf.filled") }
                .listRowBackground(palette.surface)
                Section {
                    LabeledContent("语音库", value: "\(library.items.count) 条 · \(ByteCountFormatter.string(fromByteCount: library.totalStorageBytes, countStyle: .file))")
                    LabeledContent("离线试听", value: "\(Self.sampleCount) 种音色")
                } header: { StudioPanelTitle(title: "本机信息", symbol: "internaldrive") }
                .listRowBackground(palette.surface)

                Section {
                    Button { sheet = .exportData } label: {
                        LabeledContent {
                            Image(systemName: "chevron.right")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        } label: {
                            Label("导出数据", systemImage: "square.and.arrow.up")
                                .foregroundStyle(.primary)
                        }
                    }
                    Button { isShowingBackupImporter = true } label: {
                        LabeledContent {
                            if isInspectingBackup {
                                ProgressView()
                                    .controlSize(.small)
                            } else {
                                Image(systemName: "chevron.right")
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                        } label: {
                            Label("导入数据", systemImage: "square.and.arrow.down")
                                .foregroundStyle(.primary)
                        }
                    }
                    .disabled(isInspectingBackup)
                } header: { StudioPanelTitle(title: "数据备份", symbol: "archivebox") }
                .listRowBackground(palette.surface)

                Section {
                    if let version = Self.appVersion, let build = Self.appBuild {
                        LabeledContent("应用版本", value: "\(version) (\(build))")
                    }
                    Button { checkForUpdates() } label: {
                        LabeledContent {
                            if isCheckingUpdate {
                                ProgressView()
                                    .controlSize(.small)
                            } else if let updateStatusText {
                                Text(updateStatusText)
                                    .foregroundStyle(.secondary)
                            } else {
                                Image(systemName: "chevron.right")
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                        } label: {
                            Label("检查更新", systemImage: "arrow.triangle.2.circlepath")
                                .foregroundStyle(.primary)
                        }
                    }
                    .disabled(isCheckingUpdate)
                    Link(destination: AppUpdateChecker.repositoryURL) {
                        LabeledContent {
                            HStack(spacing: DS.Space.xs) {
                                Text(AppUpdateChecker.repository)
                                    .lineLimit(1)
                                    .truncationMode(.middle)
                                Image(systemName: "arrow.up.right")
                                    .font(.caption2)
                            }
                            .foregroundStyle(.secondary)
                        } label: {
                            Label("GitHub 项目", systemImage: "chevron.left.forwardslash.chevron.right")
                                .foregroundStyle(.primary)
                        }
                    }
                } header: { StudioPanelTitle(title: "关于", symbol: "info.circle") }
                .listRowBackground(palette.surface)
            }
            .scrollContentBackground(.hidden)
            .background { StudioAmbientBackground() }
            .textCase(nil)
            .navigationTitle("设置")
            .safeAreaInset(edge: .bottom, spacing: 0) {
                if appState.shouldShowMiniPlayer { MiniPlayerBar() }
            }
            .sheet(item: $sheet, onDismiss: {
                if let payload = pendingExportPayload {
                    pendingExportPayload = nil
                    appState.activeExportPayload = payload
                }
                if let report = activeImportReport {
                    activeImportReport = nil
                    report.cleanup()
                }
            }) { destination in
                Group {
                    switch destination {
                    case .add: KeyEditorSheet(existing: nil)
                    case .edit(let item): KeyEditorSheet(existing: item)
                    case .batch: BatchImportKeysSheet()
                    case .server: BaseURLEditorSheet(baseURL: $appState.customBaseURL)
                    case .update(let info):
                        UpdateAvailableSheet(info: info)
                    case .exportData:
                        ExportDataSheet { payload in
                            pendingExportPayload = payload
                        }
                    case .importData(let report):
                        ImportDataSheet(report: report)
                    }
                }
                .presentationDetents([.medium, .large])
                .presentationDragIndicator(.visible)
                .tint(palette.accent)
                .environment(\.appTheme, appState.appTheme)
                .preferredColorScheme(appState.appearanceMode.colorScheme)
            }
            .fileImporter(
                isPresented: $isShowingBackupImporter,
                allowedContentTypes: [.zip],
                allowsMultipleSelection: false
            ) { result in
                handleBackupFileSelection(result)
            }
            .alert("删除 API 密钥？", isPresented: Binding(
                get: { deleteKey != nil },
                set: { if !$0 { deleteKey = nil } }
            ), presenting: deleteKey) { key in
                Button("取消", role: .cancel) {}
                Button("删除", role: .destructive) {
                    do { try apiKeyStore.delete(id: key.id) }
                    catch { appState.showToast(error.localizedDescription, style: .error) }
                }
            } message: { key in
                Text("“\(key.label)”将从本机移除，已生成的语音不会受到影响。")
            }
        }
    }

    private static let sampleCount = VoiceSampleService.bundledVoiceCount()
    private static let appVersion = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String
    private static let appBuild = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String

    private func handleBackupFileSelection(_ result: Result<[URL], Error>) {
        guard !isInspectingBackup else { return }
        switch result {
        case .failure(let error):
            appState.showToast("无法读取备份文件：\(error.localizedDescription)", style: .error)
        case .success(let urls):
            guard let sourceURL = urls.first else { return }
            let didAccess = sourceURL.startAccessingSecurityScopedResource()
            let tempCopy = FileManager.default.temporaryDirectory
                .appendingPathComponent("Sonora_Import_\(UUID().uuidString).zip")
            do {
                try FileManager.default.copyItem(at: sourceURL, to: tempCopy)
                if didAccess { sourceURL.stopAccessingSecurityScopedResource() }
            } catch {
                if didAccess { sourceURL.stopAccessingSecurityScopedResource() }
                appState.showToast("无法读取备份文件：\(error.localizedDescription)", style: .error)
                return
            }

            isInspectingBackup = true
            Task {
                defer {
                    isInspectingBackup = false
                    try? FileManager.default.removeItem(at: tempCopy)
                }
                do {
                    let report = try await AppBackupService(appState: appState).inspectBackup(at: tempCopy)
                    activeImportReport = report
                    sheet = .importData(report)
                } catch {
                    appState.showToast(error.localizedDescription, style: .error)
                }
            }
        }
    }

    private func checkForUpdates() {
        guard !isCheckingUpdate else { return }
        let currentVersion = Self.appVersion ?? "0.0.0"
        isCheckingUpdate = true
        updateStatusText = nil
        Task {
            defer { isCheckingUpdate = false }
            do {
                let result = try await AppUpdateChecker().checkForUpdates(currentVersion: currentVersion)
                switch result {
                case .updateAvailable(let info):
                    updateStatusText = "发现 \(info.headlineTagName)"
                    sheet = .update(info)
                case .upToDate(let current, _):
                    updateStatusText = "已是最新"
                    appState.showToast("当前已是最新版本（v\(current)）", style: .success)
                }
            } catch {
                appState.showToast(error.localizedDescription, style: .error)
            }
        }
    }

    private func keyRow(_ key: APIKeyItem) -> some View {
        VStack(alignment: .leading, spacing: DS.Space.xs) {
            HStack(spacing: DS.Space.sm) {
                Toggle(isOn: Binding(get: { key.isEnabled }, set: { _ in apiKeyStore.toggleEnabled(id: key.id) })) {
                    VStack(alignment: .leading, spacing: DS.Space.xs) {
                        Text(key.label).font(.headline)
                        Text(key.maskedKey).font(.caption.monospaced()).foregroundStyle(.secondary)
                    }
                }
                .accessibilityLabel("启用 \(key.label)")
                Menu {
                    Button("测试连接", systemImage: "bolt") { testKey(key) }
                        .disabled(testingID != nil)
                    Button("提高优先级", systemImage: "arrow.up") { apiKeyStore.moveUp(id: key.id) }
                        .disabled(apiKeyStore.keys.first?.id == key.id)
                    Button("编辑", systemImage: "pencil") { sheet = .edit(key) }
                    Button("删除", systemImage: "trash", role: .destructive) { deleteKey = key }
                } label: {
                    Image(systemName: "ellipsis.circle")
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .accessibilityLabel("\(key.label) 的操作")
            }
            if testingID == key.id {
                ProgressView("正在测试连接…").font(.caption)
            } else {
                Text(key.isEnabled ? key.lastStatus.label : "未启用")
                    .font(.caption.weight(.medium))
                    .foregroundStyle(key.isEnabled && key.lastStatus == .healthy ? DS.ColorToken.success : DS.ColorToken.textSecondary)
                if let error = key.lastErrorMessage {
                    Text(error).font(.caption).foregroundStyle(DS.ColorToken.danger).textSelection(.enabled)
                }
            }
        }
        .padding(.vertical, DS.Space.xs)
    }

    private func testKey(_ item: APIKeyItem) {
        guard let secret = apiKeyStore.secret(for: item.id) else {
            appState.showToast("钥匙串中没有这条密钥，请重新编辑。", style: .error)
            return
        }
        let endpoint = appState.customBaseURL
        testingID = item.id
        Task {
            let result = await appState.ttsClient.testAPIKey(secret, baseURLString: endpoint)
            testingID = nil
            guard endpoint == appState.customBaseURL, apiKeyStore.secret(for: item.id) == secret else { return }
            apiKeyStore.recordResult(id: item.id, status: result.status, errorMessage: result.status == .healthy ? nil : result.message)
        }
    }
}

private struct ThemeSelectorRow: View {
    @Binding var selection: AppTheme
    @Environment(\.appTheme) private var activeTheme

    var body: some View {
        VStack(alignment: .leading, spacing: DS.Space.sm) {
            Text("主题风格")
                .font(.subheadline.weight(.medium))
                .foregroundStyle(activeTheme.palette.textPrimary)

            HStack(spacing: DS.Space.md) {
                ForEach(AppTheme.allCases) { theme in
                    themeOptionCard(theme)
                }
            }
        }
    }

    private func themeOptionCard(_ theme: AppTheme) -> some View {
        let isSelected = selection == theme
        let preview = theme.palette
        let activePalette = activeTheme.palette

        return Button {
            guard selection != theme else { return }
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            withAnimation(DS.Motion.quick) {
                selection = theme
            }
        } label: {
            VStack(alignment: .leading, spacing: DS.Space.sm) {
                // 迷你界面缩略预览
                VStack(spacing: 5) {
                    HStack(spacing: 4) {
                        RoundedRectangle(cornerRadius: 3, style: .continuous)
                            .fill(preview.previewBrand)
                            .frame(width: 14, height: 14)
                            .overlay {
                                Circle()
                                    .fill(preview.previewHighlight)
                                    .frame(width: 5, height: 5)
                            }
                        Capsule()
                            .fill(preview.previewBrand.opacity(0.22))
                            .frame(width: 28, height: 4)
                        Spacer(minLength: 0)
                        Circle()
                            .fill(preview.previewAccent)
                            .frame(width: 6, height: 6)
                    }

                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(preview.previewBrand)
                        .frame(height: 18)
                        .overlay(alignment: .leading) {
                            HStack(spacing: 4) {
                                Capsule()
                                    .fill(preview.previewHighlight)
                                    .frame(width: 20, height: 3.5)
                                Spacer(minLength: 0)
                                HStack(spacing: 2) {
                                    Capsule().fill(preview.previewHighlight.opacity(0.6)).frame(width: 2, height: 6)
                                    Capsule().fill(preview.previewHighlight).frame(width: 2, height: 10)
                                    Capsule().fill(preview.previewHighlight.opacity(0.75)).frame(width: 2, height: 7)
                                }
                            }
                            .padding(.horizontal, 6)
                        }

                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(preview.previewSurface)
                        .frame(height: 22)
                        .overlay(alignment: .trailing) {
                            Capsule()
                                .fill(preview.previewAccent)
                                .frame(width: 24, height: 8)
                                .padding(.trailing, 5)
                        }
                        .overlay {
                            RoundedRectangle(cornerRadius: 6, style: .continuous)
                                .strokeBorder(preview.previewBorder, lineWidth: 0.5)
                        }
                }
                .padding(8)
                .background(preview.previewBackground, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .strokeBorder(preview.previewBorder, lineWidth: 0.75)
                }

                HStack(spacing: DS.Space.xs) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(theme.displayName)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(activePalette.textPrimary)
                        Text(theme.subtitle)
                            .font(.caption2)
                            .foregroundStyle(activePalette.textSecondary)
                            .lineLimit(1)
                    }
                    Spacer(minLength: 0)
                    Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                        .font(.system(size: 18))
                        .foregroundStyle(isSelected ? activePalette.brandPrimary : activePalette.hairlineStrong)
                }
            }
            .padding(10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(isSelected ? activePalette.surfaceSecondary : activePalette.surface)
            )
            .overlay {
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .strokeBorder(
                        isSelected ? activePalette.brandPrimary : activePalette.hairline,
                        lineWidth: isSelected ? 1.5 : activePalette.cardBorderWidth
                    )
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(DSButtonStyle())
        .accessibilityLabel("\(theme.displayName)主题，\(theme.subtitle)")
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .accessibilityIdentifier("settings.theme.\(theme.rawValue)")
    }
}

private struct PlaybackRateSetting: View {
    @EnvironmentObject private var player: AudioPlayerManager

    var body: some View {
        Picker("朗读倍速", selection: $player.playbackRate) {
            ForEach(AudioPlayerManager.playbackRates, id: \.self) { rate in
                Text("\(rate.formatted())×").tag(rate)
            }
        }
    }
}

private struct KeyEditorSheet: View {
    let existing: APIKeyItem?
    @EnvironmentObject private var store: APIKeyStore
    @Environment(\.appTheme) private var theme
    @Environment(\.dismiss) private var dismiss
    @State private var label: String
    @State private var rawKey = ""
    @State private var reveal = false
    @State private var error: String?

    init(existing: APIKeyItem?) {
        self.existing = existing
        _label = State(initialValue: existing?.label ?? "")
    }

    private var changed: Bool { label != (existing?.label ?? "") || !rawKey.isEmpty }

    var body: some View {
        NavigationStack {
            Form {
                Section("备注名称") { TextField("例如：主力账号", text: $label) }
                Section {
                    HStack {
                        Group {
                            if reveal { TextField("API Key", text: $rawKey) }
                            else { SecureField("API Key", text: $rawKey) }
                        }
                        .font(.body.monospaced())
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .privacySensitive()
                        DSIconButton(systemImage: reveal ? "eye.slash" : "eye", accessibilityLabel: reveal ? "隐藏密钥" : "显示密钥") {
                            reveal.toggle()
                        }
                    }
                } footer: {
                    VStack(alignment: .leading, spacing: DS.Space.xs) {
                        Text(existing == nil ? "密钥只发送到设置中指定的服务器。" : "不更换密钥时请留空。")
                        if existing == nil {
                            APIKeyCreationGuideText()
                        }
                    }
                }
                if let error { Text(error).foregroundStyle(DS.ColorToken.danger) }
            }
            .navigationTitle(existing == nil ? "添加密钥" : "编辑密钥")
            .navigationBarTitleDisplayMode(.inline)
            .scrollContentBackground(.hidden)
            .background(theme.palette.background)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存") {
                        do {
                            if let existing { try store.updateKey(id: existing.id, label: label, newRawKey: rawKey) }
                            else { try store.addKey(label: label, rawKey: rawKey) }
                            dismiss()
                        } catch { self.error = error.localizedDescription }
                    }
                    .disabled(existing == nil ? rawKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty : !changed)
                }
            }
        }
        .interactiveDismissDisabled(changed)
    }
}

private struct BatchImportKeysSheet: View {
    @EnvironmentObject private var appState: AppState
    @EnvironmentObject private var store: APIKeyStore
    @Environment(\.appTheme) private var theme
    @Environment(\.dismiss) private var dismiss
    @State private var keys = ""
    @State private var error: String?

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextEditor(text: $keys)
                        .font(.subheadline.monospaced())
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .frame(minHeight: 120)
                        .privacySensitive()
                        .accessibilityLabel("待导入的密钥")
                } footer: {
                    VStack(alignment: .leading, spacing: DS.Space.xs) {
                        Text("每行一个密钥，也支持“API Key | 备注名”。重复密钥会自动跳过。")
                        APIKeyCreationGuideText()
                    }
                }
                if let error { Text(error).foregroundStyle(DS.ColorToken.danger) }
            }
            .navigationTitle("批量导入")
            .navigationBarTitleDisplayMode(.inline)
            .scrollContentBackground(.hidden)
            .background(theme.palette.background)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("导入") {
                        do {
                            let result = try store.addBatchKeys(from: keys)
                            let skipped = result.duplicates > 0 ? "，跳过 \(result.duplicates) 个重复项" : ""
                            appState.showToast("已导入 \(result.added) 个密钥\(skipped)", style: .success)
                            dismiss()
                        } catch { self.error = error.localizedDescription }
                    }
                    .disabled(keys.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
        }
        .interactiveDismissDisabled(!keys.isEmpty)
    }
}

private struct APIKeyCreationGuideText: View {
    static let apiKeysURL = URL(string: "https://aistudio.google.com/api-keys")!

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("如需获取 API 密钥，请前往 Google AI Studio，先创建或选择项目，再点击创建 API 密钥：")
            Link(destination: Self.apiKeysURL) {
                HStack(spacing: DS.Space.xs) {
                    Text("https://aistudio.google.com/api-keys")
                        .lineLimit(1)
                        .truncationMode(.middle)
                    Image(systemName: "arrow.up.right.square")
                }
                .font(.footnote)
            }
        }
    }
}

private struct BaseURLEditorSheet: View {
    @Binding var baseURL: String
    @Environment(\.appTheme) private var theme
    @Environment(\.dismiss) private var dismiss
    @State private var draft: String

    init(baseURL: Binding<String>) {
        _baseURL = baseURL
        _draft = State(initialValue: baseURL.wrappedValue)
    }

    var body: some View {
        let validated = GeminiTTSClient.validatedBaseURL(draft)
        NavigationStack {
            Form {
                Section {
                    TextField("https://…", text: $draft, axis: .vertical)
                        .font(.subheadline.monospaced())
                        .keyboardType(.URL)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .accessibilityLabel("服务器地址")
                } footer: {
                    if validated == nil {
                        Text("请输入完整的 HTTPS 地址，不含账号、密码、查询参数或片段。")
                            .foregroundStyle(DS.ColorToken.danger)
                    } else {
                        Text("密钥和朗读文本会发送到此地址，请只使用你信任的服务器。")
                    }
                }
                Button("恢复官方地址") { draft = GeminiTTSClient.defaultBaseURL }
            }
            .navigationTitle("API 服务器地址")
            .navigationBarTitleDisplayMode(.inline)
            .scrollContentBackground(.hidden)
            .background(theme.palette.background)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存") {
                        if let validated { baseURL = validated; dismiss() }
                    }
                    .disabled(validated == nil)
                }
            }
        }
        .interactiveDismissDisabled(draft != baseURL)
    }
}

private struct UpdateAvailableSheet: View {
    let info: AppUpdateInfo
    @Environment(\.appTheme) private var theme
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @State private var selectedChannel: Channel

    private enum Channel: Hashable {
        case stable, prerelease
    }

    init(info: AppUpdateInfo) {
        self.info = info
        if info.hasPrereleaseUpdate && !info.hasStableUpdate {
            _selectedChannel = State(initialValue: .prerelease)
        } else if info.latestStable != nil {
            _selectedChannel = State(initialValue: .stable)
        } else {
            _selectedChannel = State(initialValue: .prerelease)
        }
    }

    private var showsDualOptions: Bool {
        info.latestPrerelease != nil && info.latestStable != nil
    }

    private var activeRelease: GitHubRelease? {
        switch selectedChannel {
        case .stable: info.latestStable ?? info.latestPrerelease
        case .prerelease: info.latestPrerelease ?? info.latestStable
        }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: DS.Space.md) {
                    if showsDualOptions, let stable = info.latestStable, let prerelease = info.latestPrerelease {
                        VStack(spacing: DS.Space.sm) {
                            updateOptionCard(
                                title: "正式版",
                                release: stable,
                                badge: info.hasStableUpdate ? nil : "当前版本",
                                isPrimary: info.hasStableUpdate
                            )
                            updateOptionCard(
                                title: "最新测试版",
                                release: prerelease,
                                badge: "Pre-release",
                                isPrimary: !info.hasStableUpdate
                            )
                        }

                        Picker("版本说明", selection: $selectedChannel) {
                            Text("正式版 v\(stable.displayVersion)").tag(Channel.stable)
                            Text("测试版 v\(prerelease.displayVersion)").tag(Channel.prerelease)
                        }
                        .pickerStyle(.segmented)
                    } else if let release = activeRelease {
                        DSCard {
                            VStack(alignment: .leading, spacing: DS.Space.sm) {
                                HStack(spacing: DS.Space.sm) {
                                    Text(release.isPrerelease ? "最新测试版 v\(release.displayVersion)" : "正式版 v\(release.displayVersion)")
                                        .font(.headline)
                                    Spacer(minLength: DS.Space.xs)
                                    if release.isPrerelease {
                                        DSBadge(text: "Pre-release", tint: DS.ColorToken.accent, background: DS.ColorToken.accentSurface)
                                    }
                                }
                                Text("当前版本 v\(info.currentVersion)")
                                    .font(.subheadline)
                                    .foregroundStyle(.secondary)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                        }

                        DSPrimaryButton(title: "前往下载 v\(release.displayVersion)", systemImage: "safari") {
                            openURL(release.htmlURL)
                        }
                    }

                    if let release = activeRelease, !release.body.isEmpty {
                        DSCard {
                            VStack(alignment: .leading, spacing: DS.Space.sm) {
                                Text("更新内容")
                                    .font(.subheadline.weight(.semibold))
                                Text(release.body)
                                    .font(.subheadline)
                                    .foregroundStyle(DS.ColorToken.textPrimary)
                                    .textSelection(.enabled)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                }
                .padding(DS.Space.lg)
            }
            .background(theme.palette.background)
            .navigationTitle("发现新版本")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("关闭") { dismiss() }
                }
            }
        }
    }

    private func updateOptionCard(title: String, release: GitHubRelease, badge: String?, isPrimary: Bool) -> some View {
        DSCard {
            VStack(alignment: .leading, spacing: DS.Space.sm) {
                HStack(spacing: DS.Space.sm) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(title)
                            .font(.headline)
                        Text("v\(release.displayVersion)")
                            .font(.subheadline.monospaced())
                            .foregroundStyle(.secondary)
                    }
                    Spacer(minLength: DS.Space.xs)
                    if let badge {
                        DSBadge(
                            text: badge,
                            tint: release.isPrerelease ? DS.ColorToken.accent : DS.ColorToken.textSecondary,
                            background: release.isPrerelease ? DS.ColorToken.accentSurface : DS.ColorToken.surfaceSecondary
                        )
                    }
                }

                if isPrimary {
                    DSPrimaryButton(title: "前往\(title) (v\(release.displayVersion))", systemImage: "arrow.up.right.square") {
                        openURL(release.htmlURL)
                    }
                } else {
                    Button {
                        openURL(release.htmlURL)
                    } label: {
                        Label("前往\(title) (v\(release.displayVersion))", systemImage: "arrow.up.right.square")
                            .frame(maxWidth: .infinity, minHeight: DS.Touch.minTarget)
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.large)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}
