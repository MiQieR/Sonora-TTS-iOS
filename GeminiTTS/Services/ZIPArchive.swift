import Foundation
import zlib

enum ZIPArchiveError: LocalizedError, Equatable {
    case invalidArchive
    case unsupportedCompressionMethod(UInt16)
    case corruptedData(String)
    case unsafeEntryPath(String)
    case compressionFailed(Int32)
    case decompressionFailed(Int32)
    case archiveTooLarge

    var errorDescription: String? {
        switch self {
        case .invalidArchive:
            return "备份文件无效或已损坏，不是标准的 ZIP 归档。"
        case .unsupportedCompressionMethod(let method):
            return "暂不支持该 ZIP 压缩方式（方法 \(method)）。"
        case .corruptedData(let entry):
            return "备份文件校验失败：\(entry)"
        case .unsafeEntryPath(let path):
            return "备份文件包含不安全路径：\(path)"
        case .compressionFailed(let code):
            return "压缩备份文件失败（错误码 \(code)）。"
        case .decompressionFailed(let code):
            return "解压备份文件失败（错误码 \(code)）。"
        case .archiveTooLarge:
            return "备份文件超出标准 ZIP 容量限制。"
        }
    }
}

/// 零第三方依赖的标准 ZIP 归档读写工具（支持 UTF-8 文件名、STORE / DEFLATE 压缩与 CRC-32 校验）
enum ZIPArchive {
    private static let localFileHeaderSignature: UInt32 = 0x04034B50
    private static let centralDirectorySignature: UInt32 = 0x02014B50
    private static let endOfCentralDirectorySignature: UInt32 = 0x06054B50
    private static let utf8Flag: UInt16 = 0x0800
    private static let dataDescriptorFlag: UInt16 = 0x0008
    private static let methodStore: UInt16 = 0
    private static let methodDeflate: UInt16 = 8

    /// 将目录内的所有文件打包为标准 ZIP 文件（根目录即 sourceDirectory 的直接子内容）
    static func createArchive(from sourceDirectory: URL, to destinationURL: URL) throws {
        let fm = FileManager.default
        let standardizedRoot = sourceDirectory.standardizedFileURL.resolvingSymlinksInPath()
        guard let enumerator = fm.enumerator(
            at: standardizedRoot,
            includingPropertiesForKeys: [.isRegularFileKey, .isDirectoryKey, .contentModificationDateKey],
            options: [.skipsHiddenFiles]
        ) else {
            throw ZIPArchiveError.invalidArchive
        }

        var fileURLs: [URL] = []
        for case let fileURL as URL in enumerator {
            let values = try fileURL.resourceValues(forKeys: [.isRegularFileKey])
            if values.isRegularFile == true {
                fileURLs.append(fileURL)
            }
        }
        fileURLs.sort { $0.path < $1.path }

        if fm.fileExists(atPath: destinationURL.path) {
            try fm.removeItem(at: destinationURL)
        }
        try fm.createDirectory(at: destinationURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        fm.createFile(atPath: destinationURL.path, contents: nil)

        let handle = try FileHandle(forWritingTo: destinationURL)
        defer { try? handle.close() }

        struct CentralRecord {
            let pathData: Data
            let compressionMethod: UInt16
            let dosTime: UInt16
            let dosDate: UInt16
            let crc32Value: UInt32
            let compressedSize: UInt32
            let uncompressedSize: UInt32
            let localHeaderOffset: UInt32
        }

        var records: [CentralRecord] = []
        var currentOffset: UInt64 = 0
        let rootPrefix = standardizedRoot.path.hasSuffix("/") ? standardizedRoot.path : standardizedRoot.path + "/"

        for fileURL in fileURLs {
            let resolvedFile = fileURL.standardizedFileURL.resolvingSymlinksInPath()
            guard resolvedFile.path.hasPrefix(rootPrefix) else { continue }
            let relativePath = String(resolvedFile.path.dropFirst(rootPrefix.count))
            guard !relativePath.isEmpty else { continue }

            let rawData = try Data(contentsOf: resolvedFile, options: [.mappedIfSafe])
            guard rawData.count <= Int(UInt32.max), currentOffset <= UInt64(UInt32.max) else {
                throw ZIPArchiveError.archiveTooLarge
            }

            let crc = computeCRC32(rawData)
            let shouldCompress = shouldDeflate(relativePath: relativePath, rawSize: rawData.count)
            let method: UInt16
            let payload: Data
            if shouldCompress {
                let deflated = try deflate(rawData, level: relativePath.hasSuffix(".json") ? Z_DEFAULT_COMPRESSION : Z_BEST_SPEED)
                if deflated.count < rawData.count {
                    method = methodDeflate
                    payload = deflated
                } else {
                    method = methodStore
                    payload = rawData
                }
            } else {
                method = methodStore
                payload = rawData
            }

            guard payload.count <= Int(UInt32.max) else {
                throw ZIPArchiveError.archiveTooLarge
            }

            let modDate = (try? resolvedFile.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? Date()
            let (dosTime, dosDate) = dosDateTime(from: modDate)
            let pathData = Data(relativePath.utf8)

            var localHeader = Data(capacity: 30 + pathData.count)
            localHeader.appendLittleEndian(localFileHeaderSignature)
            localHeader.appendLittleEndian(UInt16(20)) // version needed: 2.0
            localHeader.appendLittleEndian(utf8Flag)
            localHeader.appendLittleEndian(method)
            localHeader.appendLittleEndian(dosTime)
            localHeader.appendLittleEndian(dosDate)
            localHeader.appendLittleEndian(crc)
            localHeader.appendLittleEndian(UInt32(payload.count))
            localHeader.appendLittleEndian(UInt32(rawData.count))
            localHeader.appendLittleEndian(UInt16(pathData.count))
            localHeader.appendLittleEndian(UInt16(0)) // extra field length
            localHeader.append(pathData)

            try handle.write(contentsOf: localHeader)
            if !payload.isEmpty {
                try handle.write(contentsOf: payload)
            }

            records.append(
                CentralRecord(
                    pathData: pathData,
                    compressionMethod: method,
                    dosTime: dosTime,
                    dosDate: dosDate,
                    crc32Value: crc,
                    compressedSize: UInt32(payload.count),
                    uncompressedSize: UInt32(rawData.count),
                    localHeaderOffset: UInt32(currentOffset)
                )
            )
            currentOffset += UInt64(localHeader.count + payload.count)
        }

        guard currentOffset <= UInt64(UInt32.max), records.count <= Int(UInt16.max) else {
            throw ZIPArchiveError.archiveTooLarge
        }

        let centralDirectoryOffset = UInt32(currentOffset)
        var centralDirectory = Data()
        for record in records {
            centralDirectory.appendLittleEndian(centralDirectorySignature)
            centralDirectory.appendLittleEndian(UInt16(20)) // version made by
            centralDirectory.appendLittleEndian(UInt16(20)) // version needed
            centralDirectory.appendLittleEndian(utf8Flag)
            centralDirectory.appendLittleEndian(record.compressionMethod)
            centralDirectory.appendLittleEndian(record.dosTime)
            centralDirectory.appendLittleEndian(record.dosDate)
            centralDirectory.appendLittleEndian(record.crc32Value)
            centralDirectory.appendLittleEndian(record.compressedSize)
            centralDirectory.appendLittleEndian(record.uncompressedSize)
            centralDirectory.appendLittleEndian(UInt16(record.pathData.count))
            centralDirectory.appendLittleEndian(UInt16(0)) // extra length
            centralDirectory.appendLittleEndian(UInt16(0)) // comment length
            centralDirectory.appendLittleEndian(UInt16(0)) // disk number start
            centralDirectory.appendLittleEndian(UInt16(0)) // internal file attributes
            centralDirectory.appendLittleEndian(UInt32(0)) // external file attributes
            centralDirectory.appendLittleEndian(record.localHeaderOffset)
            centralDirectory.append(record.pathData)
        }

        guard centralDirectory.count <= Int(UInt32.max) else {
            throw ZIPArchiveError.archiveTooLarge
        }
        if !centralDirectory.isEmpty {
            try handle.write(contentsOf: centralDirectory)
        }

        var eocd = Data(capacity: 22)
        eocd.appendLittleEndian(endOfCentralDirectorySignature)
        eocd.appendLittleEndian(UInt16(0)) // disk number
        eocd.appendLittleEndian(UInt16(0)) // start disk
        eocd.appendLittleEndian(UInt16(records.count))
        eocd.appendLittleEndian(UInt16(records.count))
        eocd.appendLittleEndian(UInt32(centralDirectory.count))
        eocd.appendLittleEndian(centralDirectoryOffset)
        eocd.appendLittleEndian(UInt16(0)) // comment length
        try handle.write(contentsOf: eocd)
    }

    /// 解压标准 ZIP 文件到目标目录，校验 CRC-32 并拦截路径穿越
    static func extractArchive(at archiveURL: URL, to destinationDirectory: URL) throws {
        let data = try Data(contentsOf: archiveURL, options: [.mappedIfSafe])
        guard data.count >= 22 else { throw ZIPArchiveError.invalidArchive }

        guard let eocdOffset = findEndOfCentralDirectory(in: data) else {
            throw ZIPArchiveError.invalidArchive
        }

        let entryCount = Int(data.readLittleEndianUInt16(at: eocdOffset + 10))
        let centralDirSize = Int(data.readLittleEndianUInt32(at: eocdOffset + 12))
        let centralDirOffset = Int(data.readLittleEndianUInt32(at: eocdOffset + 16))
        guard centralDirOffset >= 0,
              centralDirSize >= 0,
              centralDirOffset + centralDirSize <= data.count else {
            throw ZIPArchiveError.invalidArchive
        }

        let fm = FileManager.default
        let standardizedDest = destinationDirectory.standardizedFileURL
        try fm.createDirectory(at: standardizedDest, withIntermediateDirectories: true)

        var cursor = centralDirOffset
        let centralDirEnd = centralDirOffset + centralDirSize

        for _ in 0..<entryCount {
            guard cursor + 46 <= centralDirEnd,
                  data.readLittleEndianUInt32(at: cursor) == centralDirectorySignature else {
                throw ZIPArchiveError.invalidArchive
            }

            let flags = data.readLittleEndianUInt16(at: cursor + 8)
            let method = data.readLittleEndianUInt16(at: cursor + 10)
            let expectedCRC = data.readLittleEndianUInt32(at: cursor + 16)
            let compressedSize = Int(data.readLittleEndianUInt32(at: cursor + 20))
            let uncompressedSize = Int(data.readLittleEndianUInt32(at: cursor + 24))
            let nameLength = Int(data.readLittleEndianUInt16(at: cursor + 28))
            let extraLength = Int(data.readLittleEndianUInt16(at: cursor + 30))
            let commentLength = Int(data.readLittleEndianUInt16(at: cursor + 32))
            let localHeaderOffset = Int(data.readLittleEndianUInt32(at: cursor + 42))

            let nameStart = cursor + 46
            let nextRecord = nameStart + nameLength + extraLength + commentLength
            guard nextRecord <= centralDirEnd else {
                throw ZIPArchiveError.invalidArchive
            }

            let nameData = data.subdata(in: nameStart..<(nameStart + nameLength))
            guard let rawEntryPath = String(data: nameData, encoding: .utf8) ?? String(data: nameData, encoding: .isoLatin1) else {
                throw ZIPArchiveError.invalidArchive
            }
            cursor = nextRecord

            // 忽略 macOS Finder 打包时生成的元数据目录
            if rawEntryPath.hasPrefix("__MACOSX/") || rawEntryPath == "__MACOSX" {
                continue
            }

            let normalizedPath = try sanitizeEntryPath(rawEntryPath)
            let isDirectory = rawEntryPath.hasSuffix("/")
            let targetURL = standardizedDest.appendingPathComponent(normalizedPath, isDirectory: isDirectory).standardizedFileURL
            guard isInside(url: targetURL, root: standardizedDest) else {
                throw ZIPArchiveError.unsafeEntryPath(rawEntryPath)
            }

            if isDirectory {
                try fm.createDirectory(at: targetURL, withIntermediateDirectories: true)
                continue
            }

            guard localHeaderOffset >= 0,
                  localHeaderOffset + 30 <= data.count,
                  data.readLittleEndianUInt32(at: localHeaderOffset) == localFileHeaderSignature else {
                throw ZIPArchiveError.invalidArchive
            }

            let localNameLen = Int(data.readLittleEndianUInt16(at: localHeaderOffset + 26))
            let localExtraLen = Int(data.readLittleEndianUInt16(at: localHeaderOffset + 28))
            let payloadStart = localHeaderOffset + 30 + localNameLen + localExtraLen
            let payloadEnd = payloadStart + compressedSize
            guard payloadStart >= 0, payloadEnd <= data.count else {
                throw ZIPArchiveError.invalidArchive
            }

            // 即使本地头带 data descriptor bit，中央目录中的 compressedSize/uncompressedSize/CRC 始终有效
            _ = flags & dataDescriptorFlag

            let compressedPayload = data.subdata(in: payloadStart..<payloadEnd)
            let extracted: Data
            switch method {
            case methodStore:
                extracted = compressedPayload
            case methodDeflate:
                extracted = try inflate(compressedPayload, expectedSize: uncompressedSize)
            default:
                throw ZIPArchiveError.unsupportedCompressionMethod(method)
            }

            guard extracted.count == uncompressedSize, computeCRC32(extracted) == expectedCRC else {
                throw ZIPArchiveError.corruptedData(normalizedPath)
            }

            try fm.createDirectory(at: targetURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            try extracted.write(to: targetURL, options: .atomic)
        }
    }

    // MARK: - Helpers

    private static func shouldDeflate(relativePath: String, rawSize: Int) -> Bool {
        guard rawSize > 64 else { return false }
        let lower = relativePath.lowercased()
        let alreadyCompressedExtensions = [".m4a", ".mp3", ".aac", ".ogg", ".zip", ".png", ".jpg", ".jpeg", ".webp"]
        return !alreadyCompressedExtensions.contains { lower.hasSuffix($0) }
    }

    private static func sanitizeEntryPath(_ rawPath: String) throws -> String {
        let trimmed = rawPath.hasSuffix("/") ? String(rawPath.dropLast()) : rawPath
        guard !trimmed.isEmpty,
              !trimmed.hasPrefix("/"),
              !trimmed.hasPrefix("\\"),
              !trimmed.contains("\0") else {
            throw ZIPArchiveError.unsafeEntryPath(rawPath)
        }
        let components = trimmed.split(separator: "/", omittingEmptySubsequences: false)
        for comp in components {
            if comp.isEmpty || comp == "." || comp == ".." || comp.contains("\\") {
                throw ZIPArchiveError.unsafeEntryPath(rawPath)
            }
        }
        return components.joined(separator: "/")
    }

    private static func isInside(url: URL, root: URL) -> Bool {
        let rootPath = root.standardizedFileURL.path
        let targetPath = url.standardizedFileURL.path
        if targetPath == rootPath { return true }
        let prefix = rootPath.hasSuffix("/") ? rootPath : rootPath + "/"
        return targetPath.hasPrefix(prefix)
    }

    private static func findEndOfCentralDirectory(in data: Data) -> Int? {
        let maxCommentLength = 65_535
        let minOffset = max(0, data.count - 22 - maxCommentLength)
        var offset = data.count - 22
        while offset >= minOffset {
            if data.readLittleEndianUInt32(at: offset) == endOfCentralDirectorySignature {
                let commentLength = Int(data.readLittleEndianUInt16(at: offset + 20))
                if offset + 22 + commentLength == data.count {
                    return offset
                }
            }
            offset -= 1
        }
        return nil
    }

    private static func computeCRC32(_ data: Data) -> UInt32 {
        data.withUnsafeBytes { rawBuffer -> UInt32 in
            guard let base = rawBuffer.bindMemory(to: Bytef.self).baseAddress else {
                return UInt32(zlib.crc32(0, nil, 0))
            }
            return UInt32(zlib.crc32(0, base, uInt(rawBuffer.count)))
        }
    }

    private static func deflate(_ input: Data, level: Int32) throws -> Data {
        if input.isEmpty { return Data() }
        var stream = z_stream()
        let initStatus = deflateInit2_(
            &stream,
            level,
            Z_DEFLATED,
            -MAX_WBITS, // raw deflate (no zlib header/trailer)
            8,
            Z_DEFAULT_STRATEGY,
            ZLIB_VERSION,
            Int32(MemoryLayout<z_stream>.size)
        )
        guard initStatus == Z_OK else {
            throw ZIPArchiveError.compressionFailed(initStatus)
        }
        defer { deflateEnd(&stream) }

        var output = Data()
        let chunkSize = 64 * 1024
        var buffer = [UInt8](repeating: 0, count: chunkSize)

        try input.withUnsafeBytes { rawBuffer in
            guard let base = rawBuffer.bindMemory(to: Bytef.self).baseAddress else { return }
            stream.next_in = UnsafeMutablePointer(mutating: base)
            stream.avail_in = uInt(rawBuffer.count)

            while true {
                let status: Int32 = buffer.withUnsafeMutableBufferPointer { outPtr in
                    stream.next_out = outPtr.baseAddress
                    stream.avail_out = uInt(chunkSize)
                    return zlib.deflate(&stream, Z_FINISH)
                }
                let produced = chunkSize - Int(stream.avail_out)
                if produced > 0 {
                    output.append(buffer, count: produced)
                }
                if status == Z_STREAM_END {
                    break
                }
                if status != Z_OK && status != Z_BUF_ERROR {
                    throw ZIPArchiveError.compressionFailed(status)
                }
            }
        }
        return output
    }

    private static func inflate(_ input: Data, expectedSize: Int) throws -> Data {
        if expectedSize == 0 { return Data() }
        var stream = z_stream()
        let initStatus = inflateInit2_(
            &stream,
            -MAX_WBITS, // raw deflate
            ZLIB_VERSION,
            Int32(MemoryLayout<z_stream>.size)
        )
        guard initStatus == Z_OK else {
            throw ZIPArchiveError.decompressionFailed(initStatus)
        }
        defer { inflateEnd(&stream) }

        var output = Data(capacity: min(expectedSize, 16 * 1024 * 1024))
        let chunkSize = 64 * 1024
        var buffer = [UInt8](repeating: 0, count: chunkSize)

        try input.withUnsafeBytes { rawBuffer in
            guard let base = rawBuffer.bindMemory(to: Bytef.self).baseAddress else { return }
            stream.next_in = UnsafeMutablePointer(mutating: base)
            stream.avail_in = uInt(rawBuffer.count)

            while true {
                let status: Int32 = buffer.withUnsafeMutableBufferPointer { outPtr in
                    stream.next_out = outPtr.baseAddress
                    stream.avail_out = uInt(chunkSize)
                    return zlib.inflate(&stream, Z_NO_FLUSH)
                }
                let produced = chunkSize - Int(stream.avail_out)
                if produced > 0 {
                    output.append(buffer, count: produced)
                }
                if status == Z_STREAM_END {
                    break
                }
                if status != Z_OK {
                    throw ZIPArchiveError.decompressionFailed(status)
                }
                if stream.avail_in == 0 && produced == 0 {
                    throw ZIPArchiveError.decompressionFailed(Z_DATA_ERROR)
                }
            }
        }
        return output
    }

    private static func dosDateTime(from date: Date) -> (UInt16, UInt16) {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone.current
        let c = calendar.dateComponents([.year, .month, .day, .hour, .minute, .second], from: date)
        let year = max(1980, min(2107, c.year ?? 2026)) - 1980
        let month = max(1, min(12, c.month ?? 1))
        let day = max(1, min(31, c.day ?? 1))
        let hour = max(0, min(23, c.hour ?? 0))
        let minute = max(0, min(59, c.minute ?? 0))
        let second = max(0, min(59, c.second ?? 0)) / 2

        let dosTime = UInt16((hour << 11) | (minute << 5) | second)
        let dosDate = UInt16((year << 9) | (month << 5) | day)
        return (dosTime, dosDate)
    }
}

private extension Data {
    mutating func appendLittleEndian<T: FixedWidthInteger>(_ value: T) {
        var le = value.littleEndian
        Swift.withUnsafeBytes(of: &le) { append(contentsOf: $0) }
    }

    func readLittleEndianUInt16(at offset: Int) -> UInt16 {
        UInt16(self[offset]) | (UInt16(self[offset + 1]) << 8)
    }

    func readLittleEndianUInt32(at offset: Int) -> UInt32 {
        UInt32(self[offset])
            | (UInt32(self[offset + 1]) << 8)
            | (UInt32(self[offset + 2]) << 16)
            | (UInt32(self[offset + 3]) << 24)
    }
}
