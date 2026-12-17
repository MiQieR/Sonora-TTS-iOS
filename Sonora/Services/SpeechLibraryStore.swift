import Foundation

@MainActor
final class SpeechLibraryStore: ObservableObject {
    @Published private(set) var items: [GeneratedSpeechItem] = []

    private let baseDirectory: URL
    private let audioDirectory: URL
    private let metadataURL: URL

    init(baseDirectory: URL? = nil) {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first!
        self.baseDirectory = baseDirectory ?? docs.appendingPathComponent("SpeechLibrary", isDirectory: true)
        self.audioDirectory = self.baseDirectory.appendingPathComponent("audio", isDirectory: true)
        self.metadataURL = self.baseDirectory.appendingPathComponent("metadata.json")

        try? FileManager.default.createDirectory(at: audioDirectory, withIntermediateDirectories: true)
        load()
    }

    func audioURL(for item: GeneratedSpeechItem) -> URL {
        audioDirectory.appendingPathComponent(item.audioFileName)
    }

    func audioExists(for item: GeneratedSpeechItem) -> Bool {
        FileManager.default.fileExists(atPath: audioURL(for: item).path)
    }

    @discardableResult
    func saveNewSpeech(
        id: UUID = UUID(),
        wavData: Data,
        originalText: String,
        model: GeminiTTSModel,
        voice: TTSVoice,
        languageDisplayName: String,
        styleInstruction: String?,
        durationSeconds: TimeInterval,
        usedKeyLabel: String,
        chunkCount: Int
    ) throws -> GeneratedSpeechItem {
        try saveNewSpeech(
            id: id,
            wavData: wavData,
            originalText: originalText,
            model: model,
            voiceName: voice.name,
            languageDisplayName: languageDisplayName,
            styleInstruction: styleInstruction,
            durationSeconds: durationSeconds,
            usedKeyLabel: usedKeyLabel,
            chunkCount: chunkCount
        )
    }

    @discardableResult
    func saveNewSpeech(
        id: UUID = UUID(),
        wavData: Data,
        originalText: String,
        model: GeminiTTSModel,
        voiceName: String,
        languageDisplayName: String,
        styleInstruction: String?,
        durationSeconds: TimeInterval,
        usedKeyLabel: String,
        chunkCount: Int
    ) throws -> GeneratedSpeechItem {
        let fileName = "\(id.uuidString).wav"
        let fileURL = audioDirectory.appendingPathComponent(fileName)
        try wavData.write(to: fileURL, options: .atomic)

        let trimmedStyle = styleInstruction?.trimmingCharacters(in: .whitespacesAndNewlines)
        let item = GeneratedSpeechItem(
            id: id,
            title: GeneratedSpeechItem.makeDefaultTitle(from: originalText),
            originalText: originalText,
            modelID: model.rawValue,
            modelName: model.displayName,
            voiceName: voiceName,
            languageName: languageDisplayName,
            styleInstruction: trimmedStyle?.isEmpty == false ? trimmedStyle : nil,
            audioFileName: fileName,
            durationSeconds: durationSeconds,
            fileSizeBytes: Int64(wavData.count),
            createdAt: Date(),
            isFavorite: false,
            usedKeyLabel: usedKeyLabel,
            chunkCount: chunkCount
        )

        let updated = [item] + items
        do {
            try writeMetadata(updated)
        } catch {
            try? FileManager.default.removeItem(at: fileURL)
            throw error
        }
        items = updated
        return item
    }

    func toggleFavorite(id: UUID) {
        guard let index = items.firstIndex(where: { $0.id == id }) else { return }
        items[index].isFavorite.toggle()
        persist()
    }

    func rename(id: UUID, newTitle: String) {
        guard let index = items.firstIndex(where: { $0.id == id }) else { return }
        let trimmed = newTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        items[index].title = trimmed
        persist()
    }

    func delete(id: UUID) {
        delete(ids: [id])
    }

    func delete(ids: Set<UUID>) {
        guard !ids.isEmpty else { return }
        for item in items where ids.contains(item.id) {
            try? FileManager.default.removeItem(at: audioURL(for: item))
        }
        items.removeAll(where: { ids.contains($0.id) })
        persist()
    }

    var totalStorageBytes: Int64 {
        items.reduce(Int64(0)) { $0 + $1.fileSizeBytes }
    }

    /// 从备份恢复语音库条目与音频文件；replaceExisting 为 true 时替换现有语音库，否则按 ID 去重合并
    func restoreBackupItems(
        _ incoming: [(item: GeneratedSpeechItem, sourceAudioURL: URL)],
        replaceExisting: Bool
    ) throws -> (imported: Int, skipped: Int) {
        let fm = FileManager.default
        let existingIDs = replaceExisting ? Set<UUID>() : Set(items.map(\.id))
        var seenIDs = existingIDs
        var restoredItems: [GeneratedSpeechItem] = []
        var writtenAudioURLs: [URL] = []
        var skipped = 0

        do {
            for entry in incoming {
                guard fm.fileExists(atPath: entry.sourceAudioURL.path) else {
                    skipped += 1
                    continue
                }
                guard seenIDs.insert(entry.item.id).inserted else {
                    skipped += 1
                    continue
                }

                let safeExt = entry.sourceAudioURL.pathExtension.isEmpty ? "wav" : entry.sourceAudioURL.pathExtension.lowercased()
                let fileName = "\(entry.item.id.uuidString).\(safeExt)"
                let targetURL = audioDirectory.appendingPathComponent(fileName)
                let stagedURL = audioDirectory.appendingPathComponent(".\(UUID().uuidString).tmp")

                try fm.copyItem(at: entry.sourceAudioURL, to: stagedURL)
                if fm.fileExists(atPath: targetURL.path) {
                    _ = try fm.replaceItemAt(targetURL, withItemAt: stagedURL)
                } else {
                    try fm.moveItem(at: stagedURL, to: targetURL)
                }
                writtenAudioURLs.append(targetURL)

                let fileSize = (try? fm.attributesOfItem(atPath: targetURL.path)[.size] as? NSNumber)?.int64Value ?? entry.item.fileSizeBytes
                let normalized = GeneratedSpeechItem(
                    id: entry.item.id,
                    title: entry.item.title,
                    originalText: entry.item.originalText,
                    modelID: entry.item.modelID,
                    modelName: entry.item.modelName,
                    voiceName: entry.item.voiceName,
                    languageName: entry.item.languageName,
                    styleInstruction: entry.item.styleInstruction,
                    audioFileName: fileName,
                    durationSeconds: entry.item.durationSeconds,
                    fileSizeBytes: fileSize,
                    createdAt: entry.item.createdAt,
                    isFavorite: entry.item.isFavorite,
                    usedKeyLabel: entry.item.usedKeyLabel,
                    chunkCount: entry.item.chunkCount
                )
                restoredItems.append(normalized)
            }

            let merged: [GeneratedSpeechItem]
            if replaceExisting {
                merged = restoredItems.sorted(by: { $0.createdAt > $1.createdAt })
            } else {
                merged = (items + restoredItems).sorted(by: { $0.createdAt > $1.createdAt })
            }

            let previousItems = items
            try writeMetadata(merged)
            items = merged

            if replaceExisting {
                let keptFiles = Set(merged.map(\.audioFileName))
                for old in previousItems where !keptFiles.contains(old.audioFileName) {
                    try? fm.removeItem(at: audioDirectory.appendingPathComponent(old.audioFileName))
                }
            }
        } catch {
            for url in writtenAudioURLs {
                try? fm.removeItem(at: url)
            }
            throw error
        }

        return (restoredItems.count, skipped)
    }

    private func load() {
        guard let data = try? Data(contentsOf: metadataURL) else { return }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        if let decoded = try? decoder.decode([GeneratedSpeechItem].self, from: data) {
            items = decoded.sorted(by: { $0.createdAt > $1.createdAt })
        }
    }

    private func persist() {
        try? writeMetadata(items)
    }

    private func writeMetadata(_ records: [GeneratedSpeechItem]) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        try encoder.encode(records).write(to: metadataURL, options: .atomic)
    }
}
