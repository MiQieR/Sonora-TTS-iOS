import SwiftUI
import UIKit
import UniformTypeIdentifiers

/// 备份导入文件拷贝辅助工具：将系统文件选择器或外部「用 Sonora 打开」传入的 URL 同步落地为本地临时副本
enum BackupImportFileHelper {
    /// 允许在文件选择器中勾选的备份归档类型（兼容标准 ZIP 与泛归档 UTI）
    static var allowedBackupContentTypes: [UTType] {
        var types: [UTType] = [.zip, .archive]
        if let byExtension = UTType(filenameExtension: "zip"), !types.contains(byExtension) {
            types.append(byExtension)
        }
        return types
    }

    static func stageLocalCopy(from sourceURL: URL, fileManager: FileManager = .default) throws -> URL {
        let didAccess = sourceURL.startAccessingSecurityScopedResource()
        defer {
            if didAccess {
                sourceURL.stopAccessingSecurityScopedResource()
            }
        }

        let tempCopy = fileManager.temporaryDirectory
            .appendingPathComponent("Sonora_Import_\(UUID().uuidString).zip")

        var coordinationError: NSError?
        var copyError: Error?
        let coordinator = NSFileCoordinator()
        coordinator.coordinate(readingItemAt: sourceURL, options: [], error: &coordinationError) { coordinatedURL in
            do {
                if fileManager.fileExists(atPath: tempCopy.path) {
                    try fileManager.removeItem(at: tempCopy)
                }
                try fileManager.copyItem(at: coordinatedURL, to: tempCopy)
            } catch {
                copyError = error
            }
        }

        if let copyError {
            throw copyError
        }
        if let coordinationError {
            // 部分沙盒/容器环境协调读取可能报错但文件已可直接拷贝，回退一次直接拷贝
            do {
                if fileManager.fileExists(atPath: tempCopy.path) {
                    try fileManager.removeItem(at: tempCopy)
                }
                try fileManager.copyItem(at: sourceURL, to: tempCopy)
            } catch {
                throw coordinationError
            }
        }
        return tempCopy
    }
}

/// 原生 UIKit 备份文件选择器：
/// 使用 `asCopy: true` 直接由系统拷贝选中文件到临时沙盒，避免 SwiftUI `.fileImporter`
/// 默认 open-in-place (`asCopy: false`) 在部分 FileProvider 或容器环境下点击无响应，
/// 并避免与 SwiftUI `.sheet` 同级挂载时的弹出冲突。
@MainActor
final class BackupDocumentPickerPresenter: NSObject, UIDocumentPickerDelegate, UIAdaptivePresentationControllerDelegate {
    static let shared = BackupDocumentPickerPresenter()

    private var onComplete: ((Result<URL, Error>?) -> Void)?
    private weak var activePicker: UIDocumentPickerViewController?

    func makePickerController() -> UIDocumentPickerViewController {
        let picker = UIDocumentPickerViewController(
            forOpeningContentTypes: BackupImportFileHelper.allowedBackupContentTypes,
            asCopy: true
        )
        picker.allowsMultipleSelection = false
        picker.shouldShowFileExtensions = true
        picker.delegate = self
        picker.presentationController?.delegate = self
        return picker
    }

    func present(completion: @escaping (Result<URL, Error>?) -> Void) {
        if let activePicker, activePicker.presentingViewController != nil, !activePicker.isBeingDismissed {
            return
        }
        guard let host = Self.topMostViewController() else {
            completion(.failure(CocoaError(.fileReadUnknown)))
            return
        }
        onComplete = completion
        let picker = makePickerController()
        activePicker = picker
        host.present(picker, animated: true)
    }

    func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
        let completion = onComplete
        onComplete = nil
        activePicker = nil

        let outcome: Result<URL, Error>?
        if let sourceURL = urls.first {
            do {
                let stagedURL = try BackupImportFileHelper.stageLocalCopy(from: sourceURL)
                outcome = .success(stagedURL)
            } catch {
                outcome = .failure(error)
            }
        } else {
            outcome = nil
        }

        deliverAfterDismiss(controller: controller) {
            completion?(outcome)
        }
    }

    func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
        let completion = onComplete
        onComplete = nil
        activePicker = nil
        completion?(nil)
    }

    func presentationControllerDidDismiss(_ presentationController: UIPresentationController) {
        let completion = onComplete
        onComplete = nil
        activePicker = nil
        completion?(nil)
    }

    /// 等待文件选择器的 dismiss 动画彻底结束再触发回调，避免立刻弹出恢复确认 sheet 时被 UIKit 丢弃
    private func deliverAfterDismiss(controller: UIDocumentPickerViewController, action: @escaping () -> Void) {
        if let coordinator = controller.transitionCoordinator {
            coordinator.animate(alongsideTransition: nil) { _ in
                action()
            }
        } else if controller.presentingViewController != nil && !controller.isBeingDismissed {
            controller.dismiss(animated: true, completion: action)
        } else {
            action()
        }
    }

    private static func topMostViewController() -> UIViewController? {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        let activeScene = scenes.first { $0.activationState == .foregroundActive } ?? scenes.first
        let keyWindow = activeScene?.windows.first(where: \.isKeyWindow) ?? activeScene?.windows.first
        var top = keyWindow?.rootViewController
        while let presented = top?.presentedViewController, !presented.isBeingDismissed {
            top = presented
        }
        return top
    }
}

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
