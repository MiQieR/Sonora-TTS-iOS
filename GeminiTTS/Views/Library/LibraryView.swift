import SwiftUI

enum LibraryFilter: String, CaseIterable, Identifiable {
    case all = "全部"
    case favorites = "已收藏"
    var id: String { rawValue }
}

struct LibraryView: View {
    @EnvironmentObject private var appState: AppState
    @EnvironmentObject private var libraryStore: SpeechLibraryStore
    @EnvironmentObject private var audioPlayer: AudioPlayerManager
    @Environment(\.colorScheme) private var scheme

    @State private var searchText: String = ""
    @State private var filter: LibraryFilter = .all
    @State private var renameTarget: GeneratedSpeechItem?
    @State private var renameDraft: String = ""
    @State private var deleteTarget: GeneratedSpeechItem?

    // 批量多选状态
    @State private var selectedIDs: Set<UUID> = []
    @State private var showBatchDeleteConfirm = false

    private var filteredItems: [GeneratedSpeechItem] {
        libraryStore.items.filter { item in
            if filter == .favorites && !item.isFavorite {
                return false
            }
            let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            guard !query.isEmpty else { return true }
            return item.title.lowercased().contains(query)
                || item.originalText.lowercased().contains(query)
                || item.voiceName.lowercased().contains(query)
                || item.modelName.lowercased().contains(query)
        }
    }

    private var selectedItems: [GeneratedSpeechItem] {
        filteredItems.filter { selectedIDs.contains($0.id) }
    }

    private var allFilteredSelected: Bool {
        !filteredItems.isEmpty && filteredItems.allSatisfy { selectedIDs.contains($0.id) }
    }

    private var hasMiniPlayerOverlay: Bool {
        if case .speechItem = audioPlayer.activeSource {
            return !appState.isLibrarySelecting
        }
        return false
    }

    var body: some View {
        NavigationStack {
            ZStack {
                DS.ColorToken.background.ignoresSafeArea()

                if libraryStore.items.isEmpty {
                    emptyStateView
                } else {
                    VStack(spacing: 0) {
                        filterHeader
                        DSHairlineDivider()
                        listContent
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
            .navigationTitle(appState.isLibrarySelecting ? "已选 \(selectedIDs.count) 项" : "语音库")
            .navigationBarTitleDisplayMode(appState.isLibrarySelecting ? .inline : .large)
            .toolbar {
                if !libraryStore.items.isEmpty {
                    if appState.isLibrarySelecting {
                        ToolbarItem(placement: .topBarLeading) {
                            Button(allFilteredSelected ? "取消全选" : "全选") {
                                toggleSelectAll()
                            }
                            .font(DS.Typography.body(scheme))
                            .disabled(filteredItems.isEmpty)
                        }
                        ToolbarItem(placement: .topBarTrailing) {
                            Button("完成") {
                                exitSelectionMode()
                            }
                            .font(DS.Typography.body(scheme))
                            .fontWeight(.semibold)
                        }
                    } else {
                        ToolbarItem(placement: .topBarTrailing) {
                            Button("选择") {
                                enterSelectionMode()
                            }
                            .font(DS.Typography.body(scheme))
                        }
                    }
                }
            }
            .safeAreaInset(edge: .bottom, spacing: 0) {
                if appState.isLibrarySelecting {
                    batchActionBar
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                }
            }
            .animation(DS.Motion.quick, value: appState.isLibrarySelecting)
            .onChange(of: libraryStore.items.count) { _, newCount in
                if newCount == 0 && appState.isLibrarySelecting {
                    exitSelectionMode()
                } else {
                    let validIDs = Set(libraryStore.items.map(\.id))
                    selectedIDs = selectedIDs.intersection(validIDs)
                }
            }
            .onDisappear {
                if appState.selectedTab != .library && appState.isLibrarySelecting {
                    exitSelectionMode()
                }
            }
            .navigationDestination(for: GeneratedSpeechItem.self) { item in
                AudioPlayerDetailView(item: item)
            }
            .alert("重命名语音", isPresented: Binding(
                get: { renameTarget != nil },
                set: { if !$0 { renameTarget = nil } }
            )) {
                TextField("标题", text: $renameDraft)
                Button("取消", role: .cancel) { renameTarget = nil }
                Button("保存") {
                    if let target = renameTarget {
                        libraryStore.rename(id: target.id, newTitle: renameDraft)
                    }
                    renameTarget = nil
                }
            }
            .confirmationDialog(
                "确认删除这条语音记录？",
                isPresented: Binding(
                    get: { deleteTarget != nil },
                    set: { if !$0 { deleteTarget = nil } }
                ),
                titleVisibility: .visible
            ) {
                Button("删除语音", role: .destructive) {
                    if let target = deleteTarget {
                        if audioPlayer.isCurrentSpeechItem(target.id) {
                            audioPlayer.stop()
                        }
                        libraryStore.delete(id: target.id)
                        appState.showToast("已删除语音", style: .info)
                    }
                    deleteTarget = nil
                }
                Button("取消", role: .cancel) { deleteTarget = nil }
            } message: {
                Text("删除后将同时移除本地音频文件与原文记录。")
            }
            .confirmationDialog(
                "确认删除选中的 \(selectedIDs.count) 条语音？",
                isPresented: $showBatchDeleteConfirm,
                titleVisibility: .visible
            ) {
                Button("删除 \(selectedIDs.count) 条语音", role: .destructive) {
                    performBatchDelete()
                }
                Button("取消", role: .cancel) {}
            } message: {
                Text("删除后将同时移除对应的本地音频文件与原文记录，无法恢复。")
            }
        }
    }

    // MARK: - Selection Helpers

    private func enterSelectionMode() {
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        selectedIDs.removeAll()
        appState.isLibrarySelecting = true
    }

    private func exitSelectionMode() {
        selectedIDs.removeAll()
        appState.isLibrarySelecting = false
    }

    private func toggleSelection(for id: UUID) {
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        if selectedIDs.contains(id) {
            selectedIDs.remove(id)
        } else {
            selectedIDs.insert(id)
        }
    }

    private func toggleSelectAll() {
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        if allFilteredSelected {
            let filteredSet = Set(filteredItems.map(\.id))
            selectedIDs.subtract(filteredSet)
        } else {
            selectedIDs.formUnion(filteredItems.map(\.id))
        }
    }

    private func performBatchDelete() {
        let idsToDelete = selectedIDs
        guard !idsToDelete.isEmpty else { return }

        if case .speechItem(let playing) = audioPlayer.activeSource, idsToDelete.contains(playing.id) {
            audioPlayer.stop()
        }
        libraryStore.delete(ids: idsToDelete)
        exitSelectionMode()
        UINotificationFeedbackGenerator().notificationOccurred(.success)
        appState.showToast("已删除 \(idsToDelete.count) 条语音", style: .info)
    }

    // MARK: - Subviews

    private var filterHeader: some View {
        VStack(spacing: DS.Space.md) {
            HStack(spacing: DS.Space.sm) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 14))
                    .foregroundStyle(DS.ColorToken.textSecondary)
                TextField("搜索原文、标题或音色", text: $searchText)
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

            Picker("筛选", selection: $filter) {
                ForEach(LibraryFilter.allCases) { f in
                    Text(f.rawValue).tag(f)
                }
            }
            .pickerStyle(.segmented)
        }
        .padding(.horizontal, DS.Space.lg)
        .padding(.vertical, DS.Space.md)
    }

    private var listContent: some View {
        ScrollView {
            LazyVStack(spacing: DS.Space.md) {
                ForEach(filteredItems) { item in
                    speechCard(item)
                }

                if filteredItems.isEmpty {
                    VStack(spacing: DS.Space.sm) {
                        Image(systemName: "doc.text.magnifyingglass")
                            .font(.system(size: 28))
                            .foregroundStyle(DS.ColorToken.textTertiary)
                        Text("没有符合条件的语音")
                            .font(DS.Typography.body(scheme))
                            .foregroundStyle(DS.ColorToken.textSecondary)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, DS.Space.xxl)
                }
            }
            .padding(DS.Space.lg)
            .padding(.bottom, hasMiniPlayerOverlay ? 76 : DS.Space.sm)
        }
        .scrollDismissesKeyboard(.interactively)
    }

    private func speechCard(_ item: GeneratedSpeechItem) -> some View {
        let isPlaying = audioPlayer.isPlayingSpeechItem(item.id)
        let isSelecting = appState.isLibrarySelecting
        let isSelected = selectedIDs.contains(item.id)

        return Group {
            if isSelecting {
                Button {
                    toggleSelection(for: item.id)
                } label: {
                    cardContent(item: item, isPlaying: isPlaying, isSelecting: true, isSelected: isSelected)
                }
                .buttonStyle(DSButtonStyle())
            } else {
                cardContent(item: item, isPlaying: isPlaying, isSelecting: false, isSelected: false)
            }
        }
    }

    private func cardContent(
        item: GeneratedSpeechItem,
        isPlaying: Bool,
        isSelecting: Bool,
        isSelected: Bool
    ) -> some View {
        VStack(alignment: .leading, spacing: DS.Space.md) {
            HStack(alignment: .top, spacing: DS.Space.md) {
                if isSelecting {
                    Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                        .font(.system(size: 22))
                        .foregroundStyle(isSelected ? DS.ColorToken.accent : DS.ColorToken.textTertiary)
                        .frame(width: DS.Touch.minTarget, height: DS.Touch.minTarget)
                } else {
                    DSIconButton(
                        systemImage: isPlaying ? "pause.fill" : "play.fill",
                        accessibilityLabel: isPlaying ? "暂停 \(item.title)" : "播放 \(item.title)",
                        tint: isPlaying ? .white : DS.ColorToken.accent,
                        background: isPlaying ? DS.ColorToken.accent : DS.ColorToken.accent.opacity(0.10)
                    ) {
                        appState.togglePlayLibraryItem(item)
                    }
                }

                if isSelecting {
                    itemTextPreview(item)
                } else {
                    NavigationLink(value: item) {
                        itemTextPreview(item)
                    }
                    .buttonStyle(.plain)

                    Menu {
                        Button {
                            libraryStore.toggleFavorite(id: item.id)
                        } label: {
                            Label(item.isFavorite ? "取消收藏" : "收藏", systemImage: item.isFavorite ? "star.slash" : "star")
                        }

                        Button {
                            appState.exportAudioFile(
                                wavURL: libraryStore.audioURL(for: item),
                                title: item.title,
                                formatOverride: .wav
                            )
                        } label: {
                            Label("导出 WAV 无损", systemImage: "square.and.arrow.up")
                        }

                        Button {
                            appState.exportAudioFile(
                                wavURL: libraryStore.audioURL(for: item),
                                title: item.title,
                                formatOverride: .m4a
                            )
                        } label: {
                            Label("导出 M4A 轻量", systemImage: "arrow.down.doc")
                        }

                        Button {
                            renameDraft = item.title
                            renameTarget = item
                        } label: {
                            Label("重命名", systemImage: "pencil")
                        }

                        Divider()

                        Button(role: .destructive) {
                            deleteTarget = item
                        } label: {
                            Label("删除", systemImage: "trash")
                        }
                    } label: {
                        Image(systemName: "ellipsis")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(DS.ColorToken.textSecondary)
                            .frame(width: DS.Touch.minTarget, height: DS.Touch.minTarget)
                            .contentShape(Rectangle())
                    }
                }
            }

            DSHairlineDivider()

            HStack(spacing: DS.Space.sm) {
                DSBadge(text: item.voiceName)
                DSBadge(text: item.formattedDuration)
                    .monospacedDigit()
                Text(item.formattedFileSize)
                    .font(DS.Typography.caption(scheme))
                    .monospacedDigit()
                    .foregroundStyle(DS.ColorToken.textTertiary)
                Spacer(minLength: 0)
                Text(item.createdAt, format: .dateTime.month().day().hour().minute())
                    .font(DS.Typography.caption(scheme))
                    .monospacedDigit()
                    .foregroundStyle(DS.ColorToken.textTertiary)
            }
        }
        .padding(DS.Space.lg)
        .background(
            RoundedRectangle(cornerRadius: DS.Radius.lg, style: .continuous)
                .fill(DS.ColorToken.surface)
        )
        .overlay(
            RoundedRectangle(cornerRadius: DS.Radius.lg, style: .continuous)
                .strokeBorder(
                    isSelecting && isSelected ? DS.ColorToken.accent : DS.ColorToken.hairline,
                    lineWidth: isSelecting && isSelected ? 1.5 : 0.5
                )
        )
    }

    private func itemTextPreview(_ item: GeneratedSpeechItem) -> some View {
        VStack(alignment: .leading, spacing: DS.Space.xs) {
            HStack(spacing: DS.Space.xs) {
                Text(item.title)
                    .font(DS.Typography.title(scheme))
                    .foregroundStyle(DS.ColorToken.textPrimary)
                    .lineLimit(1)
                if item.isFavorite {
                    Image(systemName: "star.fill")
                        .font(.system(size: 11))
                        .foregroundStyle(DS.ColorToken.warning)
                }
            }

            Text(item.previewExcerpt)
                .font(DS.Typography.body(scheme))
                .foregroundStyle(DS.ColorToken.textSecondary)
                .lineLimit(2)
                .lineSpacing(4)
                .multilineTextAlignment(.leading)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
    }

    // MARK: - Batch Action Bar (Safe Area + >= 48pt Touch Target)

    private var batchActionBar: some View {
        let count = selectedIDs.count
        let disabled = count == 0 || appState.isPreparingBatchExport

        return VStack(spacing: 0) {
            DSHairlineDivider()
            HStack(spacing: DS.Space.md) {
                Menu {
                    Button {
                        appState.exportAudioFiles(selectedItems, formatOverride: .wav)
                    } label: {
                        Label("导出 WAV 无损（\(count) 条）", systemImage: "waveform")
                    }

                    Button {
                        appState.exportAudioFiles(selectedItems, formatOverride: .m4a)
                    } label: {
                        Label("导出 M4A 轻量（\(count) 条）", systemImage: "arrow.down.doc")
                    }
                } label: {
                    HStack(spacing: DS.Space.sm) {
                        if appState.isPreparingBatchExport {
                            ProgressView()
                                .scaleEffect(0.85)
                                .tint(DS.ColorToken.accent)
                            Text("准备导出…")
                        } else {
                            Image(systemName: "square.and.arrow.up")
                            Text(count > 0 ? "导出（\(count)）" : "导出")
                                .monospacedDigit()
                        }
                    }
                    .font(DS.Typography.body(scheme))
                    .fontWeight(.semibold)
                    .foregroundStyle(disabled ? DS.ColorToken.accent.opacity(0.45) : DS.ColorToken.accent)
                    .frame(maxWidth: .infinity)
                    .frame(height: 48)
                    .background(
                        RoundedRectangle(cornerRadius: DS.Radius.md, style: .continuous)
                            .fill(DS.ColorToken.accent.opacity(disabled ? 0.06 : 0.12))
                    )
                }
                .disabled(disabled)

                Button(role: .destructive) {
                    UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                    showBatchDeleteConfirm = true
                } label: {
                    HStack(spacing: DS.Space.sm) {
                        Image(systemName: "trash")
                        Text(count > 0 ? "删除（\(count)）" : "删除")
                            .monospacedDigit()
                    }
                    .font(DS.Typography.body(scheme))
                    .fontWeight(.semibold)
                    .foregroundStyle(disabled ? DS.ColorToken.danger.opacity(0.45) : .white)
                    .frame(maxWidth: .infinity)
                    .frame(height: 48)
                    .background(
                        RoundedRectangle(cornerRadius: DS.Radius.md, style: .continuous)
                            .fill(disabled ? DS.ColorToken.danger.opacity(0.14) : DS.ColorToken.danger)
                    )
                }
                .buttonStyle(DSButtonStyle(isDisabled: disabled))
                .disabled(disabled)
            }
            .padding(.horizontal, DS.Space.lg)
            .padding(.top, DS.Space.md)
            .padding(.bottom, DS.Space.md)
            .background(DS.ColorToken.surface.opacity(0.97))
        }
    }

    private var emptyStateView: some View {
        VStack(spacing: DS.Space.lg) {
            Spacer()
            Image(systemName: "waveform.circle")
                .font(.system(size: 48, weight: .light))
                .foregroundStyle(DS.ColorToken.textTertiary)

            VStack(spacing: DS.Space.xs) {
                Text("语音库为空")
                    .font(DS.Typography.title(scheme))
                    .foregroundStyle(DS.ColorToken.textPrimary)
                Text("生成并保存的语音与原文将展示在这里")
                    .font(DS.Typography.body(scheme))
                    .foregroundStyle(DS.ColorToken.textSecondary)
            }

            Button {
                appState.selectedTab = .synthesize
            } label: {
                Text("去合成语音")
                    .font(DS.Typography.body(scheme))
                    .fontWeight(.semibold)
                    .foregroundStyle(.white)
                    .padding(.horizontal, DS.Space.xl)
                    .frame(height: 46)
                    .background(
                        RoundedRectangle(cornerRadius: DS.Radius.md, style: .continuous)
                            .fill(DS.ColorToken.accent)
                    )
            }
            .buttonStyle(DSButtonStyle())
            Spacer()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(DS.Space.xl)
    }
}
