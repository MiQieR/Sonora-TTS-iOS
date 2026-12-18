import SwiftUI
import UIKit

/// 方案 B 独立「音色」Tab：聚合全局搜索、我的定制音色（设计 / 混音 / 复刻预览 / 导入 / 管理）与官方 30 种音色库
struct VoicesHubView: View {
    @EnvironmentObject private var appState: AppState
    @EnvironmentObject private var apiKeyStore: APIKeyStore
    @EnvironmentObject private var customVoiceStore: CustomVoiceStore
    @EnvironmentObject private var audioPlayer: AudioPlayerManager
    @Environment(\.appTheme) private var theme
    @Environment(\.colorScheme) private var scheme
    @Environment(\.dynamicTypeSize) private var typeSize

    @State private var searchText: String = ""
    @State private var selectedGender: VoiceGender = .all
    @State private var activeSheet: ActiveSheet?
    @State private var deletingVoice: CustomVoice?

    private enum ActiveSheet: Identifiable {
        case design
        case remix(VoiceSelection)
        case importID
        case replication
        case editProfile(CustomVoice)

        var id: String {
            switch self {
            case .design: return "design"
            case .remix(let base): return "remix:\(base.id)"
            case .importID: return "importID"
            case .replication: return "replication"
            case .editProfile(let voice): return "edit:\(voice.id.uuidString)"
            }
        }
    }

    private var trimmedQuery: String {
        searchText.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var isSearching: Bool {
        !trimmedQuery.isEmpty
    }

    private var filteredCustomVoices: [CustomVoice] {
        customVoiceStore.filteredVoices(matching: trimmedQuery)
    }

    private var filteredOfficialVoices: [TTSVoice] {
        let query = trimmedQuery.lowercased()
        return TTSVoice.allVoices.filter { voice in
            let matchesGender = selectedGender == .all || voice.gender == selectedGender
            guard matchesGender else { return false }
            guard !query.isEmpty else { return true }
            return voice.name.lowercased().contains(query)
                || voice.styleCN.lowercased().contains(query)
                || voice.styleEN.lowercased().contains(query)
                || voice.descriptionCN.lowercased().contains(query)
        }
    }

    var body: some View {
        let palette = theme.palette
        let enabled = apiKeyStore.hasEnabledKey

        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: DS.Space.lg) {
                    StudioMasthead(
                        keyStatus: enabled ? "密钥已启用" : (apiKeyStore.keys.isEmpty ? "未配置密钥" : "密钥未启用"),
                        hasEnabledKey: enabled
                    ) {
                        appState.selectedTab = .settings
                    }

                    // 顶部全局搜索框（同时检索我的定制音色与官方音色库）
                    DSSearchField(prompt: "搜索官方或我的定制音色", text: $searchText)
                        .accessibilityIdentifier("voices.globalSearch")

                    if isSearching && filteredCustomVoices.isEmpty && filteredOfficialVoices.isEmpty {
                        ContentUnavailableView {
                            Label("未找到匹配的音色", systemImage: "magnifyingglass")
                        } description: {
                            Text("没有匹配「\(trimmedQuery)」的定制或官方音色。")
                        } actions: {
                            Button("清除搜索") {
                                searchText = ""
                                selectedGender = .all
                            }
                        }
                        .padding(.vertical, DS.Space.xxl)
                    } else {
                        if !isSearching || !filteredCustomVoices.isEmpty {
                            customVoicesSection
                        }

                        if !isSearching || !filteredOfficialVoices.isEmpty {
                            officialVoicesSection
                        }
                    }
                }
                .padding(.horizontal, DS.Space.lg)
                .padding(.top, DS.Space.sm)
                .padding(.bottom, DS.Space.xl)
                .frame(maxWidth: 1000)
                .frame(maxWidth: .infinity)
            }
            .scrollDismissesKeyboard(.interactively)
            .background { StudioAmbientBackground() }
            .navigationTitle("音色")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar(.hidden, for: .navigationBar)
            .safeAreaInset(edge: .bottom, spacing: 0) {
                if appState.shouldShowMiniPlayer {
                    MiniPlayerBar()
                }
            }
            .sheet(item: $activeSheet) { sheet in
                Group {
                    switch sheet {
                    case .design:
                        VoiceDesignSheet()
                    case .remix(let base):
                        VoiceRemixSheet(initialBase: base)
                    case .importID:
                        ImportVoiceIDSheet()
                    case .replication:
                        VoiceReplicationSheet()
                    case .editProfile(let voice):
                        EditCustomVoiceSheet(voice: voice)
                    }
                }
                .tint(palette.accent)
                .environment(\.appTheme, appState.appTheme)
                .preferredColorScheme(appState.appearanceMode.colorScheme)
            }
            .confirmationDialog(
                "删除定制音色「\(deletingVoice?.displayName ?? "")」？",
                isPresented: Binding(
                    get: { deletingVoice != nil },
                    set: { if !$0 { deletingVoice = nil } }
                ),
                titleVisibility: .visible
            ) {
                if let target = deletingVoice {
                    if !target.isStatelessKey {
                        Button("同时从 Google 云端删除", role: .destructive) {
                            deleteCustomVoice(target, alsoDeleteRemote: true)
                        }
                        .disabled(!apiKeyStore.hasEnabledKey)
                    }
                    Button("仅移除本地记录", role: .destructive) {
                        deleteCustomVoice(target, alsoDeleteRemote: false)
                    }
                }
                Button("取消", role: .cancel) { deletingVoice = nil }
            } message: {
                if deletingVoice?.isStatelessKey == true {
                    Text("该音色使用零云端留存的临时密钥（voicekey_…），仅从本机移除记录即可。")
                } else {
                    Text("从云端删除将释放 1 个项目音色配额（上限 200 个），删除后无法恢复。")
                }
            }
            .onDisappear {
                appState.stopVoicePreview()
            }
        }
    }

    // MARK: - Section 1: 我的定制音色（合并原声音工坊 + 我的音色）

    private var customVoicesSection: some View {
        let palette = theme.palette
        let warm = theme.usesWarmPaperStyle

        return VStack(alignment: .leading, spacing: DS.Space.md) {
            HStack(spacing: DS.Space.sm) {
                Text("我的定制音色")
                    .font(.title3.bold())
                    .foregroundStyle(palette.textPrimary)
                    .accessibilityAddTraits(.isHeader)

                DSBadge(
                    text: "\(customVoiceStore.voices.count) / \(CustomVoiceStore.projectQuotaLimit)",
                    tint: palette.textSecondary,
                    background: warm ? palette.surfaceSecondary : palette.surfaceStrong
                )
                .monospacedDigit()

                Spacer(minLength: DS.Space.xs)

                // 方案 A 风格「导入 Voice ID」按钮（带 square.and.arrow.down 图标）
                Button {
                    UIImpactFeedbackGenerator(style: .light).impactOccurred()
                    appState.stopVoicePreview()
                    activeSheet = .importID
                } label: {
                    Label("导入 Voice ID", systemImage: CustomVoiceSourceKind.imported.symbolName)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(warm ? palette.brandPrimary : palette.accent)
                        .padding(.horizontal, DS.Space.md)
                        .padding(.vertical, 7)
                        .background(
                            warm ? palette.surface : palette.accentSurface,
                            in: Capsule()
                        )
                        .overlay {
                            Capsule().strokeBorder(
                                warm ? palette.hairlineStrong : palette.accent.opacity(0.22),
                                lineWidth: palette.cardBorderWidth
                            )
                        }
                        .frame(minHeight: DS.Touch.minTarget)
                        .contentShape(Rectangle())
                }
                .buttonStyle(DSButtonStyle())
                .accessibilityIdentifier("voices.importVoiceID")
            }

            if !isSearching {
                creationBento
            }

            if !filteredCustomVoices.isEmpty {
                VStack(spacing: DS.Space.sm) {
                    ForEach(filteredCustomVoices) { voice in
                        CustomVoiceRowCard(
                            voice: voice,
                            onUseInWorkspace: {
                                UIImpactFeedbackGenerator(style: .light).impactOccurred()
                                appState.applyVoiceToWorkspace(.custom(voice))
                            },
                            onRemixFromVoice: {
                                UIImpactFeedbackGenerator(style: .light).impactOccurred()
                                appState.stopVoicePreview()
                                activeSheet = .remix(.custom(voice))
                            },
                            onEditProfile: {
                                appState.stopVoicePreview()
                                activeSheet = .editProfile(voice)
                            },
                            onCopyID: {
                                UIPasteboard.general.string = voice.remoteVoiceID
                                appState.showToast("已复制 Voice ID", style: .success)
                            },
                            onRefreshSample: {
                                refreshRemoteSample(for: voice)
                            },
                            onDelete: {
                                deletingVoice = voice
                            }
                        )
                    }
                }
            } else if !isSearching {
                Text("通过「音色设计」「音色混音」或「声音复刻」创建的专属声线会显示在这里，自动支持离线试听与跨设备备份。")
                    .font(.caption)
                    .foregroundStyle(palette.textSecondary)
                    .padding(.horizontal, DS.Space.xs)
            }
        }
    }

    private var creationBento: some View {
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(spacing: DS.Space.sm))
            : AnyLayout(HStackLayout(spacing: DS.Space.sm))

        return VStack(spacing: DS.Space.sm) {
            layout {
                CreationActionTile(
                    title: "音色设计",
                    subtitle: "一句话描述全新声线",
                    symbol: CustomVoiceSourceKind.designed.symbolName,
                    isEmphasized: true
                ) {
                    UIImpactFeedbackGenerator(style: .light).impactOccurred()
                    appState.stopVoicePreview()
                    activeSheet = .design
                }
                .accessibilityIdentifier("voices.action.design")

                CreationActionTile(
                    title: "音色混音",
                    subtitle: "基于现有音色微调质感",
                    symbol: CustomVoiceSourceKind.remixed.symbolName,
                    isEmphasized: false
                ) {
                    UIImpactFeedbackGenerator(style: .light).impactOccurred()
                    appState.stopVoicePreview()
                    activeSheet = .remix(.prebuilt(.defaultVoice))
                }
                .accessibilityIdentifier("voices.action.remix")
            }

            // 声音复刻（音色克隆）入口横条
            ReplicationActionBanner {
                UIImpactFeedbackGenerator(style: .light).impactOccurred()
                appState.stopVoicePreview()
                activeSheet = .replication
            }
            .accessibilityIdentifier("voices.action.replication")
        }
    }

    // MARK: - Section 2: 官方音色库（移除右侧副标题小字与重复搜索框）

    private var officialVoicesSection: some View {
        let palette = theme.palette

        return VStack(alignment: .leading, spacing: DS.Space.md) {
            Text("官方音色库")
                .font(.title3.bold())
                .foregroundStyle(palette.textPrimary)
                .accessibilityAddTraits(.isHeader)

            Picker("性别筛选", selection: $selectedGender) {
                ForEach(VoiceGender.allCases) { gender in
                    Text(gender.rawValue).tag(gender)
                }
            }
            .pickerStyle(.segmented)

            if filteredOfficialVoices.isEmpty {
                ContentUnavailableView {
                    Label("该分类下暂无匹配音色", systemImage: "person.wave.2")
                } actions: {
                    Button("查看全部性别") {
                        selectedGender = .all
                    }
                }
                .padding(.vertical, DS.Space.lg)
            } else {
                LazyVGrid(
                    columns: [GridItem(typeSize.isAccessibilitySize ? .flexible() : .adaptive(minimum: 152), spacing: DS.Space.md)],
                    spacing: DS.Space.md
                ) {
                    ForEach(filteredOfficialVoices) { voice in
                        StudioVoiceTile(
                            voice: voice,
                            isSelected: false,
                            showsDetails: true
                        ) {
                            UIImpactFeedbackGenerator(style: .light).impactOccurred()
                            appState.applyVoiceToWorkspace(.prebuilt(voice))
                        }
                        .contextMenu {
                            Button("去工作台朗读", systemImage: "waveform") {
                                appState.applyVoiceToWorkspace(.prebuilt(voice))
                            }
                            Button("基于此音色混音", systemImage: CustomVoiceSourceKind.remixed.symbolName) {
                                appState.stopVoicePreview()
                                activeSheet = .remix(.prebuilt(voice))
                            }
                        }
                    }
                }
            }
        }
    }

    // MARK: - Actions

    private func refreshRemoteSample(for voice: CustomVoice) {
        let keys = apiKeyStore.enabledKeysWithSecrets
        guard !keys.isEmpty else {
            appState.showToast("请先配置可用 API Key", style: .error)
            return
        }
        let baseURL = appState.customBaseURL
        Task {
            do {
                let remote = try await appState.ttsClient.fetchVoice(
                    voiceID: voice.remoteVoiceID,
                    keys: keys,
                    preferredKeyID: voice.boundKeyID,
                    baseURLString: baseURL
                )
                guard let wavData = remote.sampleAudioWAV, !wavData.isEmpty else {
                    appState.showToast("云端未返回该音色的示例音频", style: .info)
                    return
                }
                try customVoiceStore.updateSampleAudio(id: voice.id, wavData: wavData)
                appState.showToast("已更新离线试听样例", style: .success)
            } catch {
                appState.showToast("同步失败：\(error.localizedDescription)", style: .error)
            }
        }
    }

    private func deleteCustomVoice(_ voice: CustomVoice, alsoDeleteRemote: Bool) {
        deletingVoice = nil
        if audioPlayer.isPlayingCustomVoiceSample(voice.id) {
            audioPlayer.stop()
        }

        if alsoDeleteRemote {
            let keys = apiKeyStore.enabledKeysWithSecrets
            let baseURL = appState.customBaseURL
            customVoiceStore.delete(id: voice.id)
            Task {
                do {
                    try await appState.ttsClient.deleteVoice(
                        voiceID: voice.remoteVoiceID,
                        keys: keys,
                        preferredKeyID: voice.boundKeyID,
                        baseURLString: baseURL
                    )
                    appState.showToast("已从本地与云端删除", style: .success)
                } catch {
                    appState.showToast("已移除本地记录（云端删除未成功：\(error.localizedDescription)）", style: .info)
                }
            }
        } else {
            customVoiceStore.delete(id: voice.id)
            appState.showToast("已移除本地记录", style: .info)
        }
    }
}

// MARK: - Creation Bento Components

private struct CreationActionTile: View {
    let title: String
    let subtitle: String
    let symbol: String
    let isEmphasized: Bool
    let action: () -> Void

    @Environment(\.appTheme) private var theme
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let palette = theme.palette
        let warm = theme.usesWarmPaperStyle
        let cornerRadius: CGFloat = warm ? 16 : DS.Radius.lg

        Button(action: action) {
            VStack(alignment: .leading, spacing: DS.Space.sm) {
                HStack {
                    Image(systemName: symbol)
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(
                            isEmphasized
                                ? (warm ? palette.brandForeground : .white)
                                : (warm ? palette.brandPrimary : palette.accent)
                        )
                        .frame(width: 34, height: 34)
                        .background(
                            isEmphasized
                                ? (warm ? palette.brandFill : palette.accentFill)
                                : (warm ? palette.brandBadgeBackground : palette.accentSurface),
                            in: RoundedRectangle(cornerRadius: 10, style: .continuous)
                        )
                        .accessibilityHidden(true)

                    Spacer(minLength: 0)

                    Image(systemName: "arrow.up.right")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(palette.textTertiary)
                        .accessibilityHidden(true)
                }

                VStack(alignment: .leading, spacing: 3) {
                    Text(title)
                        .font(.headline)
                        .foregroundStyle(palette.textPrimary)
                    Text(subtitle)
                        .font(.caption)
                        .foregroundStyle(palette.textSecondary)
                        .lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .padding(DS.Space.md)
            .frame(maxWidth: .infinity, minHeight: 104, alignment: .topLeading)
            .background(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .fill(palette.surface)
                    .shadow(
                        color: scheme == .dark ? .clear : palette.cardShadowLightColor,
                        radius: palette.cardShadowRadius,
                        y: palette.cardShadowYOffset
                    )
            )
            .overlay {
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .strokeBorder(
                        isEmphasized && !warm ? palette.accent.opacity(0.32) : palette.hairline,
                        lineWidth: palette.cardBorderWidth
                    )
            }
        }
        .buttonStyle(DSButtonStyle())
    }
}

private struct ReplicationActionBanner: View {
    let action: () -> Void

    @Environment(\.appTheme) private var theme
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let palette = theme.palette
        let warm = theme.usesWarmPaperStyle
        let cornerRadius: CGFloat = warm ? 15 : DS.Radius.md

        Button(action: action) {
            HStack(spacing: DS.Space.md) {
                Image(systemName: CustomVoiceSourceKind.replicated.symbolName)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(warm ? palette.brandPrimary : palette.accent)
                    .frame(width: 34, height: 34)
                    .background(
                        warm ? palette.brandBadgeBackground : palette.accentSurface,
                        in: RoundedRectangle(cornerRadius: 10, style: .continuous)
                    )
                    .accessibilityHidden(true)

                VStack(alignment: .leading, spacing: 2) {
                    Text("声音复刻")
                        .font(.headline)
                        .foregroundStyle(palette.textPrimary)
                    Text("录制或上传参考音频，克隆专属声线")
                        .font(.caption)
                        .foregroundStyle(palette.textSecondary)
                        .lineLimit(1)
                }

                Spacer(minLength: 0)

                Image(systemName: "arrow.up.right")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(palette.textTertiary)
                    .accessibilityHidden(true)
            }
            .padding(.horizontal, DS.Space.md)
            .padding(.vertical, DS.Space.sm + 2)
            .frame(minHeight: 60)
            .background(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .fill(palette.surface)
                    .shadow(
                        color: scheme == .dark ? .clear : palette.cardShadowLightColor,
                        radius: warm ? 6 : 0,
                        y: warm ? 2 : 0
                    )
            )
            .overlay {
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .strokeBorder(palette.hairline, lineWidth: palette.cardBorderWidth)
            }
        }
        .buttonStyle(DSButtonStyle())
    }
}

// MARK: - Custom Voice Card (No text source pills; relies strictly on matching corner icon badge)

private struct CustomVoiceRowCard: View {
    let voice: CustomVoice
    let onUseInWorkspace: () -> Void
    let onRemixFromVoice: () -> Void
    let onEditProfile: () -> Void
    let onCopyID: () -> Void
    let onRefreshSample: () -> Void
    let onDelete: () -> Void

    @Environment(\.appTheme) private var theme
    @Environment(\.colorScheme) private var scheme

    private var showsSeparateSubtitle: Bool {
        if voice.tags.isEmpty { return true }
        if let prompt = voice.prompt?.trimmingCharacters(in: .whitespacesAndNewlines), !prompt.isEmpty {
            return true
        }
        if let base = voice.baseVoiceDisplayName, !base.isEmpty {
            return true
        }
        return false
    }

    var body: some View {
        let palette = theme.palette
        let warm = theme.usesWarmPaperStyle
        let cornerRadius: CGFloat = warm ? 16 : DS.Radius.md

        VStack(alignment: .leading, spacing: DS.Space.sm) {
            HStack(alignment: .top, spacing: DS.Space.md) {
                // 右下角角标严格与创作入口图标一致（wand.and.stars / tuningfork / square.and.arrow.down / mic.badge.plus），不显示技术来源文字胶囊
                VoiceArtwork(
                    voiceName: voice.displayName,
                    sourceKind: voice.sourceKind,
                    customIconSymbol: voice.customIconSymbol,
                    customIconPaletteIndex: voice.customIconPaletteIndex
                )
                .frame(width: 46, height: 46)
                .accessibilityLabel(voice.sourceKind.accessibilityDescription)

                VStack(alignment: .leading, spacing: 4) {
                    Text(voice.displayName)
                        .font(.headline)
                        .foregroundStyle(palette.textPrimary)
                        .lineLimit(1)

                    if showsSeparateSubtitle {
                        Text(voice.workspaceSubtitle)
                            .font(.caption)
                            .foregroundStyle(palette.textSecondary)
                            .lineLimit(2)
                            .fixedSize(horizontal: false, vertical: true)
                    }

                    if !voice.tags.isEmpty {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 5) {
                                ForEach(voice.tags, id: \.self) { tag in
                                    Text("#\(tag)")
                                        .font(.caption2.weight(.medium))
                                        .foregroundStyle(palette.textSecondary)
                                        .padding(.horizontal, 7)
                                        .padding(.vertical, 2.5)
                                        .background(palette.surfaceSecondary, in: Capsule())
                                }
                            }
                        }
                    }
                }

                Spacer(minLength: 0)

                HStack(spacing: 2) {
                    VoiceSelectionPreviewButton(selection: .custom(voice))

                    Menu {
                        Button("以此音色继续混音", systemImage: CustomVoiceSourceKind.remixed.symbolName, action: onRemixFromVoice)
                        Button("编辑名称、标签与图标", systemImage: "pencil", action: onEditProfile)
                        Button("复制 Voice ID", systemImage: "doc.on.doc", action: onCopyID)
                        if !voice.isStatelessKey {
                            Button("更新云端试听样例", systemImage: "arrow.clockwise", action: onRefreshSample)
                        }
                        Divider()
                        Button("删除音色", systemImage: "trash", role: .destructive, action: onDelete)
                    } label: {
                        Image(systemName: "ellipsis")
                            .font(.system(size: 15, weight: .medium))
                            .foregroundStyle(palette.textSecondary)
                            .frame(width: DS.Touch.minTarget, height: DS.Touch.minTarget)
                            .contentShape(Rectangle())
                    }
                    .accessibilityLabel("更多操作")
                }
            }

            DSHairlineDivider()

            HStack(spacing: DS.Space.sm) {
                Text(voice.shortRemoteID)
                    .font(.system(.caption2, design: .monospaced))
                    .foregroundStyle(palette.textTertiary)
                    .lineLimit(1)

                if voice.isStatelessKey {
                    Text(voice.isExpired ? "· 已过期" : "· 7 天密钥")
                        .font(.caption2)
                        .foregroundStyle(voice.isExpired ? palette.danger : palette.warning)
                        .lineLimit(1)
                } else if let keyLabel = voice.boundKeyLabel, !keyLabel.isEmpty {
                    Text("· \(keyLabel)")
                        .font(.caption2)
                        .foregroundStyle(palette.textTertiary)
                        .lineLimit(1)
                }

                Spacer(minLength: 0)

                Button(action: onUseInWorkspace) {
                    HStack(spacing: 4) {
                        Text("去朗读")
                        Image(systemName: "arrow.right")
                            .font(.caption2.weight(.semibold))
                    }
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(warm ? palette.brandPrimary : palette.accent)
                    .padding(.horizontal, DS.Space.md)
                    .padding(.vertical, 6)
                    .background(
                        warm ? palette.brandBadgeBackground : palette.accentSurface,
                        in: Capsule()
                    )
                    .frame(minHeight: 36)
                    .contentShape(Rectangle())
                }
                .buttonStyle(DSButtonStyle())
            }
        }
        .padding(DS.Space.md)
        .background(
            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                .fill(palette.surface)
                .shadow(
                    color: scheme == .dark ? .clear : palette.cardShadowLightColor,
                    radius: warm ? 8 : 0,
                    y: warm ? 3 : 0
                )
        )
        .overlay {
            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                .strokeBorder(palette.hairline, lineWidth: palette.cardBorderWidth)
        }
    }
}
