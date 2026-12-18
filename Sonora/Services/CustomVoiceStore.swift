import Foundation

/// 定制音色本地仓库：负责元数据持久化、离线试听 WAV 缓存、搜索与备份恢复
@MainActor
final class CustomVoiceStore: ObservableObject {
    /// Gemini Voices API 单项目有状态音色上限（设计 / 混音 / 复刻共享）
    static let projectQuotaLimit = 200

    @Published private(set) var voices: [CustomVoice] = []

    private let baseDirectory: URL
    private let samplesDirectory: URL
    private let metadataURL: URL

    init(baseDirectory: URL? = nil) {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first!
        self.baseDirectory = baseDirectory ?? docs.appendingPathComponent("CustomVoices", isDirectory: true)
        self.samplesDirectory = self.baseDirectory.appendingPathComponent("samples", isDirectory: true)
        self.metadataURL = self.baseDirectory.appendingPathComponent("metadata.json")

        try? FileManager.default.createDirectory(at: samplesDirectory, withIntermediateDirectories: true)
        load()
    }

    func sampleAudioURL(for voice: CustomVoice) -> URL? {
        guard let fileName = voice.sampleAudioFileName, !fileName.isEmpty else { return nil }
        return samplesDirectory.appendingPathComponent(fileName)
    }

    func hasSampleAudio(for voice: CustomVoice) -> Bool {
        guard let url = sampleAudioURL(for: voice) else { return false }
        return FileManager.default.fileExists(atPath: url.path)
    }

    func voice(withID id: UUID) -> CustomVoice? {
        voices.first(where: { $0.id == id })
    }

    func voice(withRemoteID remoteID: String) -> CustomVoice? {
        let cleaned = GeminiTTSClient.normalizedVoicePathID(remoteID)
        return voices.first(where: {
            GeminiTTSClient.normalizedVoicePathID($0.remoteVoiceID)
                .caseInsensitiveCompare(cleaned) == .orderedSame
        })
    }

    /// 根据 UserDefaults 存储标识解析对应的统一音色选择（找不到的定制音色自动回退到默认官方音色）
    func resolveSelection(fromStorageToken token: String?) -> VoiceSelection {
        guard let raw = token?.trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty else {
            return .prebuilt(.defaultVoice)
        }
        if raw.hasPrefix(VoiceSelection.customStoragePrefix) {
            let uuidString = String(raw.dropFirst(VoiceSelection.customStoragePrefix.count))
            if let uuid = UUID(uuidString: uuidString), let matched = voice(withID: uuid) {
                return .custom(matched)
            }
            return .prebuilt(.defaultVoice)
        }
        if let matchedRemote = voice(withRemoteID: raw) {
            return .custom(matchedRemote)
        }
        return .prebuilt(TTSVoice.voice(named: raw))
    }

    func filteredVoices(matching query: String) -> [CustomVoice] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !trimmed.isEmpty else { return voices }
        return voices.filter { voice in
            voice.displayName.lowercased().contains(trimmed)
                || voice.remoteVoiceID.lowercased().contains(trimmed)
                || (voice.prompt?.lowercased().contains(trimmed) ?? false)
                || (voice.baseVoiceDisplayName?.lowercased().contains(trimmed) ?? false)
                || (voice.baseVoiceID?.lowercased().contains(trimmed) ?? false)
                || voice.tags.contains(where: { $0.lowercased().contains(trimmed) })
                || voice.sourceKind.displayName.lowercased().contains(trimmed)
        }
    }

    @discardableResult
    func addVoice(
        id: UUID = UUID(),
        remoteVoiceID: String,
        displayName: String,
        sourceKind: CustomVoiceSourceKind,
        prompt: String? = nil,
        baseVoiceID: String? = nil,
        baseVoiceDisplayName: String? = nil,
        genderHint: String? = nil,
        languageCode: String? = nil,
        modelID: String = GeminiTTSModel.flash38.rawValue,
        sampleAudioData: Data? = nil,
        sampleScript: String? = nil,
        boundKeyID: UUID? = nil,
        boundKeyLabel: String? = nil,
        expireTime: Date? = nil,
        tags: [String] = [],
        customIconSymbol: String? = nil,
        customIconPaletteIndex: Int? = nil
    ) throws -> CustomVoice {
        let cleanedRemoteID = GeminiTTSClient.normalizedVoicePathID(remoteVoiceID)
        let cleanedName = displayName.trimmingCharacters(in: .whitespacesAndNewlines)
        let finalName = cleanedName.isEmpty ? cleanedRemoteID : cleanedName

        var sampleFileName: String?
        var writtenURL: URL?
        if let data = sampleAudioData, !data.isEmpty {
            let fileName = "\(id.uuidString).wav"
            let url = samplesDirectory.appendingPathComponent(fileName)
            try data.write(to: url, options: .atomic)
            sampleFileName = fileName
            writtenURL = url
        }

        let trimmedPrompt = prompt?.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedScript = sampleScript?.trimmingCharacters(in: .whitespacesAndNewlines)
        let record = CustomVoice(
            id: id,
            remoteVoiceID: cleanedRemoteID,
            displayName: finalName,
            sourceKind: sourceKind,
            prompt: trimmedPrompt?.isEmpty == false ? trimmedPrompt : nil,
            baseVoiceID: baseVoiceID?.trimmingCharacters(in: .whitespacesAndNewlines),
            baseVoiceDisplayName: baseVoiceDisplayName?.trimmingCharacters(in: .whitespacesAndNewlines),
            genderHint: genderHint?.trimmingCharacters(in: .whitespacesAndNewlines),
            languageCode: languageCode?.trimmingCharacters(in: .whitespacesAndNewlines),
            modelID: modelID,
            sampleAudioFileName: sampleFileName,
            sampleScript: trimmedScript?.isEmpty == false ? trimmedScript : nil,
            boundKeyID: boundKeyID,
            boundKeyLabel: boundKeyLabel,
            createdAt: Date(),
            lastUsedAt: nil,
            expireTime: expireTime,
            tags: tags,
            customIconSymbol: customIconSymbol,
            customIconPaletteIndex: customIconPaletteIndex
        )

        let updated = [record] + voices
        do {
            try writeMetadata(updated)
        } catch {
            if let writtenURL {
                try? FileManager.default.removeItem(at: writtenURL)
            }
            throw error
        }
        voices = updated
        return record
    }

    func updateSampleAudio(id: UUID, wavData: Data, sampleScript: String? = nil) throws {
        guard let index = voices.firstIndex(where: { $0.id == id }), !wavData.isEmpty else { return }
        let fileName = "\(id.uuidString).wav"
        let url = samplesDirectory.appendingPathComponent(fileName)
        try wavData.write(to: url, options: .atomic)

        var updated = voices
        updated[index].sampleAudioFileName = fileName
        if let script = sampleScript?.trimmingCharacters(in: .whitespacesAndNewlines), !script.isEmpty {
            updated[index].sampleScript = script
        }
        try writeMetadata(updated)
        voices = updated
    }

    func rename(id: UUID, newName: String) {
        guard let index = voices.firstIndex(where: { $0.id == id }) else { return }
        let trimmed = newName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        voices[index].displayName = trimmed
        persist()
    }

    func updateProfile(
        id: UUID,
        displayName: String,
        tags: [String],
        customIconSymbol: String?,
        customIconPaletteIndex: Int?
    ) {
        guard let index = voices.firstIndex(where: { $0.id == id }) else { return }
        let trimmed = displayName.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty {
            voices[index].displayName = trimmed
        }
        voices[index].tags = CustomVoiceTagPreset.sanitize(tags)
        voices[index].customIconSymbol = customIconSymbol
        voices[index].customIconPaletteIndex = customIconPaletteIndex
        persist()
    }

    func markUsed(id: UUID) {
        guard let index = voices.firstIndex(where: { $0.id == id }) else { return }
        voices[index].lastUsedAt = Date()
        persist()
    }

    func delete(id: UUID) {
        guard let target = voices.first(where: { $0.id == id }) else { return }
        if let url = sampleAudioURL(for: target) {
            try? FileManager.default.removeItem(at: url)
        }
        voices.removeAll(where: { $0.id == id })
        persist()
    }

    var totalSampleStorageBytes: Int64 {
        let fm = FileManager.default
        return voices.reduce(Int64(0)) { partial, voice in
            guard let url = sampleAudioURL(for: voice),
                  let size = (try? fm.attributesOfItem(atPath: url.path)[.size] as? NSNumber)?.int64Value else {
                return partial
            }
            return partial + size
        }
    }

    /// 从备份恢复定制音色与离线试听 WAV；replaceExisting 为 true 时替换现有列表，否则按 ID 与 remoteVoiceID 去重合并
    func restoreBackupVoices(
        _ incoming: [(voice: CustomVoice, sourceSampleURL: URL?)],
        replaceExisting: Bool
    ) throws -> (imported: Int, skipped: Int) {
        let fm = FileManager.default
        var seenIDs = replaceExisting ? Set<UUID>() : Set(voices.map(\.id))
        var seenRemoteIDs = replaceExisting ? Set<String>() : Set(voices.map { $0.remoteVoiceID.lowercased() })
        var restored: [CustomVoice] = []
        var writtenURLs: [URL] = []
        var skipped = 0

        do {
            for entry in incoming {
                let normalizedRemote = GeminiTTSClient.normalizedVoicePathID(entry.voice.remoteVoiceID)
                guard !normalizedRemote.isEmpty,
                      seenIDs.insert(entry.voice.id).inserted,
                      seenRemoteIDs.insert(normalizedRemote.lowercased()).inserted else {
                    skipped += 1
                    continue
                }

                var sampleFileName: String?
                if let sourceURL = entry.sourceSampleURL, fm.fileExists(atPath: sourceURL.path) {
                    let ext = sourceURL.pathExtension.isEmpty ? "wav" : sourceURL.pathExtension.lowercased()
                    let fileName = "\(entry.voice.id.uuidString).\(ext)"
                    let targetURL = samplesDirectory.appendingPathComponent(fileName)
                    let stagedURL = samplesDirectory.appendingPathComponent(".\(UUID().uuidString).tmp")
                    try fm.copyItem(at: sourceURL, to: stagedURL)
                    if fm.fileExists(atPath: targetURL.path) {
                        _ = try fm.replaceItemAt(targetURL, withItemAt: stagedURL)
                    } else {
                        try fm.moveItem(at: stagedURL, to: targetURL)
                    }
                    writtenURLs.append(targetURL)
                    sampleFileName = fileName
                }

                let normalized = CustomVoice(
                    id: entry.voice.id,
                    remoteVoiceID: normalizedRemote,
                    displayName: entry.voice.displayName,
                    sourceKind: entry.voice.sourceKind,
                    prompt: entry.voice.prompt,
                    baseVoiceID: entry.voice.baseVoiceID,
                    baseVoiceDisplayName: entry.voice.baseVoiceDisplayName,
                    genderHint: entry.voice.genderHint,
                    languageCode: entry.voice.languageCode,
                    modelID: entry.voice.modelID,
                    sampleAudioFileName: sampleFileName,
                    sampleScript: entry.voice.sampleScript,
                    boundKeyID: entry.voice.boundKeyID,
                    boundKeyLabel: entry.voice.boundKeyLabel,
                    createdAt: entry.voice.createdAt,
                    lastUsedAt: entry.voice.lastUsedAt,
                    expireTime: entry.voice.expireTime,
                    tags: entry.voice.tags,
                    customIconSymbol: entry.voice.customIconSymbol,
                    customIconPaletteIndex: entry.voice.customIconPaletteIndex
                )
                restored.append(normalized)
            }

            let merged: [CustomVoice]
            if replaceExisting {
                merged = restored.sorted(by: { $0.createdAt > $1.createdAt })
            } else {
                merged = (voices + restored).sorted(by: { $0.createdAt > $1.createdAt })
            }

            let previous = voices
            try writeMetadata(merged)
            voices = merged

            if replaceExisting {
                let keptFiles = Set(merged.compactMap(\.sampleAudioFileName))
                for old in previous {
                    if let file = old.sampleAudioFileName, !keptFiles.contains(file) {
                        try? fm.removeItem(at: samplesDirectory.appendingPathComponent(file))
                    }
                }
            }
        } catch {
            for url in writtenURLs {
                try? fm.removeItem(at: url)
            }
            throw error
        }

        return (restored.count, skipped)
    }

    private func load() {
        guard let data = try? Data(contentsOf: metadataURL) else { return }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        if let decoded = try? decoder.decode([CustomVoice].self, from: data) {
            voices = decoded.sorted(by: { $0.createdAt > $1.createdAt })
        }
    }

    private func persist() {
        try? writeMetadata(voices)
    }

    private func writeMetadata(_ records: [CustomVoice]) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        try encoder.encode(records).write(to: metadataURL, options: .atomic)
    }
}
