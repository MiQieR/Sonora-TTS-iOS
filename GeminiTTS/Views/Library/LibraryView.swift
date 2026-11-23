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

    var body: some View {
        NavigationStack {
            ZStack {
                // 全屏铺底背景，彻底避免空态或窄内容时左右漏黑边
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
            .navigationTitle("语音库")
            .navigationBarTitleDisplayMode(.large)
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
        }
    }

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
            .padding(.bottom, 84)
        }
        .scrollDismissesKeyboard(.interactively)
    }

    private func speechCard(_ item: GeneratedSpeechItem) -> some View {
        let isPlaying = audioPlayer.isPlayingSpeechItem(item.id)

        return DSCard(padding: DS.Space.lg) {
            VStack(alignment: .leading, spacing: DS.Space.md) {
                HStack(alignment: .top, spacing: DS.Space.md) {
                    DSIconButton(
                        systemImage: isPlaying ? "pause.fill" : "play.fill",
                        accessibilityLabel: isPlaying ? "暂停 \(item.title)" : "播放 \(item.title)",
                        tint: isPlaying ? .white : DS.ColorToken.accent,
                        background: isPlaying ? DS.ColorToken.accent : DS.ColorToken.accent.opacity(0.10)
                    ) {
                        appState.togglePlayLibraryItem(item)
                    }

                    NavigationLink(value: item) {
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
