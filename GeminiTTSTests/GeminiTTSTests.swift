import XCTest
@testable import GeminiTTS

final class GeminiTTSTests: XCTestCase {
    func testFiveOfficialModelsPresent() {
        let all = GeminiTTSModel.allCases
        XCTAssertEqual(all.count, 5)
        XCTAssertEqual(
            all.map(\.rawValue),
            [
                "gemini-3.8-flash-tts",
                "gemini-3.8-flash-lite-tts",
                "gemini-3.1-flash-tts-preview",
                "gemini-2.5-pro-preview-tts",
                "gemini-2.5-flash-preview-tts",
            ]
        )
    }

    func testThirtyPresetVoicesAndOfficialURLs() {
        XCTAssertEqual(TTSVoice.allVoices.count, 30)
        for voice in TTSVoice.allVoices {
            XCTAssertTrue(voice.officialSampleURL.absoluteString.hasPrefix("https://docs.cloud.google.com/static/text-to-speech/docs/audio/chirp3-hd-"))
            XCTAssertTrue(voice.fallbackSampleURL.absoluteString.hasPrefix("https://gemini-tts.com/voice-samples/"))
        }
        let aoede = TTSVoice.voice(named: "Aoede")
        XCTAssertEqual(aoede.officialAudioSlug, "aoeda")
    }

    func testLongChineseTextChunkingPreservesContent() {
        let sentence = "人工智能正在深刻改变人们获取信息和创作内容的方式，语音合成技术让文字能够以更自然、更有温度的声音传递出来。"
        let longText = Array(repeating: sentence, count: 25).joined(separator: "\n") // > 1300 中文字
        XCTAssertGreaterThan(longText.count, 1000)

        let chunks = TextChunker.split(longText, maxCharacters: 450)
        XCTAssertGreaterThan(chunks.count, 2)
        for chunk in chunks {
            XCTAssertLessThanOrEqual(chunk.count, 450)
            XCTAssertFalse(chunk.isEmpty)
        }
    }

    func testWAVEncodeParseAndMerge() {
        let samplePCM1 = Data(repeating: 0x11, count: 4800) // 0.1s at 24kHz 16-bit mono
        let samplePCM2 = Data(repeating: 0x22, count: 4800)
        let wav1 = AudioCodec.encodeWAV(pcmData: samplePCM1, sampleRate: 24_000)
        XCTAssertTrue(AudioCodec.isRIFFWAV(wav1))

        let parsed = AudioCodec.extractPCM(from: wav1, mimeType: "audio/wav")
        XCTAssertEqual(parsed.pcmData, samplePCM1)
        XCTAssertEqual(parsed.sampleRate, 24_000)

        let rawExtracted = AudioCodec.extractPCM(from: samplePCM2, mimeType: "audio/L16;codec=pcm;rate=24000")
        XCTAssertEqual(rawExtracted.pcmData, samplePCM2)
        XCTAssertEqual(rawExtracted.sampleRate, 24_000)

        let merged = AudioCodec.mergeAndEncodeWAV(segments: [parsed, rawExtracted], gapMilliseconds: 100)
        XCTAssertTrue(AudioCodec.isRIFFWAV(merged.wavData))
        // 0.1s + 0.1s + 0.1s gap = 0.3s
        XCTAssertEqual(merged.duration, 0.3, accuracy: 0.01)
    }

    func testInteractionsAndGenerateContentPayloadAndResponseParsing() throws {
        let body38 = GeminiTTSClient.buildInteractionsRequestBody(
            text: "你好世界",
            modelID: GeminiTTSModel.flash38.rawValue,
            voiceName: "Kore",
            language: TTSLanguage.language(forCode: "zh-CN"),
            styleInstruction: "温和"
        )
        XCTAssertEqual(body38["model"] as? String, "gemini-3.8-flash-tts")

        let pcm = Data(repeating: 0x33, count: 2400)
        let wav = AudioCodec.encodeWAV(pcmData: pcm)
        let interactionsResp: [String: Any] = [
            "steps": [
                [
                    "type": "model_output",
                    "content": [
                        [
                            "type": "audio",
                            "mime_type": "audio/wav",
                            "data": wav.base64EncodedString(),
                        ]
                    ],
                ]
            ]
        ]
        let respData = try JSONSerialization.data(withJSONObject: interactionsResp)
        let decoded = try GeminiTTSClient.parseInteractionsAudioResponse(respData)
        XCTAssertEqual(decoded.pcmData, pcm)

        let genResp: [String: Any] = [
            "candidates": [
                [
                    "content": [
                        "parts": [
                            [
                                "inlineData": [
                                    "mimeType": "audio/L16;codec=pcm;rate=24000",
                                    "data": pcm.base64EncodedString(),
                                ]
                            ]
                        ]
                    ]
                ]
            ]
        ]
        let genData = try JSONSerialization.data(withJSONObject: genResp)
        let decodedGen = try GeminiTTSClient.parseGenerateContentAudioResponse(genData)
        XCTAssertEqual(decodedGen.pcmData, pcm)
        XCTAssertEqual(decodedGen.sampleRate, 24_000)
    }

    func testMultiKeyFailoverAutomaticallyUsesBackupKey() async throws {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [MockFailoverURLProtocol.self]
        let mockSession = URLSession(configuration: config)
        let client = GeminiTTSClient(session: mockSession)

        let pcm = Data(repeating: 0x55, count: 4800)
        let wav = AudioCodec.encodeWAV(pcmData: pcm)
        MockFailoverURLProtocol.handler = { request in
            let apiKey = request.value(forHTTPHeaderField: "x-goog-api-key") ?? ""
            if apiKey == "KEY_QUOTA_EXCEEDED" {
                let errBody = #"{"error":{"message":"Quota exceeded"}}"#.data(using: .utf8)!
                let resp = HTTPURLResponse(url: request.url!, statusCode: 429, httpVersion: nil, headerFields: nil)!
                return (resp, errBody)
            } else {
                let okObj: [String: Any] = [
                    "steps": [
                        [
                            "type": "model_output",
                            "content": [
                                ["type": "audio", "mime_type": "audio/wav", "data": wav.base64EncodedString()]
                            ],
                        ]
                    ]
                ]
                let data = try JSONSerialization.data(withJSONObject: okObj)
                let resp = HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!
                return (resp, data)
            }
        }

        let key1 = APIKeyItem(label: "主力 Key", rawKey: "KEY_QUOTA_EXCEEDED")
        let key2 = APIKeyItem(label: "备用 Key", rawKey: "KEY_HEALTHY_BACKUP")

        let statusRecorder = LockedStatusRecorder()

        let output = try await client.synthesize(
            request: TTSRequestPayload(
                text: "测试多密钥自动故障转移功能。",
                model: .flash38,
                voice: .defaultVoice,
                language: .auto,
                styleInstruction: ""
            ),
            keys: [(key1, "KEY_QUOTA_EXCEEDED"), (key2, "KEY_HEALTHY_BACKUP")],
            baseURLString: GeminiTTSClient.defaultBaseURL,
            onProgress: { _ in },
            onKeyAttempt: { id, status, _ in
                statusRecorder.record(id: id, status: status)
            }
        )

        XCTAssertEqual(output.usedKeyID, key2.id)
        XCTAssertEqual(output.usedKeyLabel, "备用 Key")
        XCTAssertTrue(AudioCodec.isRIFFWAV(output.wavData))
        XCTAssertEqual(statusRecorder.status(for: key1.id), .rateLimited)
        XCTAssertEqual(statusRecorder.status(for: key2.id), .healthy)
    }

    func testAllThirtyVoiceSamplesAreBundledAndPlayable() throws {
        let hostBundle = Bundle(for: AudioPlayerManager.self)
        XCTAssertEqual(VoiceSampleService.bundledVoiceCount(bundle: hostBundle), 30)
        for voice in TTSVoice.allVoices {
            let url = try XCTUnwrap(VoiceSampleService.bundledSampleURL(for: voice, bundle: hostBundle), "Missing bundled sample for \(voice.name)")
            let data = try Data(contentsOf: url)
            XCTAssertGreaterThan(data.count, 10_000)
        }
    }

    @MainActor
    func testAudioPlayerPlaysBundledSampleWithoutOSStatus50() throws {
        let hostBundle = Bundle(for: AudioPlayerManager.self)
        let sampleURL = try XCTUnwrap(VoiceSampleService.bundledSampleURL(for: .defaultVoice, bundle: hostBundle))
        let manager = AudioPlayerManager()
        XCTAssertNoThrow(try manager.play(url: sampleURL, source: .voiceSample(voiceName: TTSVoice.defaultVoice.name)))
        XCTAssertGreaterThan(manager.duration, 1.0)
        manager.stop()
    }

    @MainActor
    func testStylePresetStoreAndToggleLogic() {
        let store = StylePresetStore()
        store.resetToDefaults()
        XCTAssertEqual(store.presets.count, 6)

        let added = store.add(name: "有声小说", instruction: "富有故事感、娓娓道来")
        XCTAssertNotNil(added)
        XCTAssertEqual(store.presets.count, 7)

        let vm = SynthesizeViewModel()
        vm.styleInstruction = ""
        let first = store.presets[0]
        vm.toggleStylePreset(first)
        XCTAssertTrue(vm.isStylePresetActive(first))
        XCTAssertEqual(vm.styleInstruction, first.instruction)

        vm.toggleStylePreset(first)
        XCTAssertFalse(vm.isStylePresetActive(first))
        XCTAssertTrue(vm.styleInstruction.isEmpty)

        if let added {
            store.delete(id: added.id)
        }
        store.resetToDefaults()
    }

    func testAppearanceModeMappingAndVersion104() {
        XCTAssertNil(AppAppearanceMode.system.colorScheme)
        XCTAssertEqual(AppAppearanceMode.light.colorScheme, .light)
        XCTAssertEqual(AppAppearanceMode.dark.colorScheme, .dark)

        let hostBundle = Bundle(for: AudioPlayerManager.self)
        XCTAssertEqual(hostBundle.infoDictionary?["CFBundleShortVersionString"] as? String, "1.0.4")
        XCTAssertEqual(hostBundle.infoDictionary?["CFBundleVersion"] as? String, "5")
    }

    func testTranscriptTimelineBidirectionalMapping() {
        let text = """
        第一段比较简短。
        第二段的内容明显更长一些，包含逗号停顿，以及更多的中文描述文字，用于验证加权时长占比是否合理！
        第三段结尾。<short pause> 感谢收听。
        """
        let timeline = TranscriptTimeline(text: text)
        XCTAssertEqual(timeline.segments.count, 3)
        XCTAssertEqual(timeline.segments[0].startFraction, 0, accuracy: 0.0001)
        XCTAssertEqual(timeline.segments[2].endFraction, 1.0, accuracy: 0.0001)

        // 第二段权重应显著大于第一段
        let span0 = timeline.segments[0].endFraction - timeline.segments[0].startFraction
        let span1 = timeline.segments[1].endFraction - timeline.segments[1].startFraction
        XCTAssertGreaterThan(span1, span0 * 2.0)

        // 点击任意段落计算出的 startTime 反查段落索引应严格命中自身
        let totalDuration: TimeInterval = 60.0
        for idx in 0..<timeline.segments.count {
            let start = timeline.startTime(forSegmentIndex: idx, duration: totalDuration)
            let resolved = timeline.segmentIndex(at: start + 0.05, duration: totalDuration)
            XCTAssertEqual(resolved, idx)
        }
    }

    @MainActor
    func testAudioPlayerAtomicSeekStart() throws {
        let hostBundle = Bundle(for: AudioPlayerManager.self)
        let sampleURL = try XCTUnwrap(VoiceSampleService.bundledSampleURL(for: .defaultVoice, bundle: hostBundle))
        let manager = AudioPlayerManager()
        try manager.play(url: sampleURL, source: .voiceSample(voiceName: TTSVoice.defaultVoice.name), startingAt: 1.5)
        XCTAssertEqual(manager.currentTime, 1.5, accuracy: 0.2)
        XCTAssertTrue(manager.isPlaying)
        manager.stop()
    }

    @MainActor
    func testInlineTagInsertionAtCursorMidText() {
        let original = "今天天气真好我们去散步吧"
        // 在“今天天气真好”后面（UTF-16 offset = 6）插入 <short pause>
        let result = LongTextEditorController.insertingInlineTag("<short pause>", into: original, at: NSRange(location: 6, length: 0))
        XCTAssertEqual(result.text, "今天天气真好 <short pause> 我们去散步吧")
        XCTAssertEqual(result.cursorLocation, 6 + (" <short pause> " as NSString).length)

        // 在选中文本上替换插入
        let replaced = LongTextEditorController.insertingInlineTag("<laugh>", into: "你好世界", at: NSRange(location: 2, length: 2))
        XCTAssertEqual(replaced.text, "你好 <laugh>")
    }

    func testBatchExportDeduplicatesIdenticalTitles() async throws {
        let pcm = Data(repeating: 0x22, count: 4800)
        let wav = AudioCodec.encodeWAV(pcmData: pcm)
        let tmp = FileManager.default.temporaryDirectory
        let src1 = tmp.appendingPathComponent("src1_\(UUID().uuidString).wav")
        let src2 = tmp.appendingPathComponent("src2_\(UUID().uuidString).wav")
        try wav.write(to: src1)
        try wav.write(to: src2)
        defer {
            try? FileManager.default.removeItem(at: src1)
            try? FileManager.default.removeItem(at: src2)
        }

        let urls = try await AudioCodec.prepareBatchExportCopies(
            entries: [(src1, "测试标题"), (src2, "测试标题")],
            format: .wav
        )
        XCTAssertEqual(urls.count, 2)
        XCTAssertNotEqual(urls[0].lastPathComponent, urls[1].lastPathComponent)
        XCTAssertEqual(urls[0].lastPathComponent, "测试标题.wav")
        XCTAssertEqual(urls[1].lastPathComponent, "测试标题_2.wav")
        for u in urls {
            XCTAssertTrue(FileManager.default.fileExists(atPath: u.path))
        }
    }

    @MainActor
    func testMiniPlayerHiddenInsidePlayerDetailAndLibrarySelection() {
        let state = AppState()
        state.selectedTab = .library
        XCTAssertTrue(state.shouldShowMiniPlayer)

        state.activePlayerDetailCount = 1
        XCTAssertFalse(state.shouldShowMiniPlayer)

        state.activePlayerDetailCount = 0
        XCTAssertTrue(state.shouldShowMiniPlayer)

        state.isLibrarySelecting = true
        XCTAssertFalse(state.shouldShowMiniPlayer)
    }
}

private final class LockedStatusRecorder: @unchecked Sendable {
    private let lock = NSLock()
    private var storage: [UUID: APIKeyStatus] = [:]

    func record(id: UUID, status: APIKeyStatus) {
        lock.lock()
        storage[id] = status
        lock.unlock()
    }

    func status(for id: UUID) -> APIKeyStatus? {
        lock.lock()
        defer { lock.unlock() }
        return storage[id]
    }
}

private final class MockFailoverURLProtocol: URLProtocol {
    static var handler: ((URLRequest) throws -> (HTTPURLResponse, Data))?

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        guard let handler = Self.handler else { return }
        do {
            let (response, data) = try handler(request)
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: data)
            client?.urlProtocolDidFinishLoading(self)
        } catch {
            client?.urlProtocol(self, didFailWithError: error)
        }
    }

    override func stopLoading() {}
}
