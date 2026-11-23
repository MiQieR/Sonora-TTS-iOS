import Foundation

/// 官方预设音色试听服务：优先直接读取打包在 App 内的离线官方示例音频（零延迟、零流量、零 API 额度），缺失时再回退至远程拉取并缓存
actor VoiceSampleService {
    private let cacheDirectory: URL
    private let session: URLSession

    init() {
        let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first!
        self.cacheDirectory = caches.appendingPathComponent("VoiceSamples", isDirectory: true)
        try? FileManager.default.createDirectory(at: cacheDirectory, withIntermediateDirectories: true)

        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 15
        config.timeoutIntervalForResource = 30
        self.session = URLSession(configuration: config)
    }

    /// 查找打包在 App Bundle 中的官方试听音频（支持 VoiceSamples 子目录及根目录）
    nonisolated static func bundledSampleURL(for voice: TTSVoice, bundle: Bundle = .main) -> URL? {
        for ext in ["m4a", "wav"] {
            if let url = bundle.url(forResource: voice.name, withExtension: ext, subdirectory: "VoiceSamples") {
                return url
            }
            if let url = bundle.url(forResource: voice.name, withExtension: ext) {
                return url
            }
        }
        return nil
    }

    nonisolated static func bundledVoiceCount(bundle: Bundle = .main) -> Int {
        TTSVoice.allVoices.filter { bundledSampleURL(for: $0, bundle: bundle) != nil }.count
    }

    func localCacheURL(for voice: TTSVoice) -> URL {
        cacheDirectory.appendingPathComponent("\(voice.name).wav")
    }

    func isCached(voice: TTSVoice) -> Bool {
        let url = localCacheURL(for: voice)
        guard let attrs = try? FileManager.default.attributesOfItem(atPath: url.path),
              let size = attrs[.size] as? Int64 else {
            return false
        }
        return size > 1024
    }

    /// 获取官方试听本地文件（优先 App 内置离线音频 -> 磁盘缓存 -> 远程双源兜底）
    func fetchSampleURL(for voice: TTSVoice) async throws -> URL {
        if let bundled = Self.bundledSampleURL(for: voice) {
            return bundled
        }

        let localURL = localCacheURL(for: voice)
        if isCached(voice: voice) {
            return localURL
        }

        var lastError: Error?
        for remoteURL in voice.sampleURLs {
            do {
                var request = URLRequest(url: remoteURL)
                request.setValue("Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X)", forHTTPHeaderField: "User-Agent")
                let (data, response) = try await session.data(for: request)
                guard let http = response as? HTTPURLResponse,
                      (200...299).contains(http.statusCode),
                      data.count > 1024 else {
                    continue
                }
                try data.write(to: localURL, options: .atomic)
                return localURL
            } catch {
                lastError = error
                continue
            }
        }

        throw lastError ?? NSError(
            domain: "VoiceSampleService",
            code: 404,
            userInfo: [NSLocalizedDescriptionKey: "无法获取 \(voice.name) 的官方试听音频，请检查网络连接。"]
        )
    }

    func totalCacheSizeBytes() -> Int64 {
        guard let files = try? FileManager.default.contentsOfDirectory(
            at: cacheDirectory,
            includingPropertiesForKeys: [.fileSizeKey]
        ) else {
            return 0
        }
        return files.reduce(Int64(0)) { partial, url in
            let size = (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
            return partial + Int64(size)
        }
    }

    func clearCache() {
        guard let files = try? FileManager.default.contentsOfDirectory(at: cacheDirectory, includingPropertiesForKeys: nil) else {
            return
        }
        for file in files {
            try? FileManager.default.removeItem(at: file)
        }
    }
}
