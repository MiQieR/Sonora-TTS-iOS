import XCTest
import SwiftUI
import Combine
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

    func testAppearanceModeMappingAndVersion106() {
        XCTAssertNil(AppAppearanceMode.system.colorScheme)
        XCTAssertEqual(AppAppearanceMode.light.colorScheme, .light)
        XCTAssertEqual(AppAppearanceMode.dark.colorScheme, .dark)

        let hostBundle = Bundle(for: AudioPlayerManager.self)
        XCTAssertEqual(hostBundle.infoDictionary?["CFBundleShortVersionString"] as? String, "1.0.6")
        XCTAssertEqual(hostBundle.infoDictionary?["CFBundleVersion"] as? String, "8")
        XCTAssertEqual(hostBundle.infoDictionary?["CFBundleDisplayName"] as? String, "Sonora")
        XCTAssertEqual(hostBundle.bundleIdentifier, "com.sonora.tts")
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

        // 在空文本中插入时，> 后应自带一个空格
        let emptyInserted = LongTextEditorController.insertingInlineTag("<short pause>", into: "", at: NSRange(location: 0, length: 0))
        XCTAssertEqual(emptyInserted.text, "<short pause> ")
        XCTAssertEqual(emptyInserted.cursorLocation, ("<short pause> " as NSString).length)

        // 在文末插入时，> 后应自带一个空格，方便继续输入后续文本
        let appended = LongTextEditorController.insertingInlineTag("<short pause>", into: "你好世界", at: NSRange(location: 4, length: 0))
        XCTAssertEqual(appended.text, "你好世界 <short pause> ")
        XCTAssertEqual(appended.cursorLocation, 4 + (" <short pause> " as NSString).length)

        // 在换行前插入时，> 后也应自带空格；若后方已有空格则不重复追加
        let beforeNewline = LongTextEditorController.insertingInlineTag("<short pause>", into: "第一句\n第二句", at: NSRange(location: 3, length: 0))
        XCTAssertEqual(beforeNewline.text, "第一句 <short pause> \n第二句")
        let beforeSpace = LongTextEditorController.insertingInlineTag("<short pause>", into: "你好 世界", at: NSRange(location: 2, length: 0))
        XCTAssertEqual(beforeSpace.text, "你好 <short pause> 世界")

        // 在选中文本上替换插入（替换到文末时 > 后也应带空格）
        let replaced = LongTextEditorController.insertingInlineTag("<laugh>", into: "你好世界", at: NSRange(location: 2, length: 2))
        XCTAssertEqual(replaced.text, "你好 <laugh> ")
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
        defer { ExportPayload(fileURLs: urls).removeCopies() }
        XCTAssertEqual(urls.count, 2)
        XCTAssertNotEqual(urls[0].lastPathComponent, urls[1].lastPathComponent)
        XCTAssertEqual(urls[0].lastPathComponent, "测试标题.wav")
        XCTAssertEqual(urls[1].lastPathComponent, "测试标题_2.wav")
        for u in urls {
            XCTAssertTrue(FileManager.default.fileExists(atPath: u.path))
        }
    }

    func testExportSuffixCollisionsDoNotOverwriteOtherRecordings() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let base = String(repeating: "读", count: 40)
        let titles = ["Read", "Read_2", "read", base, base]
        let entries = try titles.enumerated().map { index, title in
            let source = directory.appendingPathComponent("\(index).wav")
            try Data([UInt8(index)]).write(to: source)
            return (source, title)
        }
        let urls = try await AudioCodec.prepareBatchExportCopies(entries: entries, format: .wav)
        defer { ExportPayload(fileURLs: urls).removeCopies() }
        XCTAssertEqual(Set(urls.map { $0.lastPathComponent.lowercased() }).count, entries.count)
        for (index, url) in urls.enumerated() {
            XCTAssertEqual(try Data(contentsOf: url), Data([UInt8(index)]))
        }
    }

    func testServerAddressValidationAndProxyPath() {
        XCTAssertEqual(GeminiTTSClient.validatedBaseURL(" https://example.org:8443/proxy///\n"), "https://example.org:8443/proxy")
        XCTAssertEqual(GeminiTTSClient.validatedBaseURL(GeminiTTSClient.defaultBaseURL), GeminiTTSClient.defaultBaseURL)
        for invalid in ["", "example.org", "/relative", "https://", "http://example.org", "https://user:pass@example.org", "https://example.org?key=value", "https://example.org/#fragment"] {
            XCTAssertNil(GeminiTTSClient.validatedBaseURL(invalid), invalid)
        }
    }

    func testOnlySameHTTPSOriginCanReceiveRedirectedRequests() {
        let original = URL(string: "https://example.org/tts")
        XCTAssertTrue(EndpointRedirectPolicy.allows(from: original, to: URL(string: "https://EXAMPLE.org:443/new-path")))
        for target in ["http://example.org", "https://other.example.org", "https://example.org:8080", "https://user@example.org"] {
            XCTAssertFalse(EndpointRedirectPolicy.allows(from: original, to: URL(string: target)))
        }
    }

    @MainActor
    func testGeneratedDraftSurvivesLibraryDeletionAndCanBeSavedAgain() async throws {
        let suite = UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        let store = APIKeyStore(defaults: defaults)
        let key = try store.addKey(label: "测试", rawKey: UUID().uuidString)
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(suite)
        let library = SpeechLibraryStore(baseDirectory: directory)
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [MockFailoverURLProtocol.self]
        let session = URLSession(configuration: config)
        defer {
            session.invalidateAndCancel()
            MockFailoverURLProtocol.handler = nil
            try? store.delete(id: key.id)
            defaults.removePersistentDomain(forName: suite)
            try? FileManager.default.removeItem(at: directory)
        }
        let wav = AudioCodec.encodeWAV(pcmData: Data(repeating: 0, count: 24_000))
        let responseBody = try JSONSerialization.data(withJSONObject: [
            "steps": [["content": [["type": "audio", "mime_type": "audio/wav", "data": wav.base64EncodedString()]]]],
            "candidates": [["content": ["parts": [["inlineData": ["mimeType": "audio/wav", "data": wav.base64EncodedString()]]]]]]
        ])
        MockFailoverURLProtocol.handler = { request in
            (HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!, responseBody)
        }
        let state = AppState(defaults: defaults, libraryStore: library, ttsClient: GeminiTTSClient(session: session))
        let model = SynthesizeViewModel()
        let generated = expectation(description: "Generated a playable draft")
        let subscription = model.$latestDraft.compactMap { $0 }.first().sink { _ in generated.fulfill() }
        defer { subscription.cancel() }
        model.inputText = "第一段合成文本。"
        model.generate(using: state)
        await fulfillment(of: [generated], timeout: 5)
        let draft = try XCTUnwrap(model.latestDraft)
        defer { try? FileManager.default.removeItem(at: draft.tempFileURL) }
        XCTAssertEqual(library.items.map(\.id), [draft.id])
        library.delete(id: draft.id)
        XCTAssertEqual(try Data(contentsOf: draft.tempFileURL), draft.wavData)
        model.saveLatestDraftToLibrary(using: state)
        XCTAssertEqual(SpeechLibraryStore(baseDirectory: directory).items.map(\.id), [draft.id])
        XCTAssertEqual(try Data(contentsOf: library.audioURL(for: XCTUnwrap(library.items.first))), draft.wavData)
    }

    @MainActor
    func testBatchKeyImportSkipsDuplicatesAndRollsBackOnInvalidLine() throws {
        let suite = UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        let store = APIKeyStore(defaults: defaults)
        defer {
            for item in store.keys { try? store.delete(id: item.id) }
            defaults.removePersistentDomain(forName: suite)
        }
        let first = UUID().uuidString
        let second = UUID().uuidString
        let third = UUID().uuidString
        let existing = try store.addKey(label: "主力", rawKey: first)
        let result = try store.addBatchKeys(from: "\(first)\n\(second)｜备用\n\(third) | 备用二\n\(second)")
        XCTAssertEqual(result.added, 2)
        XCTAssertEqual(result.duplicates, 2)
        XCTAssertEqual(store.keys.map(\.label), ["主力", "备用", "备用二"])
        XCTAssertThrowsError(try store.updateKey(id: existing.id, label: "不要覆盖", newRawKey: second))
        XCTAssertEqual(store.secret(for: existing.id), first)
        XCTAssertThrowsError(try store.addBatchKeys(from: "\(UUID().uuidString)\n | 缺少密钥"))
        XCTAssertEqual(APIKeyStore(defaults: defaults).keys.map(\.label), ["主力", "备用", "备用二"])
    }

    func testCancelledSynthesisDoesNotMarkKeyAsFailedOrTryBackup() async throws {
        let started = expectation(description: "First request started")
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [PendingRequestProtocol.self]
        let session = URLSession(configuration: config)
        defer { session.invalidateAndCancel(); PendingRequestProtocol.started = nil }
        PendingRequestProtocol.started = { started.fulfill() }
        let client = GeminiTTSClient(session: session)
        let first = APIKeyItem(label: "主力", rawKey: "TestOne")
        let second = APIKeyItem(label: "备用", rawKey: "TestTwo")
        let statuses = LockedStatusRecorder()
        let task = Task {
            try await client.synthesize(
                request: TTSRequestPayload(text: "测试", model: .flash38, voice: .defaultVoice, language: .auto, styleInstruction: ""),
                keys: [(first, "TestOne"), (second, "TestTwo")], baseURLString: GeminiTTSClient.defaultBaseURL,
                onProgress: { _ in }, onKeyAttempt: { id, status, _ in statuses.record(id: id, status: status) }
            )
        }
        await fulfillment(of: [started], timeout: 3)
        task.cancel()
        do {
            _ = try await task.value
            XCTFail("Cancelled synthesis must not produce output")
        } catch GeminiTTSError.cancelled {}
        XCTAssertNil(statuses.status(for: first.id))
        XCTAssertNil(statuses.status(for: second.id))
    }

    func testM4AExportWithLongDuplicateTitles() async throws {
        let source = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID()).wav")
        try AudioCodec.encodeWAV(pcmData: Data(repeating: 0, count: 24_000)).write(to: source)
        defer { try? FileManager.default.removeItem(at: source) }
        let title = String(repeating: "旁", count: 40)
        let urls = try await AudioCodec.prepareBatchExportCopies(entries: [(source, title), (source, title)], format: .m4a)
        let payload = ExportPayload(fileURLs: urls)
        defer { payload.removeCopies() }
        XCTAssertEqual(urls.map(\.lastPathComponent), ["\(title).m4a", "\(title)_2.m4a"])
        for url in urls { XCTAssertGreaterThan(try Data(contentsOf: url).count, 100) }
        payload.removeCopies()
        XCTAssertFalse(FileManager.default.fileExists(atPath: urls[0].path))
    }

    @MainActor
    func testPasteReplacesSelectionWithoutErasingRestOfManuscript() {
        var text = "开头🌟结尾"
        let controller = LongTextEditorController()
        controller.lastSelectedRange = NSRange(location: 2, length: 2)
        let binding = Binding(get: { text }, set: { text = $0 })
        controller.insertText("一段文字", fallbackText: binding)
        XCTAssertEqual(text, "开头一段文字结尾")
        controller.insertText("。", fallbackText: binding)
        XCTAssertEqual(text, "开头一段文字。结尾")
        XCTAssertEqual(controller.lastSelectedRange, NSRange(location: 7, length: 0))
    }

    @MainActor
    func testPresetDoesNotRemovePartOfCustomInstruction() {
        let preset = StylePreset(name: "放松", instruction: "自然，轻松")
        let model = SynthesizeViewModel()
        model.styleInstruction = "不自然，轻松些"
        XCTAssertFalse(model.isStylePresetActive(preset))
        model.toggleStylePreset(preset)
        XCTAssertTrue(model.isStylePresetActive(preset))
        model.toggleStylePreset(preset)
        XCTAssertEqual(model.styleInstruction, "不自然，轻松些")
    }

    @MainActor
    func testPlaybackRatePersistsAndRenamedItemKeepsPosition() throws {
        let suite = UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let manager = AudioPlayerManager(defaults: defaults)
        defer { manager.stop() }
        manager.playbackRate = 1.5
        XCTAssertEqual(AudioPlayerManager(defaults: defaults).playbackRate, 1.5)
        let url = try XCTUnwrap(VoiceSampleService.bundledSampleURL(for: .defaultVoice))
        var item = GeneratedSpeechItem(
            id: UUID(), title: "原始标题", originalText: "示例", modelID: "", modelName: "",
            voiceName: "Kore", languageName: "中文", styleInstruction: nil, audioFileName: url.lastPathComponent,
            durationSeconds: 5, fileSizeBytes: 0, createdAt: Date(), isFavorite: false, usedKeyLabel: "", chunkCount: 1
        )
        try manager.play(url: url, source: .transientDraft(id: item.id, title: item.title, voiceName: item.voiceName), startingAt: 1.5)
        manager.didSaveDraft(item, url: url)
        XCTAssertEqual(manager.activeSource, .speechItem(item))
        item.title = "新标题"
        item.isFavorite = true
        try manager.play(url: url, source: .speechItem(item))
        XCTAssertFalse(manager.isPlaying)
        XCTAssertGreaterThan(manager.currentTime, 1)
    }

    @MainActor
    func testCompactComposerAndSettingsLayout() async throws {
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let previous = scene.keyWindow
        let window = UIWindow(windowScene: scene)
        defer { window.isHidden = true; previous?.makeKeyAndVisible() }
        let suite = UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(suite)
        defer {
            defaults.removePersistentDomain(forName: suite)
            try? FileManager.default.removeItem(at: directory)
        }
        let state = AppState(defaults: defaults, libraryStore: SpeechLibraryStore(baseDirectory: directory))
        state.appearanceMode = .light
        let root = RootTabView().environmentObject(state)
            .environmentObject(state.apiKeyStore).environmentObject(state.libraryStore)
            .environmentObject(state.stylePresetStore).environmentObject(state.audioPlayer)
        let host = UIHostingController(rootView: root)
        window.rootViewController = host
        window.makeKeyAndVisible()
        func capture(_ name: String) {
            window.layoutIfNeeded()
            let renderer = UIGraphicsImageRenderer(bounds: window.bounds)
            let image = renderer.image { _ in window.drawHierarchy(in: window.bounds, afterScreenUpdates: true) }
            let attachment = XCTAttachment(image: image)
            attachment.name = name
            attachment.lifetime = .keepAlways
            add(attachment)
        }
        func textEditor(in view: UIView) -> UITextView? {
            if let editor = view as? UITextView, editor.accessibilityLabel == "朗读文本" { return editor }
            return view.subviews.lazy.compactMap { textEditor(in: $0) }.first
        }
        try await Task.sleep(for: .milliseconds(350))
        let editor = try XCTUnwrap(textEditor(in: host.view))
        let frame = editor.convert(editor.bounds, to: window)
        XCTAssertTrue(window.bounds.inset(by: window.safeAreaInsets).contains(frame))
        XCTAssertGreaterThan(frame.width, 200)
        capture("工作台-浅色")
        host.traitOverrides.preferredContentSizeCategory = .accessibilityLarge
        try await Task.sleep(for: .milliseconds(250))
        XCTAssertGreaterThanOrEqual(editor.bounds.height, 200)
        capture("工作台-大字号")
        host.traitOverrides.preferredContentSizeCategory = .large
        state.appearanceMode = .dark
        try await Task.sleep(for: .milliseconds(250))
        capture("工作台-深色")
        XCTAssertTrue(editor.becomeFirstResponder())
        editor.insertText("在声音里，每一段文字都有自己的呼吸。")
        try await Task.sleep(for: .milliseconds(250))
        editor.resignFirstResponder()
        state.selectedTab = .settings
        try await Task.sleep(for: .milliseconds(350))
        capture("设置-深色")
        state.selectedTab = .synthesize
        try await Task.sleep(for: .milliseconds(350))
        XCTAssertEqual(textEditor(in: host.view)?.text, "在声音里，每一段文字都有自己的呼吸。")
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

    @MainActor
    func testRecentVoicesDynamicallyReorderAndPersist() throws {
        let suite = UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }

        let vm = SynthesizeViewModel(defaults: defaults)
        XCTAssertEqual(vm.recentVoices(limit: 4).map(\.name), ["Kore", "Zephyr", "Puck", "Charon"])

        vm.selectedVoice = TTSVoice.voice(named: "Aoede")
        XCTAssertEqual(vm.recentVoices(limit: 4).map(\.name), ["Aoede", "Kore", "Zephyr", "Puck"])

        vm.selectedVoice = TTSVoice.voice(named: "Puck")
        XCTAssertEqual(vm.recentVoices(limit: 4).map(\.name), ["Puck", "Aoede", "Kore", "Zephyr"])

        vm.selectedVoice = TTSVoice.voice(named: "Fenrir")
        XCTAssertEqual(vm.recentVoices(limit: 4).map(\.name), ["Fenrir", "Puck", "Aoede", "Kore"])

        // 验证重启后恢复最近使用顺序
        let restored = SynthesizeViewModel(defaults: defaults)
        XCTAssertEqual(restored.selectedVoice.name, "Fenrir")
        XCTAssertEqual(restored.recentVoices(limit: 4).map(\.name), ["Fenrir", "Puck", "Aoede", "Kore"])

        // 注入无效或重复名称时应自动去重过滤且不重复默认音色
        defaults.set(["UnknownVoice", "Sulafat", "sulafat", "Kore"], forKey: "gemini_tts_recent_voices")
        let sanitized = SynthesizeViewModel(defaults: defaults)
        XCTAssertEqual(sanitized.recentVoices(limit: 4).map(\.name), ["Sulafat", "Kore", "Zephyr", "Puck"])
    }

    func testSemanticVersionComparisonIncludingPrereleases() throws {
        let v105rc = try XCTUnwrap(AppSemanticVersion("v1.0.5-rc"))
        let v105 = try XCTUnwrap(AppSemanticVersion("1.0.5"))
        let v106alpha = try XCTUnwrap(AppSemanticVersion("1.0.6-alpha"))
        let v106beta = try XCTUnwrap(AppSemanticVersion("1.0.6-beta"))
        let v106preview = try XCTUnwrap(AppSemanticVersion("1.0.6-preview"))
        let v106rc = try XCTUnwrap(AppSemanticVersion("1.0.6-rc"))
        let v106rc1 = try XCTUnwrap(AppSemanticVersion("1.0.6-rc.1"))
        let v106rc2 = try XCTUnwrap(AppSemanticVersion("1.0.6-rc.2"))
        let v106rc10 = try XCTUnwrap(AppSemanticVersion("1.0.6-rc.10"))
        let v106 = try XCTUnwrap(AppSemanticVersion("v1.0.6"))

        XCTAssertLessThan(v105rc, v105)
        XCTAssertLessThan(v105, v106alpha)
        XCTAssertLessThan(v106alpha, v106beta)
        XCTAssertLessThan(v106beta, v106preview)
        XCTAssertLessThan(v106preview, v106rc)
        XCTAssertLessThan(v106rc, v106rc1)
        XCTAssertLessThan(v106rc1, v106rc2)
        XCTAssertLessThan(v106rc2, v106rc10)
        XCTAssertLessThan(v106rc10, v106)
        XCTAssertEqual(v106, AppSemanticVersion("1.0.6"))
        XCTAssertNil(AppSemanticVersion("not-a-version"))
    }

    func testUpdateCheckerIncludesPrereleasesAndIgnoresDrafts() async throws {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [MockFailoverURLProtocol.self]
        let session = URLSession(configuration: config)
        defer {
            session.invalidateAndCancel()
            MockFailoverURLProtocol.handler = nil
        }

        let payload: [[String: Any]] = [
            [
                "id": 103,
                "tag_name": "v2.0.0",
                "name": "Draft 2.0.0",
                "body": "草稿不应被提示",
                "html_url": "https://github.com/MiQieR/Sonora-TTS-iOS/releases/tag/v2.0.0",
                "prerelease": false,
                "draft": true,
                "published_at": "2026-12-07T12:00:00Z",
                "assets": [],
            ],
            [
                "id": 102,
                "tag_name": "v1.0.7-rc",
                "name": "Sonora v1.0.7-rc (Preview)",
                "body": "✨ 新增预览特性",
                "html_url": "https://github.com/MiQieR/Sonora-TTS-iOS/releases/tag/v1.0.7-rc",
                "prerelease": true,
                "draft": false,
                "published_at": "2026-12-07T10:00:00Z",
                "assets": [
                    [
                        "id": 9001,
                        "name": "Sonora-v1.0.7-rc-unsigned.ipa",
                        "browser_download_url": "https://github.com/MiQieR/Sonora-TTS-iOS/releases/download/v1.0.7-rc/Sonora-v1.0.7-rc-unsigned.ipa",
                        "size": 3_900_000,
                    ]
                ],
            ],
            [
                "id": 101,
                "tag_name": "v1.0.6",
                "name": "Sonora v1.0.6",
                "body": "正式版",
                "html_url": "https://github.com/MiQieR/Sonora-TTS-iOS/releases/tag/v1.0.6",
                "prerelease": false,
                "draft": false,
                "published_at": "2026-12-06T10:00:00Z",
                "assets": [],
            ],
        ]
        let responseData = try JSONSerialization.data(withJSONObject: payload)
        MockFailoverURLProtocol.handler = { request in
            XCTAssertEqual(request.url?.path, "/repos/MiQieR/Sonora-TTS-iOS/releases")
            let resp = HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!
            return (resp, responseData)
        }

        let checker = AppUpdateChecker(session: session)
        // 最新版为 Pre-release 时，同时返回正式版与最新测试版信息
        let resultFrom105 = try await checker.checkForUpdates(currentVersion: "1.0.5")
        guard case .updateAvailable(let info105) = resultFrom105 else {
            return XCTFail("Expected updateAvailable with both stable and prerelease")
        }
        XCTAssertEqual(info105.currentVersion, "1.0.5")
        XCTAssertEqual(info105.latestStable?.tagName, "v1.0.6")
        XCTAssertTrue(info105.hasStableUpdate)
        XCTAssertEqual(info105.latestPrerelease?.tagName, "v1.0.7-rc")
        XCTAssertTrue(info105.hasPrereleaseUpdate)
        XCTAssertEqual(info105.latestPrerelease?.ipaAsset?.name, "Sonora-v1.0.7-rc-unsigned.ipa")

        // 当前已在最新正式版 1.0.6 时，检测到 1.0.7-rc 也同时提供正式版与测试版信息
        let resultFrom106 = try await checker.checkForUpdates(currentVersion: "1.0.6")
        guard case .updateAvailable(let info106) = resultFrom106 else {
            return XCTFail("Expected prerelease update to be detected")
        }
        XCTAssertEqual(info106.latestStable?.tagName, "v1.0.6")
        XCTAssertFalse(info106.hasStableUpdate)
        XCTAssertEqual(info106.latestPrerelease?.tagName, "v1.0.7-rc")
        XCTAssertTrue(info106.hasPrereleaseUpdate)

        // 当前已处于 1.0.7-rc 时，应视为最新
        let upToDate = try await checker.checkForUpdates(currentVersion: "1.0.7-rc")
        guard case .upToDate(_, let latest) = upToDate else {
            return XCTFail("Expected 1.0.7-rc to be up to date")
        }
        XCTAssertEqual(latest?.tagName, "v1.0.7-rc")

        // 当最新正式版已高于旧测试版时，仅返回正式版更新
        let stableOnlyPayload: [[String: Any]] = [
            [
                "id": 201,
                "tag_name": "v1.0.6",
                "name": "Sonora v1.0.6",
                "body": "正式版",
                "html_url": "https://github.com/MiQieR/Sonora-TTS-iOS/releases/tag/v1.0.6",
                "prerelease": false,
                "draft": false,
                "published_at": "2026-12-07T10:00:00Z",
                "assets": [],
            ],
            [
                "id": 200,
                "tag_name": "v1.0.5-rc",
                "name": "Sonora v1.0.5-rc",
                "body": "旧测试版",
                "html_url": "https://github.com/MiQieR/Sonora-TTS-iOS/releases/tag/v1.0.5-rc",
                "prerelease": true,
                "draft": false,
                "published_at": "2026-12-06T10:00:00Z",
                "assets": [],
            ],
        ]
        let stableOnlyData = try JSONSerialization.data(withJSONObject: stableOnlyPayload)
        MockFailoverURLProtocol.handler = { request in
            let resp = HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!
            return (resp, stableOnlyData)
        }
        let stableOnlyResult = try await checker.checkForUpdates(currentVersion: "1.0.5")
        guard case .updateAvailable(let stableOnlyInfo) = stableOnlyResult else {
            return XCTFail("Expected stable-only update")
        }
        XCTAssertEqual(stableOnlyInfo.latestStable?.tagName, "v1.0.6")
        XCTAssertTrue(stableOnlyInfo.hasStableUpdate)
        XCTAssertNil(stableOnlyInfo.latestPrerelease)

        // HTTP 403 应返回明确限流错误
        MockFailoverURLProtocol.handler = { request in
            let resp = HTTPURLResponse(url: request.url!, statusCode: 403, httpVersion: nil, headerFields: nil)!
            return (resp, Data())
        }
        do {
            _ = try await checker.checkForUpdates(currentVersion: "1.0.6")
            XCTFail("Expected rateLimited error")
        } catch let error as AppUpdateCheckerError {
            XCTAssertEqual(error, .rateLimited)
        }
    }
}

private final class PendingRequestProtocol: URLProtocol {
    static var started: (() -> Void)?
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() { Self.started?() }
    override func stopLoading() {}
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
