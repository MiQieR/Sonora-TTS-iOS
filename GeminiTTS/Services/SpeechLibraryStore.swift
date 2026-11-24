import Foundation

@MainActor
final class SpeechLibraryStore: ObservableObject {
    @Published private(set) var items: [GeneratedSpeechItem] = []

    private let baseDirectory: URL
    private let audioDirectory: URL
    private let metadataURL: URL

    init() {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first!
        self.baseDirectory = docs.appendingPathComponent("SpeechLibrary", isDirectory: true)
        self.audioDirectory = baseDirectory.appendingPathComponent("audio", isDirectory: true)
        self.metadataURL = baseDirectory.appendingPathComponent("metadata.json")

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
        let id = UUID()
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
            voiceName: voice.name,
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

        items.insert(item, at: 0)
        persist()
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

    private func load() {
        guard let data = try? Data(contentsOf: metadataURL) else { return }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        if let decoded = try? decoder.decode([GeneratedSpeechItem].self, from: data) {
            items = decoded.sorted(by: { $0.createdAt > $1.createdAt })
        }
    }

    private func persist() {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        if let data = try? encoder.encode(items) {
            try? data.write(to: metadataURL, options: .atomic)
        }
    }
}
