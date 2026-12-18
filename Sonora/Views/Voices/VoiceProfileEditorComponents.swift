import SwiftUI
import UIKit

/// 可复用的音色标签编辑器（支持预设快捷标签、自定义标签添加与移除）
struct VoiceTagsEditorView: View {
    @Binding var tags: [String]
    @State private var draftTag: String = ""

    @Environment(\.appTheme) private var theme

    var body: some View {
        let palette = theme.palette
        let warm = theme.usesWarmPaperStyle

        VStack(alignment: .leading, spacing: DS.Space.sm) {
            HStack {
                Text("音色标签（可选，最多 \(CustomVoiceTagPreset.maxTagCount) 个）")
                    .font(.caption.weight(.medium))
                    .foregroundStyle(palette.textSecondary)
                Spacer()
                if !tags.isEmpty {
                    Text("\(tags.count) / \(CustomVoiceTagPreset.maxTagCount)")
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(palette.textTertiary)
                }
            }

            if !tags.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: DS.Space.xs) {
                        ForEach(tags, id: \.self) { tag in
                            HStack(spacing: 4) {
                                Text("#\(tag)")
                                    .font(.caption.weight(.semibold))
                                Button {
                                    UIImpactFeedbackGenerator(style: .light).impactOccurred()
                                    tags.removeAll(where: { $0 == tag })
                                } label: {
                                    Image(systemName: "xmark")
                                        .font(.system(size: 9, weight: .bold))
                                        .padding(3)
                                }
                                .buttonStyle(.plain)
                                .accessibilityLabel("移除标签 \(tag)")
                            }
                            .foregroundStyle(warm ? palette.brandPrimary : palette.accent)
                            .padding(.leading, DS.Space.sm + 2)
                            .padding(.trailing, DS.Space.xs + 2)
                            .padding(.vertical, 6)
                            .background(
                                warm ? palette.brandBadgeBackground : palette.accentSurface,
                                in: Capsule()
                            )
                            .overlay {
                                Capsule().strokeBorder(
                                    (warm ? palette.brandPrimary : palette.accent).opacity(0.28),
                                    lineWidth: palette.cardBorderWidth
                                )
                            }
                        }
                    }
                }
            }

            // 自定义标签输入框
            HStack(spacing: DS.Space.xs) {
                TextField("添加自定义标签（如：播客、温暖）", text: $draftTag)
                    .font(.subheadline)
                    .textFieldStyle(.roundedBorder)
                    .submitLabel(.done)
                    .onSubmit { addCustomTag() }
                    .disabled(tags.count >= CustomVoiceTagPreset.maxTagCount)

                Button("添加") {
                    addCustomTag()
                }
                .font(.caption.weight(.semibold))
                .buttonStyle(.bordered)
                .controlSize(.small)
                .disabled(
                    draftTag.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                        || tags.count >= CustomVoiceTagPreset.maxTagCount
                )
            }

            // 常用快捷标签
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: DS.Space.xs) {
                    ForEach(CustomVoiceTagPreset.defaults, id: \.self) { preset in
                        let selected = tags.contains(where: { $0.caseInsensitiveCompare(preset) == .orderedSame })
                        Button {
                            UIImpactFeedbackGenerator(style: .light).impactOccurred()
                            toggleTag(preset)
                        } label: {
                            Text(preset)
                                .font(.caption.weight(selected ? .semibold : .regular))
                                .foregroundStyle(
                                    selected
                                        ? (warm ? palette.brandPrimary : palette.accent)
                                        : palette.textSecondary
                                )
                                .padding(.horizontal, DS.Space.md)
                                .frame(minHeight: 32)
                                .background(
                                    selected
                                        ? (warm ? palette.brandBadgeBackground : palette.accentSurface)
                                        : palette.surfaceSecondary,
                                    in: Capsule()
                                )
                                .overlay {
                                    Capsule().strokeBorder(
                                        selected ? (warm ? palette.brandPrimary : palette.accent) : palette.hairline,
                                        lineWidth: palette.cardBorderWidth
                                    )
                                }
                        }
                        .buttonStyle(.plain)
                        .disabled(!selected && tags.count >= CustomVoiceTagPreset.maxTagCount)
                    }
                }
            }
        }
    }

    private func toggleTag(_ tag: String) {
        if let idx = tags.firstIndex(where: { $0.caseInsensitiveCompare(tag) == .orderedSame }) {
            tags.remove(at: idx)
        } else if tags.count < CustomVoiceTagPreset.maxTagCount {
            tags = CustomVoiceTagPreset.sanitize(tags + [tag])
        }
    }

    private func addCustomTag() {
        let cleaned = draftTag.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty, tags.count < CustomVoiceTagPreset.maxTagCount else { return }
        tags = CustomVoiceTagPreset.sanitize(tags + [cleaned])
        draftTag = ""
    }
}

/// 可复用的定制音色图标与配色选择器（支持 15 种精选 SF Symbol + 默认声波轮廓与 6 种主题和谐色板）
struct VoiceIconPickerView: View {
    let voiceName: String
    let sourceKind: CustomVoiceSourceKind
    @Binding var selectedSymbol: String?
    @Binding var selectedPaletteIndex: Int?

    @Environment(\.appTheme) private var theme
    @Environment(\.colorScheme) private var scheme

    private let columns = Array(repeating: GridItem(.flexible(), spacing: DS.Space.sm), count: 6)

    var body: some View {
        let palette = theme.palette
        let warm = theme.usesWarmPaperStyle
        let accentColor = warm ? palette.brandPrimary : palette.accent

        VStack(alignment: .leading, spacing: DS.Space.sm) {
            Text("音色图标")
                .font(.caption.weight(.medium))
                .foregroundStyle(palette.textSecondary)

            LazyVGrid(columns: columns, spacing: DS.Space.sm) {
                ForEach(CustomVoiceIconOption.presets) { option in
                    let isSelected = selectedSymbol == option.symbolName
                    Button {
                        UIImpactFeedbackGenerator(style: .light).impactOccurred()
                        selectedSymbol = option.symbolName
                        if option.symbolName != nil && selectedPaletteIndex == nil {
                            selectedPaletteIndex = 0
                        }
                    } label: {
                        Color.clear
                            .aspectRatio(1, contentMode: .fit)
                            .overlay {
                                if let symbol = option.symbolName {
                                    let swatch = VoiceArtwork.iconPalette(
                                        index: selectedPaletteIndex ?? 0,
                                        scheme: scheme
                                    )
                                    ZStack {
                                        RoundedRectangle(cornerRadius: 11, style: .continuous)
                                            .fill(isSelected ? swatch.background : palette.surfaceSecondary)
                                        Image(systemName: symbol)
                                            .font(.system(size: 17, weight: .semibold))
                                            .foregroundStyle(isSelected ? swatch.ink : palette.textSecondary)
                                    }
                                } else {
                                    VoiceArtwork(voiceName: voiceName.isEmpty ? "声" : voiceName)
                                        .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
                                }
                            }
                            .overlay {
                                RoundedRectangle(cornerRadius: 11, style: .continuous)
                                    .strokeBorder(
                                        isSelected ? accentColor : palette.hairline,
                                        lineWidth: isSelected ? 1.8 : palette.cardBorderWidth
                                    )
                            }
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(option.label)
                    .accessibilityAddTraits(isSelected ? .isSelected : [])
                }
            }

            if selectedSymbol != nil {
                HStack(spacing: DS.Space.sm) {
                    Text("图标配色")
                        .font(.caption)
                        .foregroundStyle(palette.textSecondary)
                    Spacer()
                    ForEach(0..<CustomVoiceIconOption.paletteLabels.count, id: \.self) { index in
                        let swatch = VoiceArtwork.iconPalette(index: index, scheme: scheme)
                        let active = (selectedPaletteIndex ?? 0) == index
                        Button {
                            UIImpactFeedbackGenerator(style: .light).impactOccurred()
                            selectedPaletteIndex = index
                        } label: {
                            Circle()
                                .fill(swatch.background)
                                .frame(width: 26, height: 26)
                                .overlay {
                                    Circle().strokeBorder(swatch.ink.opacity(0.65), lineWidth: active ? 2 : 0.8)
                                }
                                .overlay {
                                    if active {
                                        Image(systemName: "checkmark")
                                            .font(.system(size: 10, weight: .bold))
                                            .foregroundStyle(swatch.ink)
                                    }
                                }
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(CustomVoiceIconOption.paletteLabels[index])
                    }
                }
                .padding(.top, 2)
            }
        }
    }
}

/// 编辑已有定制音色的名称、标签与图标弹窗
struct EditCustomVoiceSheet: View {
    let voice: CustomVoice

    @EnvironmentObject private var appState: AppState
    @EnvironmentObject private var customVoiceStore: CustomVoiceStore
    @Environment(\.dismiss) private var dismiss
    @Environment(\.appTheme) private var theme

    @State private var displayName: String
    @State private var tags: [String]
    @State private var selectedIconSymbol: String?
    @State private var selectedPaletteIndex: Int?

    init(voice: CustomVoice) {
        self.voice = voice
        _displayName = State(initialValue: voice.displayName)
        _tags = State(initialValue: voice.tags)
        _selectedIconSymbol = State(initialValue: voice.customIconSymbol)
        _selectedPaletteIndex = State(initialValue: voice.customIconPaletteIndex)
    }

    var body: some View {
        let palette = theme.palette
        let trimmedName = displayName.trimmingCharacters(in: .whitespacesAndNewlines)

        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: DS.Space.md) {
                    DSCard {
                        VStack(alignment: .leading, spacing: DS.Space.md) {
                            HStack(spacing: DS.Space.md) {
                                VoiceArtwork(
                                    voiceName: trimmedName.isEmpty ? voice.displayName : trimmedName,
                                    sourceKind: voice.sourceKind,
                                    customIconSymbol: selectedIconSymbol,
                                    customIconPaletteIndex: selectedPaletteIndex
                                )
                                .frame(width: 52, height: 52)

                                VStack(alignment: .leading, spacing: 3) {
                                    Text(trimmedName.isEmpty ? voice.displayName : trimmedName)
                                        .font(.headline)
                                        .foregroundStyle(palette.textPrimary)
                                        .lineLimit(1)
                                    Text(tags.isEmpty ? voice.summaryLine : tags.joined(separator: " · "))
                                        .font(.caption)
                                        .foregroundStyle(palette.textSecondary)
                                        .lineLimit(2)
                                }
                                Spacer(minLength: 0)
                            }

                            DSHairlineDivider()

                            VStack(alignment: .leading, spacing: DS.Space.xs) {
                                Text("音色名称")
                                    .font(.caption.weight(.medium))
                                    .foregroundStyle(palette.textSecondary)
                                TextField("输入定制音色名称", text: $displayName)
                                    .textFieldStyle(.roundedBorder)
                            }

                            DSHairlineDivider()

                            VoiceTagsEditorView(tags: $tags)

                            DSHairlineDivider()

                            VoiceIconPickerView(
                                voiceName: trimmedName.isEmpty ? voice.displayName : trimmedName,
                                sourceKind: voice.sourceKind,
                                selectedSymbol: $selectedIconSymbol,
                                selectedPaletteIndex: $selectedPaletteIndex
                            )
                        }
                    }
                }
                .padding(.horizontal, DS.Space.lg)
                .padding(.top, DS.Space.md)
                .padding(.bottom, DS.Space.xl)
            }
            .scrollDismissesKeyboard(.interactively)
            .background { StudioAmbientBackground() }
            .navigationTitle("编辑音色档案")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("保存") {
                        customVoiceStore.updateProfile(
                            id: voice.id,
                            displayName: trimmedName.isEmpty ? voice.displayName : trimmedName,
                            tags: tags,
                            customIconSymbol: selectedIconSymbol,
                            customIconPaletteIndex: selectedPaletteIndex
                        )
                        UINotificationFeedbackGenerator().notificationOccurred(.success)
                        dismiss()
                        appState.showToast("已更新音色档案", style: .success)
                    }
                    .fontWeight(.semibold)
                    .disabled(trimmedName.isEmpty)
                }
            }
        }
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
    }
}
