import AVFoundation
import Foundation

struct DecodedPCM {
    let pcmData: Data
    let sampleRate: Int
    let channels: Int
    let bitsPerSample: Int

    var durationSeconds: TimeInterval {
        let bytesPerSample = max(1, bitsPerSample / 8)
        let bytesPerSecond = Double(sampleRate * channels * bytesPerSample)
        guard bytesPerSecond > 0 else { return 0 }
        return Double(pcmData.count) / bytesPerSecond
    }
}

enum AudioCodec {
    static let defaultSampleRate = 24_000
    static let defaultChannels = 1
    static let defaultBitsPerSample = 16

    /// 从 API 返回的数据与 mimeType 中提取标准 PCM（自动识别带 RIFF 头的 WAV 或无头 Raw PCM）
    static func extractPCM(from rawData: Data, mimeType: String?) -> DecodedPCM {
        if isRIFFWAV(rawData), let parsed = parseWAV(rawData) {
            return parsed
        }
        let rate = parseSampleRate(from: mimeType) ?? defaultSampleRate
        return DecodedPCM(
            pcmData: rawData,
            sampleRate: rate,
            channels: defaultChannels,
            bitsPerSample: defaultBitsPerSample
        )
    }

    /// 合并多段 PCM 并在段间加入平滑静音间隔，封装为标准 RIFF WAV
    static func mergeAndEncodeWAV(segments: [DecodedPCM], gapMilliseconds: Int = 180) -> (wavData: Data, duration: TimeInterval) {
        guard let first = segments.first else {
            return (Data(), 0)
        }
        let sampleRate = first.sampleRate
        let channels = first.channels
        let bitsPerSample = first.bitsPerSample
        let bytesPerFrame = channels * (bitsPerSample / 8)
        let gapBytesCount = (sampleRate * gapMilliseconds / 1000) * bytesPerFrame
        let silenceGap = Data(count: max(0, gapBytesCount))

        var combinedPCM = Data()
        for (index, segment) in segments.enumerated() {
            combinedPCM.append(segment.pcmData)
            if index < segments.count - 1 && !silenceGap.isEmpty {
                combinedPCM.append(silenceGap)
            }
        }

        let wavData = encodeWAV(
            pcmData: combinedPCM,
            sampleRate: sampleRate,
            channels: channels,
            bitsPerSample: bitsPerSample
        )
        let duration = Double(combinedPCM.count) / Double(max(1, sampleRate * bytesPerFrame))
        return (wavData, duration)
    }

    /// 将原始 16-bit Little-Endian PCM 封装为标准 44 字节 RIFF/WAVE 文件
    static func encodeWAV(
        pcmData: Data,
        sampleRate: Int = defaultSampleRate,
        channels: Int = defaultChannels,
        bitsPerSample: Int = defaultBitsPerSample
    ) -> Data {
        let byteRate = sampleRate * channels * (bitsPerSample / 8)
        let blockAlign = channels * (bitsPerSample / 8)
        let dataSize = UInt32(min(pcmData.count, Int(UInt32.max) - 44))
        let chunkSize = UInt32(36) + dataSize

        var header = Data(capacity: 44 + pcmData.count)
        header.append(contentsOf: [0x52, 0x49, 0x46, 0x46]) // "RIFF"
        header.appendLittleEndian(chunkSize)
        header.append(contentsOf: [0x57, 0x41, 0x56, 0x45]) // "WAVE"
        header.append(contentsOf: [0x66, 0x6D, 0x74, 0x20]) // "fmt "
        header.appendLittleEndian(UInt32(16))               // Subchunk1Size (PCM)
        header.appendLittleEndian(UInt16(1))                // AudioFormat (1 = PCM)
        header.appendLittleEndian(UInt16(channels))
        header.appendLittleEndian(UInt32(sampleRate))
        header.appendLittleEndian(UInt32(byteRate))
        header.appendLittleEndian(UInt16(blockAlign))
        header.appendLittleEndian(UInt16(bitsPerSample))
        header.append(contentsOf: [0x64, 0x61, 0x74, 0x61]) // "data"
        header.appendLittleEndian(dataSize)
        header.append(pcmData)
        return header
    }

    static func isRIFFWAV(_ data: Data) -> Bool {
        guard data.count >= 12 else { return false }
        let riff = data.prefix(4)
        let wave = data.subdata(in: 8..<12)
        return riff == Data("RIFF".utf8) && wave == Data("WAVE".utf8)
    }

    /// 健壮解析任意标准 WAV 的 fmt 与 data chunk（兼容含 LIST/JUNK 等扩展块的 WAV）
    static func parseWAV(_ data: Data) -> DecodedPCM? {
        guard isRIFFWAV(data) else { return nil }
        var offset = 12
        var sampleRate = defaultSampleRate
        var channels = defaultChannels
        var bitsPerSample = defaultBitsPerSample
        var pcmPayload: Data?

        while offset + 8 <= data.count {
            let chunkID = String(data: data.subdata(in: offset..<(offset + 4)), encoding: .ascii) ?? ""
            let chunkSize = Int(data.readLittleEndianUInt32(at: offset + 4))
            let payloadStart = offset + 8
            let payloadEnd = min(data.count, payloadStart + chunkSize)

            if chunkID == "fmt ", payloadEnd - payloadStart >= 16 {
                channels = Int(data.readLittleEndianUInt16(at: payloadStart + 2))
                sampleRate = Int(data.readLittleEndianUInt32(at: payloadStart + 4))
                bitsPerSample = Int(data.readLittleEndianUInt16(at: payloadStart + 14))
            } else if chunkID == "data" {
                pcmPayload = data.subdata(in: payloadStart..<payloadEnd)
                break
            }

            // RIFF chunks are word-aligned (even byte boundary)
            let advance = chunkSize + (chunkSize % 2)
            offset = payloadStart + advance
        }

        guard let pcm = pcmPayload, !pcm.isEmpty else { return nil }
        return DecodedPCM(
            pcmData: pcm,
            sampleRate: sampleRate > 0 ? sampleRate : defaultSampleRate,
            channels: channels > 0 ? channels : defaultChannels,
            bitsPerSample: bitsPerSample > 0 ? bitsPerSample : defaultBitsPerSample
        )
    }

    static func parseSampleRate(from mimeType: String?) -> Int? {
        guard let mimeType else { return nil }
        let parts = mimeType.split(separator: ";")
        for part in parts {
            let kv = part.trimmingCharacters(in: .whitespaces).split(separator: "=")
            if kv.count == 2, kv[0].lowercased() == "rate", let rate = Int(kv[1]) {
                return rate
            }
        }
        return nil
    }

    /// 将本地 WAV 转码为轻量化 M4A (AAC)，便于快速分享与下载
    static func exportM4A(from wavURL: URL, outputFileName: String, directory: URL? = nil) async throws -> URL {
        let targetDir = directory ?? FileManager.default.temporaryDirectory
        let safeName = sanitizeFilename(outputFileName)
        let destinationURL = targetDir.appendingPathComponent("\(safeName).m4a")
        if FileManager.default.fileExists(atPath: destinationURL.path) {
            try? FileManager.default.removeItem(at: destinationURL)
        }

        let asset = AVURLAsset(url: wavURL)
        guard let session = AVAssetExportSession(asset: asset, presetName: AVAssetExportPresetAppleM4A) else {
            throw NSError(domain: "AudioCodec", code: 2, userInfo: [NSLocalizedDescriptionKey: "当前设备不支持 M4A 转码"])
        }
        session.outputURL = destinationURL
        session.outputFileType = .m4a

        await withCheckedContinuation { continuation in
            session.exportAsynchronously {
                continuation.resume()
            }
        }

        guard session.status == .completed else {
            throw session.error ?? NSError(domain: "AudioCodec", code: 3, userInfo: [NSLocalizedDescriptionKey: "导出 M4A 失败"])
        }
        return destinationURL
    }

    static func prepareExportCopy(from wavURL: URL, title: String, format: ExportAudioFormat, directory: URL? = nil) async throws -> URL {
        let targetDir = directory ?? FileManager.default.temporaryDirectory
        let safeName = sanitizeFilename(title)
        switch format {
        case .wav:
            let dest = targetDir.appendingPathComponent("\(safeName).wav")
            if FileManager.default.fileExists(atPath: dest.path) {
                try? FileManager.default.removeItem(at: dest)
            }
            try FileManager.default.copyItem(at: wavURL, to: dest)
            return dest
        case .m4a:
            return try await exportM4A(from: wavURL, outputFileName: safeName, directory: targetDir)
        }
    }

    /// 批量导出多条语音文件：自动分配独立导出目录并对同名文件追加序号防覆盖
    static func prepareBatchExportCopies(
        entries: [(wavURL: URL, title: String)],
        format: ExportAudioFormat
    ) async throws -> [URL] {
        let batchDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("GeminiTTS_Export_\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: batchDir, withIntermediateDirectories: true)

        var usedNames: [String: Int] = [:]
        var results: [URL] = []

        for entry in entries {
            let base = sanitizeFilename(entry.title)
            let count = (usedNames[base] ?? 0) + 1
            usedNames[base] = count
            let uniqueTitle = count == 1 ? base : "\(base)_\(count)"
            let url = try await prepareExportCopy(
                from: entry.wavURL,
                title: uniqueTitle,
                format: format,
                directory: batchDir
            )
            results.append(url)
        }
        return results
    }

    static func sanitizeFilename(_ raw: String) -> String {
        let invalid = CharacterSet(charactersIn: "/\\?%*|\"<>:")
        let cleaned = raw
            .components(separatedBy: invalid)
            .joined(separator: "_")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmed = String(cleaned.prefix(40))
        return trimmed.isEmpty ? "GeminiTTS_\(Int(Date().timeIntervalSince1970))" : trimmed
    }
}

/// 智能中英文长文本分句器：保证几百到数千字均能稳定生成且不断句在词中
enum TextChunker {
    private static let strongDelimiters: Set<Character> = ["。", "！", "？", "!", "?", "\n"]
    private static let softDelimiters: Set<Character> = ["；", ";", "，", ",", "、", " "]

    static func split(_ text: String, maxCharacters: Int) -> [String] {
        let normalized = text
            .replacingOccurrences(of: "\r\n", with: "\n")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !normalized.isEmpty else { return [] }
        guard normalized.count > maxCharacters else { return [normalized] }

        // 先按段落分组，再对超长段落按句末标点切分
        let paragraphs = normalized
            .components(separatedBy: "\n")
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }

        var result: [String] = []
        var buffer = ""

        for paragraph in paragraphs {
            let candidate = buffer.isEmpty ? paragraph : "\(buffer)\n\(paragraph)"
            if candidate.count <= maxCharacters {
                buffer = candidate
                continue
            }

            if !buffer.isEmpty {
                result.append(buffer)
                buffer = ""
            }

            if paragraph.count <= maxCharacters {
                buffer = paragraph
            } else {
                let sentences = splitLongParagraph(paragraph, maxCharacters: maxCharacters)
                for sentence in sentences {
                    if buffer.isEmpty {
                        buffer = sentence
                    } else if buffer.count + sentence.count <= maxCharacters {
                        buffer += sentence
                    } else {
                        result.append(buffer)
                        buffer = sentence
                    }
                }
            }
        }

        if !buffer.isEmpty {
            result.append(buffer)
        }
        return result
    }

    private static func splitLongParagraph(_ text: String, maxCharacters: Int) -> [String] {
        var chunks: [String] = []
        var current = ""

        for char in text {
            current.append(char)
            if current.count >= maxCharacters {
                // 回溯寻找最近的句末或逗号分隔符，尽量不切断词语
                if let splitIndex = findBestBreakIndex(in: current, preferStrong: true)
                    ?? findBestBreakIndex(in: current, preferStrong: false) {
                    let head = String(current[...splitIndex]).trimmingCharacters(in: .whitespaces)
                    let tailStart = current.index(after: splitIndex)
                    let tail = String(current[tailStart...]).trimmingCharacters(in: .whitespaces)
                    if !head.isEmpty {
                        chunks.append(head)
                    }
                    current = tail
                } else {
                    chunks.append(current)
                    current = ""
                }
            }
        }

        let remaining = current.trimmingCharacters(in: .whitespacesAndNewlines)
        if !remaining.isEmpty {
            chunks.append(remaining)
        }
        return chunks
    }

    private static func findBestBreakIndex(in text: String, preferStrong: Bool) -> String.Index? {
        let delimiters = preferStrong ? strongDelimiters : softDelimiters
        let minOffset = max(1, text.count / 3)
        var currentOffset = text.count - 1
        var idx = text.index(before: text.endIndex)

        while currentOffset >= minOffset {
            if delimiters.contains(text[idx]) {
                return idx
            }
            if idx == text.startIndex { break }
            idx = text.index(before: idx)
            currentOffset -= 1
        }
        return nil
    }
}

private extension Data {
    mutating func appendLittleEndian<T: FixedWidthInteger>(_ value: T) {
        var le = value.littleEndian
        Swift.withUnsafeBytes(of: &le) { bytes in
            append(bytes.bindMemory(to: UInt8.self))
        }
    }

    func readLittleEndianUInt16(at offset: Int) -> UInt16 {
        let b0 = UInt16(self[offset])
        let b1 = UInt16(self[offset + 1]) << 8
        return b0 | b1
    }

    func readLittleEndianUInt32(at offset: Int) -> UInt32 {
        let b0 = UInt32(self[offset])
        let b1 = UInt32(self[offset + 1]) << 8
        let b2 = UInt32(self[offset + 2]) << 16
        let b3 = UInt32(self[offset + 3]) << 24
        return b0 | b1 | b2 | b3
    }
}
