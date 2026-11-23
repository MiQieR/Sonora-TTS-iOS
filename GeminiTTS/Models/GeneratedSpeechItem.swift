import Foundation

struct GeneratedSpeechItem: Identifiable, Codable, Hashable {
    let id: UUID
    var title: String
    let originalText: String
    let modelID: String
    let modelName: String
    let voiceName: String
    let languageName: String
    let styleInstruction: String?
    let audioFileName: String
    let durationSeconds: TimeInterval
    let fileSizeBytes: Int64
    let createdAt: Date
    var isFavorite: Bool
    let usedKeyLabel: String
    let chunkCount: Int

    var formattedDuration: String {
        Self.formatTime(durationSeconds)
    }

    var formattedFileSize: String {
        ByteCountFormatter.string(fromByteCount: fileSizeBytes, countStyle: .file)
    }

    var previewExcerpt: String {
        let collapsed = originalText
            .replacingOccurrences(of: "\n", with: " ")
            .replacingOccurrences(of: "  ", with: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        if collapsed.count <= 68 {
            return collapsed
        }
        return String(collapsed.prefix(68)) + "…"
    }

    static func makeDefaultTitle(from text: String) -> String {
        let cleaned = text
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .components(separatedBy: .newlines)
            .first(where: { !$0.trimmingCharacters(in: .whitespaces).isEmpty }) ?? "未命名语音"
        if cleaned.count <= 22 {
            return cleaned
        }
        return String(cleaned.prefix(22)) + "…"
    }

    static func formatTime(_ seconds: TimeInterval) -> String {
        guard seconds.isFinite && seconds >= 0 else { return "00:00" }
        let total = Int(seconds.rounded(.down))
        let mins = total / 60
        let secs = total % 60
        return String(format: "%02d:%02d", mins, secs)
    }
}
