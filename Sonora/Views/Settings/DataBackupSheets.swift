import SwiftUI

struct ExportDataSheet: View {
    let onExportReady: (ExportPayload) -> Void

    @EnvironmentObject private var appState: AppState
    @Environment(\.dismiss) private var dismiss

    @State private var selectedModuleIDs: Set<String> = []
    @State private var hasInitializedSelection = false
    @State private var isExporting = false
    @State private var errorMessage: String?

    private var service: AppBackupService {
        AppBackupService(appState: appState)
    }

    private var includesSensitiveModule: Bool {
        service.modules.contains { $0.isSensitive && selectedModuleIDs.contains($0.id) }
    }

    var body: some View {
        let modules = service.modules
        NavigationStack {
            Form {
                Section {
                    ForEach(modules, id: \.id) { module in
                        Toggle(isOn: binding(for: module.id)) {
                            HStack(spacing: DS.Space.sm) {
                                Image(systemName: module.symbolName)
                                    .foregroundStyle(module.isSensitive ? DS.ColorToken.accent : DS.ColorToken.textSecondary)
                                    .frame(width: 24)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(module.displayName)
                                        .font(.body)
                                    Text(module.currentSummary())
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                            }
                        }
                        .disabled(isExporting)
                    }
                } header: {
                    Text("导出内容")
                } footer: {
                    if includesSensitiveModule {
                        Text("包含明文 API 密钥，请妥善保管导出的备份文件。")
                            .foregroundStyle(DS.ColorToken.danger)
                    } else {
                        Text("导出为单个 ZIP 备份文件，可用于迁移或恢复数据。")
                    }
                }

                if let errorMessage {
                    Section {
                        Text(errorMessage)
                            .foregroundStyle(DS.ColorToken.danger)
                    }
                }
            }
            .navigationTitle("导出数据")
            .navigationBarTitleDisplayMode(.inline)
            .scrollContentBackground(.hidden)
            .background(appState.appTheme.palette.background)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                        .disabled(isExporting)
                }
                ToolbarItem(placement: .confirmationAction) {
                    if isExporting {
                        ProgressView()
                            .controlSize(.small)
                    } else {
                        Button("导出") { performExport() }
                            .disabled(selectedModuleIDs.isEmpty)
                    }
                }
            }
            .onAppear {
                if !hasInitializedSelection {
                    selectedModuleIDs = service.defaultExportSelection
                    hasInitializedSelection = true
                }
            }
        }
        .interactiveDismissDisabled(isExporting)
    }

    private func binding(for moduleID: String) -> Binding<Bool> {
        Binding(
            get: { selectedModuleIDs.contains(moduleID) },
            set: { isOn in
                if isOn {
                    selectedModuleIDs.insert(moduleID)
                } else {
                    selectedModuleIDs.remove(moduleID)
                }
            }
        )
    }

    private func performExport() {
        guard !isExporting, !selectedModuleIDs.isEmpty else { return }
        isExporting = true
        errorMessage = nil
        let chosen = selectedModuleIDs
        let backupService = service
        Task {
            defer { isExporting = false }
            do {
                let archiveURL = try await backupService.exportBackup(selectedModuleIDs: chosen)
                onExportReady(ExportPayload(fileURLs: [archiveURL]))
                dismiss()
            } catch {
                errorMessage = error.localizedDescription
            }
        }
    }
}

struct ImportDataSheet: View {
    let report: BackupInspectionReport

    @EnvironmentObject private var appState: AppState
    @Environment(\.dismiss) private var dismiss

    @State private var selectedModuleIDs: Set<String>
    @State private var strategy: BackupImportStrategy = .merge
    @State private var confirmReplace = false
    @State private var isRestoring = false
    @State private var errorMessage: String?

    init(report: BackupInspectionReport) {
        self.report = report
        _selectedModuleIDs = State(initialValue: Set(report.supportedModules.map(\.id)))
    }

    private static let dateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateStyle = .medium
        formatter.timeStyle = .short
        return formatter
    }()

    var body: some View {
        NavigationStack {
            Form {
                Section("备份信息") {
                    LabeledContent("来源版本", value: "\(report.manifest.appName) v\(report.manifest.appVersion)")
                    LabeledContent("备份时间", value: Self.dateFormatter.string(from: report.manifest.exportedAt))
                }

                Section {
                    if report.supportedModules.isEmpty {
                        Text("备份包中没有当前版本可恢复的数据。")
                            .foregroundStyle(.secondary)
                    } else {
                        ForEach(report.supportedModules) { module in
                            Toggle(isOn: binding(for: module.id)) {
                                HStack(spacing: DS.Space.sm) {
                                    Image(systemName: module.symbolName)
                                        .foregroundStyle(module.isSensitive ? DS.ColorToken.accent : DS.ColorToken.textSecondary)
                                        .frame(width: 24)
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(module.displayName)
                                            .font(.body)
                                        Text(module.summary)
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                    }
                                }
                            }
                            .disabled(isRestoring)
                        }
                    }

                    if !report.unsupportedModules.isEmpty {
                        LabeledContent("其他数据", value: "跳过 \(report.unsupportedModules.count) 项")
                            .foregroundStyle(.secondary)
                    }
                } header: {
                    Text("恢复内容")
                }

                if !report.supportedModules.isEmpty {
                    Section {
                        Picker("导入方式", selection: $strategy) {
                            ForEach(BackupImportStrategy.allCases) { item in
                                Text(item.displayName).tag(item)
                            }
                        }
                        .pickerStyle(.segmented)
                        .disabled(isRestoring)
                    } header: {
                        Text("冲突处理")
                    } footer: {
                        Text(strategy == .merge
                            ? "保留现有语音库与密钥，跳过重复项并更新设置。"
                            : "使用备份内容替换所选项目的现有数据。")
                    }
                }

                if let errorMessage {
                    Section {
                        Text(errorMessage)
                            .foregroundStyle(DS.ColorToken.danger)
                    }
                }
            }
            .navigationTitle("导入数据")
            .navigationBarTitleDisplayMode(.inline)
            .scrollContentBackground(.hidden)
            .background(appState.appTheme.palette.background)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                        .disabled(isRestoring)
                }
                ToolbarItem(placement: .confirmationAction) {
                    if isRestoring {
                        ProgressView()
                            .controlSize(.small)
                    } else {
                        Button("恢复") {
                            if strategy == .replace {
                                confirmReplace = true
                            } else {
                                performRestore()
                            }
                        }
                        .disabled(selectedModuleIDs.isEmpty)
                    }
                }
            }
            .alert("确认覆盖现有数据？", isPresented: $confirmReplace) {
                Button("取消", role: .cancel) {}
                Button("覆盖恢复", role: .destructive) { performRestore() }
            } message: {
                Text("所选项目的现有数据将被备份内容替换，此操作无法撤销。")
            }
        }
        .interactiveDismissDisabled(isRestoring)
    }

    private func binding(for moduleID: String) -> Binding<Bool> {
        Binding(
            get: { selectedModuleIDs.contains(moduleID) },
            set: { isOn in
                if isOn {
                    selectedModuleIDs.insert(moduleID)
                } else {
                    selectedModuleIDs.remove(moduleID)
                }
            }
        )
    }

    private func performRestore() {
        guard !isRestoring, !selectedModuleIDs.isEmpty else { return }
        isRestoring = true
        errorMessage = nil
        do {
            let service = AppBackupService(appState: appState)
            let result = try service.restoreBackup(
                from: report,
                selectedModuleIDs: selectedModuleIDs,
                strategy: strategy
            )
            UINotificationFeedbackGenerator().notificationOccurred(.success)
            appState.showToast(result.summaryText, style: .success)
            dismiss()
        } catch {
            errorMessage = error.localizedDescription
            UINotificationFeedbackGenerator().notificationOccurred(.error)
        }
        isRestoring = false
    }
}
