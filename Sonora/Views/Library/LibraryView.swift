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
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        return libraryStore.items.filter { item in
            if filter == .favorites && !item.isFavorite {
                return false
            }
            guard !query.isEmpty else { return true }
            return item.title.localizedCaseInsensitiveContains(query)
                || item.originalText.localizedCaseInsensitiveContains(query)
                || item.voiceName.localizedCaseInsensitiveContains(query)
                || item.modelName.localizedCaseInsensitiveContains(query)
        }
    }

    private var selectedItems: [GeneratedSpeechItem] {
        filteredItems.filter { selectedIDs.contains($0.id) }
    }

    private var allFilteredSelected: Bool {
        !filteredItems.isEmpty && filteredItems.allSatisfy { selectedIDs.contains($0.id) }
    }

    var body: some View {
        NavigationStack {
            ZStack {
                StudioAmbientBackground()

                if libraryStore.items.isEmpty {
                    emptyStateView
                } else {
                    VStack(spacing: 0) {
                        filterHeader
                        DSHairlineDivider()
                        listContent
                    }
                    .frame(maxWidth: 760)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
            .navigationTitle(appState.isLibrarySelecting ? "已选 \(selectedItems.count) 项" : "语音库")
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
                } else if appState.shouldShowMiniPlayer {
                    MiniPlayerBar()
                }
            }
            .animation(DS.Motion.quick, value: appState.isLibrarySelecting)
            .onChange(of: filteredItems.map(\.id)) { _, visibleIDs in
                guard appState.isLibrarySelecting else { return }
                if libraryStore.items.isEmpty {
                    exitSelectionMode()
                } else {
                    selectedIDs.formIntersection(visibleIDs)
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
                .disabled(renameDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
            .confirmationDialog(
                "确认删除这条语音记录？",
                isPresented: Binding(
                    get: { deleteTarget != nil },
                    set: { if !$0 { deleteTarget = nil } }
                ),
                titleVisibility: .visible,
                presenting: deleteTarget
            ) { target in
                Button("删除语音", role: .destructive) {
                    if audioPlayer.isCurrentSpeechItem(target.id) {
                        audioPlayer.stop()
                    }
                    libraryStore.delete(id: target.id)
                    appState.showToast("已删除语音", style: .info)
                }
                Button("取消", role: .cancel) { deleteTarget = nil }
            } message: { _ in
                Text("删除后将同时移除本地音频文件与原文记录。")
            }
            .confirmationDialog(
                "确认删除选中的 \(selectedItems.count) 条语音？",
                isPresented: $showBatchDeleteConfirm,
                titleVisibility: .visible
            ) {
                Button("删除 \(selectedItems.count) 条语音", role: .destructive) {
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
        let idsToDelete = Set(selectedItems.map(\.id))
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
            DSSearchField(prompt: "搜索标题、原文或音色", text: $searchText)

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
                    ContentUnavailableView {
                        Label(searchText.isEmpty ? "还没有收藏" : "未找到匹配的语音", systemImage: searchText.isEmpty ? "star" : "magnifyingglass")
                    } description: {
                        Text(searchText.isEmpty ? "在语音的更多菜单中点「收藏」，就能在这里找到它。" : "试试其他标题、原文片段或音色名称。")
                    } actions: {
                        Button(searchText.isEmpty ? "查看全部语音" : "清除搜索") {
                            if searchText.isEmpty { filter = .all } else { searchText = "" }
                        }
                    }
                }
            }
            .padding(DS.Space.lg)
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
                .accessibilityAddTraits(isSelected ? .isSelected : [])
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
        let palette = appState.appTheme.palette
        let warm = appState.appTheme.usesWarmPaperStyle
        let radius: CGFloat = warm ? 18 : DS.Radius.lg

        return VStack(alignment: .leading, spacing: DS.Space.md) {
            HStack(alignment: .top, spacing: DS.Space.md) {
                if isSelecting {
                    Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                        .font(.system(size: 22))
                        .foregroundStyle(isSelected ? palette.brandPrimary : palette.textTertiary)
                        .frame(width: DS.Touch.minTarget, height: DS.Touch.minTarget)
                } else {
                    Button {
                        appState.togglePlayLibraryItem(item)
                    } label: {
                        VoiceArtwork(voiceName: item.voiceName)
                            .frame(width: 52, height: 52)
                            .overlay(alignment: .bottomTrailing) {
                                Image(systemName: isPlaying ? "pause.fill" : "play.fill")
                                    .font(.caption2.bold())
                                    .foregroundStyle(palette.brandForeground)
                                    .frame(width: 22, height: 22)
                                    .background(palette.brandFill, in: Circle())
                                    .overlay { Circle().strokeBorder(palette.surface, lineWidth: 1.5) }
                            }
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(DSButtonStyle())
                    .accessibilityLabel(isPlaying ? "暂停 \(item.title)" : "播放 \(item.title)")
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
                    .accessibilityLabel("\(item.title) 的操作")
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
            RoundedRectangle(cornerRadius: radius, style: .continuous)
                .fill(palette.surface)
                .shadow(
                    color: scheme == .dark ? .clear : palette.cardShadowLightColor,
                    radius: palette.cardShadowRadius,
                    y: palette.cardShadowYOffset
                )
        )
        .overlay(
            RoundedRectangle(cornerRadius: radius, style: .continuous)
                .strokeBorder(
                    isSelecting && isSelected ? palette.brandPrimary : palette.hairline,
                    lineWidth: isSelecting && isSelected ? 1.5 : palette.cardBorderWidth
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
        let count = selectedItems.count
        let disabled = count == 0 || appState.isPreparingExport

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
                        if appState.isPreparingExport {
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
        ScrollView {
            VStack(spacing: DS.Space.lg) {
                HStack(spacing: -14) {
                    VoiceArtwork(voiceName: "Puck").rotationEffect(.degrees(-12))
                    VoiceArtwork(voiceName: "Kore").zIndex(1)
                    VoiceArtwork(voiceName: "Zephyr").rotationEffect(.degrees(12))
                }
                .frame(height: 60)
                .accessibilityHidden(true)
                VStack(spacing: DS.Space.sm) {
                    Text("还没有保存的语音").font(.title3.bold())
                    Text("在工作台生成并保存语音，就能在这里重听、阅读原文或导出。")
                        .font(.subheadline).foregroundStyle(DS.ColorToken.textSecondary)
                }
                Button { appState.selectedTab = .synthesize } label: {
                    let palette = appState.appTheme.palette
                    Label("前往工作台", systemImage: "waveform")
                        .font(.subheadline.weight(.semibold))
                        .padding(.horizontal, DS.Space.xl)
                        .frame(minHeight: DS.Touch.minTarget)
                        .foregroundStyle(.white)
                        .background(
                            LinearGradient(
                                colors: [palette.accentFillTop, palette.accentFill],
                                startPoint: .top,
                                endPoint: .bottom
                            ),
                            in: RoundedRectangle(cornerRadius: DS.Radius.md, style: .continuous)
                        )
                }
                .buttonStyle(DSButtonStyle())
            }
            .multilineTextAlignment(.center)
            .frame(maxWidth: 360)
            .padding(DS.Space.xl)
            .frame(maxWidth: .infinity)
        }
        .defaultScrollAnchor(.center)
    }
}
