import SwiftUI

/// 语气样板管理页（可在“设置”中推入，也可从“合成”页快捷弹出）
struct StylePresetManagerView: View {
    @EnvironmentObject private var appState: AppState
    @EnvironmentObject private var stylePresetStore: StylePresetStore
    @Environment(\.colorScheme) private var scheme

    @State private var showAddSheet = false
    @State private var editingPreset: StylePreset?
    @State private var showResetConfirm = false
    @State private var deletePreset: StylePreset?

    var body: some View {
        let palette = appState.appTheme.palette
        ZStack {
            StudioAmbientBackground()

            ScrollView {
                VStack(spacing: DS.Space.lg) {
                    DSCard(padding: DS.Space.lg) {
                        VStack(spacing: DS.Space.md) {
                            if stylePresetStore.presets.isEmpty {
                                VStack(spacing: DS.Space.sm) {
                                    Image(systemName: "text.bubble")
                                        .font(.system(size: 28, weight: .light))
                                        .foregroundStyle(DS.ColorToken.textTertiary)
                                    Text("暂无语气样板")
                                        .font(DS.Typography.body(scheme))
                                        .foregroundStyle(DS.ColorToken.textSecondary)
                                }
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, DS.Space.md)
                            } else {
                                ForEach(Array(stylePresetStore.presets.enumerated()), id: \.element.id) { index, preset in
                                    presetRow(preset, index: index)
                                    if index < stylePresetStore.presets.count - 1 {
                                        DSHairlineDivider()
                                    }
                                }
                            }

                            DSHairlineDivider()

                            HStack(spacing: DS.Space.sm) {
                                Button {
                                    showAddSheet = true
                                } label: {
                                    Label("新增样板", systemImage: "plus")
                                        .font(DS.Typography.body(scheme))
                                        .fontWeight(.semibold)
                                        .foregroundStyle(.white)
                                        .frame(maxWidth: .infinity)
                                        .frame(height: 44)
                                        .background(
                                            RoundedRectangle(cornerRadius: DS.Radius.sm, style: .continuous)
                                                .fill(DS.ColorToken.accentFill)
                                        )
                                }
                                .buttonStyle(DSButtonStyle())

                                Button {
                                    showResetConfirm = true
                                } label: {
                                    Text("恢复默认")
                                        .font(DS.Typography.body(scheme))
                                        .fontWeight(.medium)
                                        .foregroundStyle(DS.ColorToken.textPrimary)
                                        .padding(.horizontal, DS.Space.lg)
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
                .padding(DS.Space.lg)
                .padding(.bottom, DS.Space.xxl)
            }
        }
        .navigationTitle("语气样板")
        .navigationBarTitleDisplayMode(.inline)
        .sheet(isPresented: $showAddSheet) {
            AddOrEditStylePresetSheet(existing: nil)
                .tint(palette.accent)
                .environment(\.appTheme, appState.appTheme)
        }
        .sheet(item: $editingPreset) { preset in
            AddOrEditStylePresetSheet(existing: preset)
                .tint(palette.accent)
                .environment(\.appTheme, appState.appTheme)
        }
        .alert("删除语气样板？", isPresented: Binding(
            get: { deletePreset != nil }, set: { if !$0 { deletePreset = nil } }
        ), presenting: deletePreset) { preset in
            Button("取消", role: .cancel) {}
            Button("删除", role: .destructive) { stylePresetStore.delete(id: preset.id) }
        } message: { preset in
            Text("“\(preset.name)”将从快捷样板中移除。")
        }
        .confirmationDialog("恢复默认语气样板？", isPresented: $showResetConfirm, titleVisibility: .visible) {
            Button("恢复默认", role: .destructive) {
                withAnimation(DS.Motion.spring) {
                    stylePresetStore.resetToDefaults()
                }
                appState.showToast("已恢复默认语气样板", style: .success)
            }
            Button("取消", role: .cancel) {}
        } message: {
            Text("当前自定义样板将被替换为 6 个内置样板。")
        }
    }

    private func presetRow(_ preset: StylePreset, index: Int) -> some View {
        VStack(alignment: .leading, spacing: DS.Space.sm) {
            VStack(alignment: .leading, spacing: 3) {
                Text(preset.name)
                    .font(DS.Typography.body(scheme))
                    .fontWeight(.medium)
                    .foregroundStyle(DS.ColorToken.textPrimary)
                Text(preset.instruction)
                    .font(DS.Typography.caption(scheme))
                    .foregroundStyle(DS.ColorToken.textSecondary)
                    .lineSpacing(3)
            }

            HStack(spacing: DS.Space.sm) {
                Spacer()

                if index > 0 {
                    Button {
                        withAnimation(DS.Motion.spring) {
                            stylePresetStore.moveUp(id: preset.id)
                        }
                    } label: {
                        Text("上移")
                            .font(DS.Typography.caption(scheme))
                            .foregroundStyle(DS.ColorToken.textPrimary)
                            .padding(.horizontal, DS.Space.md)
                            .frame(minHeight: 44)
                            .background(
                                RoundedRectangle(cornerRadius: DS.Radius.sm, style: .continuous)
                                    .fill(DS.ColorToken.surfaceSecondary)
                            )
                    }
                    .buttonStyle(DSButtonStyle())
                }

                Button {
                    editingPreset = preset
                } label: {
                    Text("编辑")
                        .font(DS.Typography.caption(scheme))
                        .foregroundStyle(DS.ColorToken.textPrimary)
                        .padding(.horizontal, DS.Space.md)
                        .frame(minHeight: 44)
                        .background(
                            RoundedRectangle(cornerRadius: DS.Radius.sm, style: .continuous)
                                .fill(DS.ColorToken.surfaceSecondary)
                        )
                }
                .buttonStyle(DSButtonStyle())

                Button(role: .destructive) {
                    deletePreset = preset
                } label: {
                    Text("删除")
                        .font(DS.Typography.caption(scheme))
                        .foregroundStyle(DS.ColorToken.danger)
                        .padding(.horizontal, DS.Space.md)
                        .frame(minHeight: 44)
                        .background(
                            RoundedRectangle(cornerRadius: DS.Radius.sm, style: .continuous)
                                .fill(DS.ColorToken.danger.opacity(0.10))
                        )
                }
                .buttonStyle(DSButtonStyle())
            }
        }
    }
}

private struct AddOrEditStylePresetSheet: View {
    let existing: StylePreset?

    @EnvironmentObject private var appState: AppState
    @EnvironmentObject private var stylePresetStore: StylePresetStore
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var scheme

    @State private var name: String = ""
    @State private var instruction: String = ""

    private var canSave: Bool {
        !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && !instruction.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private var hasUnsavedChanges: Bool {
        if let existing {
            return name != existing.name || instruction != existing.instruction
        }
        return !name.isEmpty || !instruction.isEmpty
    }

    var body: some View {
        NavigationStack {
            ZStack {
                StudioAmbientBackground()

                ScrollView {
                    VStack(alignment: .leading, spacing: DS.Space.lg) {
                        VStack(alignment: .leading, spacing: DS.Space.sm) {
                            Text("按钮名称")
                                .font(DS.Typography.caption(scheme))
                                .foregroundStyle(DS.ColorToken.textSecondary)
                            TextField("例如：睡前故事、财经快讯", text: $name)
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
                            Text("填入语气框的提示词")
                                .font(DS.Typography.caption(scheme))
                                .foregroundStyle(DS.ColorToken.textSecondary)
                            TextField("例如：温柔舒缓、语速偏慢、带一丝笑意", text: $instruction, axis: .vertical)
                                .font(DS.Typography.body(scheme))
                                .lineLimit(2...4)
                                .padding(.horizontal, DS.Space.md)
                                .padding(.vertical, DS.Space.md)
                                .background(
                                    RoundedRectangle(cornerRadius: DS.Radius.sm, style: .continuous)
                                        .fill(DS.ColorToken.surface)
                                )
                                .overlay(
                                    RoundedRectangle(cornerRadius: DS.Radius.sm, style: .continuous)
                                        .strokeBorder(DS.ColorToken.hairline, lineWidth: 0.5)
                                )
                        }

                        DSPrimaryButton(
                            title: existing == nil ? "添加样板" : "保存修改",
                            isDisabled: !canSave
                        ) {
                            if let existing {
                                stylePresetStore.update(id: existing.id, name: name, instruction: instruction)
                                appState.showToast("已更新语气样板", style: .success)
                            } else {
                                _ = stylePresetStore.add(name: name, instruction: instruction)
                                appState.showToast("已添加语气样板", style: .success)
                            }
                            dismiss()
                        }
                    }
                    .padding(DS.Space.lg)
                }
            }
            .navigationTitle(existing == nil ? "新增语气样板" : "编辑语气样板")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("取消") { dismiss() }
                }
            }
            .onAppear {
                if let existing {
                    name = existing.name
                    instruction = existing.instruction
                }
            }
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
        .interactiveDismissDisabled(hasUnsavedChanges)
        .preferredColorScheme(appState.appearanceMode.colorScheme)
    }
}
