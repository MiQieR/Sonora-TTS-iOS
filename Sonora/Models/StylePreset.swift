import Foundation
import SwiftUI

/// 外观模式：系统自动 / 明亮 / 暗色
enum AppAppearanceMode: String, CaseIterable, Identifiable, Codable {
    case system = "system"
    case light = "light"
    case dark = "dark"

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .system: return "系统自动"
        case .light: return "明亮"
        case .dark: return "暗色"
        }
    }

    var colorScheme: ColorScheme? {
        switch self {
        case .system: return nil
        case .light: return .light
        case .dark: return .dark
        }
    }
}

/// 可在设置中编辑的“语气与表达”样板
struct StylePreset: Identifiable, Codable, Hashable {
    let id: UUID
    var name: String
    var instruction: String

    init(id: UUID = UUID(), name: String, instruction: String) {
        self.id = id
        self.name = name
        self.instruction = instruction
    }

    static let defaults: [StylePreset] = [
        StylePreset(name: "温柔舒缓", instruction: "温柔舒缓、语速平缓、亲切放松"),
        StylePreset(name: "新闻播报", instruction: "专业客观、吐字清晰、新闻播报口吻"),
        StylePreset(name: "沉稳旁白", instruction: "沉稳大气、富有叙述感、纪录片旁白"),
        StylePreset(name: "热情活力", instruction: "热情明快、富有感染力与节奏感"),
        StylePreset(name: "轻声低语", instruction: "轻声细语、贴近耳边、安静克制"),
        StylePreset(name: "语速稍快", instruction: "自然流畅、语速稍快、干脆利落"),
    ]
}

@MainActor
final class StylePresetStore: ObservableObject {
    @Published private(set) var presets: [StylePreset] = []

    private let storageKey = SonoraDefaultsKey.stylePresets
    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        SonoraDefaultsMigration.migrateIfNeeded(defaults: defaults)
        self.defaults = defaults
        load()
    }

    @discardableResult
    func add(name: String, instruction: String) -> StylePreset? {
        let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedInstruction = instruction.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedName.isEmpty, !trimmedInstruction.isEmpty else { return nil }
        let preset = StylePreset(name: trimmedName, instruction: trimmedInstruction)
        presets.append(preset)
        persist()
        return preset
    }

    func update(id: UUID, name: String, instruction: String) {
        guard let idx = presets.firstIndex(where: { $0.id == id }) else { return }
        let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedInstruction = instruction.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedName.isEmpty, !trimmedInstruction.isEmpty else { return }
        presets[idx].name = trimmedName
        presets[idx].instruction = trimmedInstruction
        persist()
    }

    func delete(id: UUID) {
        presets.removeAll(where: { $0.id == id })
        persist()
    }

    func moveUp(id: UUID) {
        guard let idx = presets.firstIndex(where: { $0.id == id }), idx > 0 else { return }
        presets.swapAt(idx, idx - 1)
        persist()
    }

    func resetToDefaults() {
        presets = StylePreset.defaults
        persist()
    }

    func replaceAll(_ newPresets: [StylePreset]) {
        presets = newPresets
        persist()
    }

    private func load() {
        guard let data = defaults.data(forKey: storageKey),
              let decoded = try? JSONDecoder().decode([StylePreset].self, from: data) else {
            presets = StylePreset.defaults
            return
        }
        presets = decoded
    }

    private func persist() {
        if let data = try? JSONEncoder().encode(presets) {
            defaults.set(data, forKey: storageKey)
        }
    }
}
