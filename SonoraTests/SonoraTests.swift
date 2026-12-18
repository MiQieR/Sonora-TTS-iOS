import XCTest
import SwiftUI
import Combine
import UniformTypeIdentifiers
@testable import Sonora

final class SonoraTests: XCTestCase {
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

    func testAppearanceModeMappingAndVersion121RC() {
        XCTAssertNil(AppAppearanceMode.system.colorScheme)
        XCTAssertEqual(AppAppearanceMode.light.colorScheme, .light)
        XCTAssertEqual(AppAppearanceMode.dark.colorScheme, .dark)

        let hostBundle = Bundle(for: AudioPlayerManager.self)
        XCTAssertEqual(hostBundle.infoDictionary?["CFBundleShortVersionString"] as? String, "1.2.1-rc")
        XCTAssertEqual(hostBundle.infoDictionary?["CFBundleVersion"] as? String, "16")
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

    @MainActor
    func testKeyboardTagAccessoryViewLayoutAndDismissControl() {
        let categories = InlineSpeechTagCategory.gemini38Categories
        let allTags = InlineSpeechTag.gemini38Tags

        // 校验分类与全量标记完整性、唯一性、尖括号格式，且一级分类名与二级标记名零重名
        XCTAssertEqual(categories.count, 6)
        XCTAssertEqual(allTags.count, 37)
        XCTAssertEqual(Set(allTags.map(\.tag)).count, allTags.count)
        XCTAssertEqual(Set(allTags.map(\.label)).count, allTags.count)
        let categoryTitles = Set(categories.map(\.title))
        let tagLabels = Set(allTags.map(\.label))
        XCTAssertTrue(categoryTitles.isDisjoint(with: tagLabels), "一级分类名与二级标记名不应重复: \(categoryTitles.intersection(tagLabels))")
        for item in allTags {
            XCTAssertFalse(item.label.isEmpty)
            XCTAssertFalse(item.label.contains("<") || item.label.contains(">"))
            XCTAssertTrue(item.tag.hasPrefix("<") && item.tag.hasSuffix(">"), "Invalid tag format: \(item.tag)")
        }
        let expectedCoreTags = [
            "<short pause>", "<long pause>", "<breath>", "<heavy breath>", "<exhales>", "<pant>", "<sigh>",
            "<phew>", "<whispers>", "<laugh>", "<chuckle>", "<giggle>", "<snicker>", "<hehe>", "<cackle>",
            "<gasp>", "<cough>", "<sneeze>", "<throat-clearing>", "<snort>", "<pff>", "<tsk>", "<yawn>",
            "<sob>", "<cry>", "<whimper>", "<groan>", "<moan>", "<grunt>",
            "<cheer>", "<shout>", "<scream>", "<shriek>", "<argh>", "<growl>", "<grr>", "<hiss>",
        ]
        for expected in expectedCoreTags {
            XCTAssertTrue(allTags.contains(where: { $0.tag == expected }), "Missing expected tag \(expected)")
        }

        var insertedTags: [String] = []
        var dismissCount = 0
        let accessory = KeyboardTagAccessoryView(
            categories: categories,
            onInsertTag: { insertedTags.append($0) },
            onDone: { dismissCount += 1 }
        )
        accessory.frame = CGRect(x: 0, y: 0, width: 393, height: 56)
        accessory.setNeedsLayout()
        accessory.layoutIfNeeded()

        XCTAssertEqual(accessory.intrinsicContentSize.height, 56)
        XCTAssertFalse(accessory.isOpaque)

        func collectButtons(in view: UIView) -> [UIButton] {
            var result: [UIButton] = []
            if let btn = view as? UIButton { result.append(btn) }
            for sub in view.subviews {
                result.append(contentsOf: collectButtons(in: sub))
            }
            return result
        }

        // 一级态：显示 6 个分类名 + 收起键盘按钮，左侧返回按钮隐藏
        let level1Buttons = collectButtons(in: accessory)
        let dismissButton = level1Buttons.first { $0.accessibilityIdentifier == "keyboard.dismiss" }
        let backButton = level1Buttons.first { $0.accessibilityIdentifier == "keyboard.back" }
        XCTAssertNotNil(dismissButton)
        XCTAssertNotNil(backButton)
        XCTAssertTrue(backButton?.isHidden == true)
        XCTAssertEqual(dismissButton?.accessibilityLabel, "收起键盘")
        XCTAssertNil(dismissButton?.configuration?.title)
        XCTAssertNotNil(dismissButton?.configuration?.image)

        let categoryButtons = level1Buttons.filter { $0.accessibilityIdentifier?.hasPrefix("keyboard.category.") == true }
        XCTAssertEqual(categoryButtons.count, categories.count)
        XCTAssertEqual(categoryButtons.compactMap { $0.configuration?.title }, categories.map(\.title))

        // 点击一级分类“笑声”，胶囊内原地切换为二级标记栏：最左出现返回键，最右收起键不变，中间仅显示纯中文标记名
        let laughterBtn = categoryButtons.first { $0.accessibilityIdentifier == "keyboard.category.laughter" }
        XCTAssertNotNil(laughterBtn)
        laughterBtn?.sendActions(for: .touchUpInside)
        accessory.layoutIfNeeded()

        XCTAssertFalse(backButton?.isHidden ?? true)
        XCTAssertFalse(dismissButton?.isHidden ?? true)
        let level2Buttons = collectButtons(in: accessory)
        let tagButtons = level2Buttons.filter { $0.accessibilityIdentifier?.hasPrefix("keyboard.tag.") == true }
        let expectedLaughterLabels = ["大笑", "轻笑", "咯咯笑", "窃笑", "呵呵笑", "嘎嘎笑"]
        XCTAssertEqual(tagButtons.compactMap { $0.configuration?.title }, expectedLaughterLabels)
        for btn in tagButtons {
            XCTAssertFalse(btn.configuration?.title?.contains("<") == true)
        }

        // 点击二级标记“大笑”与“呵呵笑”
        tagButtons.first?.sendActions(for: .touchUpInside)
        tagButtons.first(where: { $0.accessibilityIdentifier == "keyboard.tag.<hehe>" })?.sendActions(for: .touchUpInside)
        XCTAssertEqual(insertedTags, ["<laugh>", "<hehe>"])

        // 点击最左侧返回键，返回一级分类栏
        backButton?.sendActions(for: .touchUpInside)
        accessory.layoutIfNeeded()
        XCTAssertTrue(backButton?.isHidden == true)
        let restoredCategories = collectButtons(in: accessory).filter { $0.accessibilityIdentifier?.hasPrefix("keyboard.category.") == true }
        XCTAssertEqual(restoredCategories.count, categories.count)

        // 点击一级分类“呼吸”，验证超宽二级菜单支持从按钮上直接横滑且能滑到末尾的“松口气”“低语”
        let breathingBtn = restoredCategories.first { $0.accessibilityIdentifier == "keyboard.category.breathing" }
        XCTAssertNotNil(breathingBtn)
        breathingBtn?.sendActions(for: .touchUpInside)
        accessory.layoutIfNeeded()

        func findScrollView(in view: UIView) -> TagStripScrollView? {
            if let sv = view as? TagStripScrollView { return sv }
            for sub in view.subviews {
                if let found = findScrollView(in: sub) { return found }
            }
            return nil
        }

        let scrollView = findScrollView(in: accessory)
        XCTAssertNotNil(scrollView)
        if let scrollView {
            scrollView.layoutIfNeeded()
            XCTAssertTrue(scrollView.isScrollEnabled)
            XCTAssertTrue(scrollView.canCancelContentTouches)
            XCTAssertTrue(scrollView.alwaysBounceHorizontal)
            XCTAssertGreaterThan(scrollView.contentSize.width, scrollView.bounds.width)

            let breathingTags = collectButtons(in: scrollView).filter { $0.accessibilityIdentifier?.hasPrefix("keyboard.tag.") == true }
            XCTAssertEqual(breathingTags.map { $0.configuration?.title }, ["换气", "深呼吸", "呼气", "喘息", "叹气", "松口气", "低语"])
            for btn in breathingTags {
                XCTAssertTrue(scrollView.touchesShouldCancel(in: btn), "按钮上应允许取消触摸以启动横向滚动: \(btn.configuration?.title ?? "")")
            }

            // 模拟横滑到最右侧，验证“松口气”和“低语”完整进入可视区域
            let maxOffsetX = max(0, scrollView.contentSize.width + scrollView.contentInset.right - scrollView.bounds.width)
            XCTAssertGreaterThan(maxOffsetX, 20)
            scrollView.setContentOffset(CGPoint(x: maxOffsetX, y: 0), animated: false)
            scrollView.delegate?.scrollViewDidScroll?(scrollView)

            let visibleRect = CGRect(origin: scrollView.contentOffset, size: scrollView.bounds.size)
            if let phewBtn = breathingTags.first(where: { $0.accessibilityIdentifier == "keyboard.tag.<phew>" }),
               let whispersBtn = breathingTags.first(where: { $0.accessibilityIdentifier == "keyboard.tag.<whispers>" }) {
                let phewFrame = phewBtn.convert(phewBtn.bounds, to: scrollView)
                let whispersFrame = whispersBtn.convert(whispersBtn.bounds, to: scrollView)
                XCTAssertTrue(visibleRect.contains(phewFrame), "滑到右侧后“松口气”应完全可见")
                XCTAssertTrue(visibleRect.contains(whispersFrame), "滑到右侧后“低语”应完全可见")
            } else {
                XCTFail("缺少松口气或低语按钮")
            }
        }

        // 返回一级态后再测试收起按钮与紧凑模式
        backButton?.sendActions(for: .touchUpInside)
        accessory.layoutIfNeeded()

        dismissButton?.sendActions(for: .touchUpInside)
        XCTAssertEqual(dismissCount, 1)

        // 切换至无内联标记模式后，布局应正常收敛为紧凑收起胶囊
        let pillView = accessory.subviews.first { $0.accessibilityIdentifier == "keyboard.pill" }
        XCTAssertNotNil(pillView)
        XCTAssertGreaterThan(pillView?.frame.width ?? 0, 300)

        accessory.setTagsVisible(false)
        accessory.setNeedsLayout()
        accessory.layoutIfNeeded()
        XCTAssertLessThan(pillView?.frame.width ?? 999, 80)

        accessory.setTagsVisible(true)
        accessory.setNeedsLayout()
        accessory.layoutIfNeeded()
        XCTAssertGreaterThan(pillView?.frame.width ?? 0, 300)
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
        defaults.set(["UnknownVoice", "Sulafat", "sulafat", "Kore"], forKey: SonoraDefaultsKey.recentVoices)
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

    func testZIPArchiveRoundTripAndRejectsCorruptedOrUnsafePaths() throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent("zip_test_\(UUID().uuidString)", isDirectory: true)
        let source = root.appendingPathComponent("src", isDirectory: true)
        let extracted = root.appendingPathComponent("out", isDirectory: true)
        let archiveURL = root.appendingPathComponent("backup.zip")
        try fm.createDirectory(at: source.appendingPathComponent("中文目录/sub", isDirectory: true), withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: root) }

        let jsonPayload = Data(#"{"hello":"世界","items":[1,2,3,4,5,6,7,8,9,10]}"#.utf8)
        let wavPayload = AudioCodec.encodeWAV(pcmData: Data((0..<4800).map { UInt8($0 % 251) }))
        let tinyPayload = Data("ok".utf8)
        try jsonPayload.write(to: source.appendingPathComponent("manifest.json"))
        try wavPayload.write(to: source.appendingPathComponent("中文目录/sub/测试语音.wav"))
        try tinyPayload.write(to: source.appendingPathComponent("tiny.txt"))

        try ZIPArchive.createArchive(from: source, to: archiveURL)
        try ZIPArchive.extractArchive(at: archiveURL, to: extracted)

        XCTAssertEqual(try Data(contentsOf: extracted.appendingPathComponent("manifest.json")), jsonPayload)
        XCTAssertEqual(try Data(contentsOf: extracted.appendingPathComponent("中文目录/sub/测试语音.wav")), wavPayload)
        XCTAssertEqual(try Data(contentsOf: extracted.appendingPathComponent("tiny.txt")), tinyPayload)

        // 篡改 ZIP 内文件内容字节，应触发 CRC-32 或解压校验失败
        var tampered = try Data(contentsOf: archiveURL)
        let corruptIndex = min(45, tampered.count - 25)
        tampered[corruptIndex] ^= 0xFF
        let tamperedURL = root.appendingPathComponent("tampered.zip")
        try tampered.write(to: tamperedURL)
        XCTAssertThrowsError(try ZIPArchive.extractArchive(at: tamperedURL, to: root.appendingPathComponent("tampered_out")))

        // 构造含 "../evil.txt" 的路径穿越条目，应被拒绝
        let evilZipURL = root.appendingPathComponent("evil.zip")
        try Self.makeSingleEntryStoreZIP(entryName: "../evil.txt", content: Data("boom".utf8)).write(to: evilZipURL)
        do {
            try ZIPArchive.extractArchive(at: evilZipURL, to: root.appendingPathComponent("evil_out"))
            XCTFail("Expected unsafeEntryPath error")
        } catch let error as ZIPArchiveError {
            XCTAssertEqual(error, .unsafeEntryPath("../evil.txt"))
        }
    }

    @MainActor
    func testBackupExportOmitsAPIKeysByDefaultAndRestoresSettingsAndLibrary() async throws {
        let fm = FileManager.default
        let srcSuite = "backup_src_\(UUID().uuidString)"
        let dstSuite = "backup_dst_\(UUID().uuidString)"
        let srcDefaults = try XCTUnwrap(UserDefaults(suiteName: srcSuite))
        let dstDefaults = try XCTUnwrap(UserDefaults(suiteName: dstSuite))
        let workDir = fm.temporaryDirectory.appendingPathComponent("backup_roundtrip_\(UUID().uuidString)", isDirectory: true)
        let srcLibDir = workDir.appendingPathComponent("src_lib", isDirectory: true)
        let dstLibDir = workDir.appendingPathComponent("dst_lib", isDirectory: true)
        let outDir = workDir.appendingPathComponent("out", isDirectory: true)

        let srcState = AppState(defaults: srcDefaults, libraryStore: SpeechLibraryStore(baseDirectory: srcLibDir))
        let dstState = AppState(defaults: dstDefaults, libraryStore: SpeechLibraryStore(baseDirectory: dstLibDir))
        defer {
            for k in srcState.apiKeyStore.keys { try? srcState.apiKeyStore.delete(id: k.id) }
            for k in dstState.apiKeyStore.keys { try? dstState.apiKeyStore.delete(id: k.id) }
            srcDefaults.removePersistentDomain(forName: srcSuite)
            dstDefaults.removePersistentDomain(forName: dstSuite)
            try? fm.removeItem(at: workDir)
        }

        // 配置源数据：设置、主题、语气样板、最近音色、API 密钥（默认不导出）、2 条语音
        srcState.appearanceMode = .dark
        srcState.appTheme = .forestPaper
        srcState.customBaseURL = "https://proxy.example.org/gemini"
        srcState.exportFormat = .m4a
        srcState.autoSaveToLibrary = false
        srcState.audioPlayer.playbackRate = 1.5
        srcDefaults.set(20.0, forKey: SonoraDefaultsKey.readerFontSize)
        let customPreset = try XCTUnwrap(srcState.stylePresetStore.add(name: "有声书", instruction: "娓娓道来，节奏平稳"))

        let srcVM = SynthesizeViewModel(defaults: srcDefaults)
        srcVM.selectedModel = .pro25
        srcVM.selectedVoice = TTSVoice.voice(named: "Aoede")
        srcVM.selectedVoice = TTSVoice.voice(named: "Fenrir")
        srcVM.selectedLanguage = TTSLanguage.language(forCode: "zh-CN")

        _ = try srcState.apiKeyStore.addKey(label: "私密密钥", rawKey: "SECRET_\(UUID().uuidString)")
        let wav1 = AudioCodec.encodeWAV(pcmData: Data(repeating: 0x1A, count: 4800))
        let wav2 = AudioCodec.encodeWAV(pcmData: Data(repeating: 0x2B, count: 9600))
        let item1 = try srcState.libraryStore.saveNewSpeech(
            wavData: wav1, originalText: "第一条语音内容", model: .flash38, voice: TTSVoice.voice(named: "Fenrir"),
            languageDisplayName: "中文", styleInstruction: "自然", durationSeconds: 1.0, usedKeyLabel: "私密密钥", chunkCount: 1
        )
        let item2 = try srcState.libraryStore.saveNewSpeech(
            wavData: wav2, originalText: "第二条语音内容", model: .pro25, voice: TTSVoice.voice(named: "Aoede"),
            languageDisplayName: "中文", styleInstruction: nil, durationSeconds: 2.0, usedKeyLabel: "私密密钥", chunkCount: 1
        )

        let srcService = AppBackupService(appState: srcState, bundle: Bundle(for: AudioPlayerManager.self))
        XCTAssertFalse(srcService.defaultExportSelection.contains(APIKeyBackupModule.moduleID))
        XCTAssertTrue(srcService.defaultExportSelection.contains(SettingsBackupModule.moduleID))
        XCTAssertTrue(srcService.defaultExportSelection.contains(SpeechLibraryBackupModule.moduleID))
        XCTAssertTrue(srcService.defaultExportSelection.contains(CustomVoicesBackupModule.moduleID))

        let zipURL = try await srcService.exportBackup(selectedModuleIDs: srcService.defaultExportSelection, outputDirectory: outDir)
        XCTAssertTrue(fm.fileExists(atPath: zipURL.path))

        // 在目标端挂载 SynthesizeViewModel 验证恢复后实时刷新
        let dstVM = SynthesizeViewModel(defaults: dstDefaults)
        let dstService = AppBackupService(appState: dstState, bundle: Bundle(for: AudioPlayerManager.self))
        let report = try await dstService.inspectBackup(at: zipURL)
        defer { report.cleanup() }

        XCTAssertEqual(
            Set(report.supportedModules.map(\.id)),
            [SettingsBackupModule.moduleID, SpeechLibraryBackupModule.moduleID, CustomVoicesBackupModule.moduleID]
        )
        XCTAssertTrue(report.unsupportedModules.isEmpty)

        let restoreResult = try dstService.restoreBackup(
            from: report,
            selectedModuleIDs: Set(report.supportedModules.map(\.id)),
            strategy: .merge
        )
        XCTAssertEqual(restoreResult.results.count, 3)

        // 验证设置、主题与语气样板恢复
        XCTAssertEqual(dstState.appearanceMode, .dark)
        XCTAssertEqual(dstState.appTheme, .forestPaper)
        XCTAssertEqual(dstState.customBaseURL, "https://proxy.example.org/gemini")
        XCTAssertEqual(dstState.exportFormat, .m4a)
        XCTAssertFalse(dstState.autoSaveToLibrary)
        XCTAssertEqual(dstState.audioPlayer.playbackRate, 1.5)
        XCTAssertEqual(dstDefaults.double(forKey: SonoraDefaultsKey.readerFontSize), 20.0)
        XCTAssertTrue(dstState.stylePresetStore.presets.contains(where: { $0.id == customPreset.id }))

        // 等待主线程通知刷新 SynthesizeViewModel
        try await Task.sleep(for: .milliseconds(50))
        XCTAssertEqual(dstVM.selectedModel, .pro25)
        XCTAssertEqual(dstVM.selectedVoice.name, "Fenrir")
        XCTAssertEqual(dstVM.recentVoices(limit: 2).map(\.name), ["Fenrir", "Aoede"])
        XCTAssertEqual(dstVM.selectedLanguage.code, "zh-CN")

        // 默认未导出密钥，目标端密钥库保持为空
        XCTAssertTrue(dstState.apiKeyStore.keys.isEmpty)

        // 验证语音库元数据与音频字节完整恢复
        XCTAssertEqual(Set(dstState.libraryStore.items.map(\.id)), [item1.id, item2.id])
        let restored1 = try XCTUnwrap(dstState.libraryStore.items.first(where: { $0.id == item1.id }))
        let restored2 = try XCTUnwrap(dstState.libraryStore.items.first(where: { $0.id == item2.id }))
        XCTAssertEqual(try Data(contentsOf: dstState.libraryStore.audioURL(for: restored1)), wav1)
        XCTAssertEqual(try Data(contentsOf: dstState.libraryStore.audioURL(for: restored2)), wav2)
    }

    @MainActor
    func testBackupOptionalAPIKeysAndLibraryMergeVersusReplace() async throws {
        let fm = FileManager.default
        let srcSuite = "backup_keys_src_\(UUID().uuidString)"
        let dstSuite = "backup_keys_dst_\(UUID().uuidString)"
        let srcDefaults = try XCTUnwrap(UserDefaults(suiteName: srcSuite))
        let dstDefaults = try XCTUnwrap(UserDefaults(suiteName: dstSuite))
        let workDir = fm.temporaryDirectory.appendingPathComponent("backup_keys_\(UUID().uuidString)", isDirectory: true)
        let srcState = AppState(defaults: srcDefaults, libraryStore: SpeechLibraryStore(baseDirectory: workDir.appendingPathComponent("src_lib")))
        let dstState = AppState(defaults: dstDefaults, libraryStore: SpeechLibraryStore(baseDirectory: workDir.appendingPathComponent("dst_lib")))
        defer {
            for k in srcState.apiKeyStore.keys { try? srcState.apiKeyStore.delete(id: k.id) }
            for k in dstState.apiKeyStore.keys { try? dstState.apiKeyStore.delete(id: k.id) }
            srcDefaults.removePersistentDomain(forName: srcSuite)
            dstDefaults.removePersistentDomain(forName: dstSuite)
            try? fm.removeItem(at: workDir)
        }

        let sharedSecret = "KEY_SHARED_\(UUID().uuidString)"
        let backupOnlySecret = "KEY_BACKUP_\(UUID().uuidString)"
        let localOnlySecret = "KEY_LOCAL_\(UUID().uuidString)"

        _ = try srcState.apiKeyStore.addKey(label: "主力", rawKey: sharedSecret)
        let disabledKey = try srcState.apiKeyStore.addKey(label: "备用停用", rawKey: backupOnlySecret)
        srcState.apiKeyStore.toggleEnabled(id: disabledKey.id)

        let backupWav = AudioCodec.encodeWAV(pcmData: Data(repeating: 0x33, count: 4800))
        let backupItem = try srcState.libraryStore.saveNewSpeech(
            wavData: backupWav, originalText: "备份中的语音", model: .flash38, voice: .defaultVoice,
            languageDisplayName: "中文", styleInstruction: nil, durationSeconds: 1.0, usedKeyLabel: "主力", chunkCount: 1
        )

        // 目标端已有 1 条重复密钥 + 1 条本地独有密钥 + 1 条本地独有语音
        _ = try dstState.apiKeyStore.addKey(label: "本地同名", rawKey: sharedSecret)
        _ = try dstState.apiKeyStore.addKey(label: "本地独有", rawKey: localOnlySecret)
        let localWav = AudioCodec.encodeWAV(pcmData: Data(repeating: 0x44, count: 4800))
        let localItem = try dstState.libraryStore.saveNewSpeech(
            wavData: localWav, originalText: "本地独有语音", model: .flash38, voice: .defaultVoice,
            languageDisplayName: "中文", styleInstruction: nil, durationSeconds: 1.0, usedKeyLabel: "本地独有", chunkCount: 1
        )

        let srcService = AppBackupService(appState: srcState)
        let zipURL = try await srcService.exportBackup(
            selectedModuleIDs: [APIKeyBackupModule.moduleID, SpeechLibraryBackupModule.moduleID],
            outputDirectory: workDir.appendingPathComponent("out")
        )

        let dstService = AppBackupService(appState: dstState)
        let report = try await dstService.inspectBackup(at: zipURL)
        defer { report.cleanup() }

        // 1. 合并模式：保留本地独有项，跳过重复密钥，补齐缺失密钥与语音
        _ = try dstService.restoreBackup(
            from: report,
            selectedModuleIDs: [APIKeyBackupModule.moduleID, SpeechLibraryBackupModule.moduleID],
            strategy: .merge
        )
        XCTAssertEqual(dstState.apiKeyStore.keys.count, 3)
        let restoredDisabled = try XCTUnwrap(dstState.apiKeyStore.keys.first(where: { $0.label == "备用停用" }))
        XCTAssertFalse(restoredDisabled.isEnabled)
        XCTAssertEqual(dstState.apiKeyStore.secret(for: restoredDisabled.id), backupOnlySecret)
        XCTAssertEqual(Set(dstState.libraryStore.items.map(\.id)), [localItem.id, backupItem.id])

        // 2. 覆盖模式：目标端完全替换为备份内容，旧音频文件被清理
        let oldLocalAudioURL = dstState.libraryStore.audioURL(for: localItem)
        XCTAssertTrue(fm.fileExists(atPath: oldLocalAudioURL.path))
        _ = try dstService.restoreBackup(
            from: report,
            selectedModuleIDs: [APIKeyBackupModule.moduleID, SpeechLibraryBackupModule.moduleID],
            strategy: .replace
        )
        XCTAssertEqual(dstState.apiKeyStore.keys.map(\.label), ["主力", "备用停用"])
        XCTAssertEqual(dstState.libraryStore.items.map(\.id), [backupItem.id])
        XCTAssertFalse(fm.fileExists(atPath: oldLocalAudioURL.path))
    }

    @MainActor
    func testBackupForwardCompatibilitySkipsUnknownFutureModulesAndSupportsWrappedZip() async throws {
        let fm = FileManager.default
        let srcSuite = "backup_future_src_\(UUID().uuidString)"
        let dstSuite = "backup_future_dst_\(UUID().uuidString)"
        let srcDefaults = try XCTUnwrap(UserDefaults(suiteName: srcSuite))
        let dstDefaults = try XCTUnwrap(UserDefaults(suiteName: dstSuite))
        let workDir = fm.temporaryDirectory.appendingPathComponent("backup_future_\(UUID().uuidString)", isDirectory: true)
        let srcState = AppState(defaults: srcDefaults, libraryStore: SpeechLibraryStore(baseDirectory: workDir.appendingPathComponent("src_lib")))
        let dstState = AppState(defaults: dstDefaults, libraryStore: SpeechLibraryStore(baseDirectory: workDir.appendingPathComponent("dst_lib")))
        defer {
            srcDefaults.removePersistentDomain(forName: srcSuite)
            dstDefaults.removePersistentDomain(forName: dstSuite)
            try? fm.removeItem(at: workDir)
        }

        srcState.appearanceMode = .light
        let futureModule = MockFutureFeatureBackupModule()
        let futureService = AppBackupService(appState: srcState, additionalModules: [futureModule])
        let zipURL = try await futureService.exportBackup(
            selectedModuleIDs: [SettingsBackupModule.moduleID, futureModule.id],
            outputDirectory: workDir.appendingPathComponent("out")
        )

        // 旧版应用（未注册 futureModule）应能正常解析并恢复已知模块，同时优雅跳过未知模块
        let currentService = AppBackupService(appState: dstState)
        let report = try await currentService.inspectBackup(at: zipURL)
        defer { report.cleanup() }
        XCTAssertEqual(report.supportedModules.map(\.id), [SettingsBackupModule.moduleID])
        XCTAssertEqual(report.unsupportedModules.map(\.id), [futureModule.id])

        let restored = try currentService.restoreBackup(
            from: report,
            selectedModuleIDs: [SettingsBackupModule.moduleID],
            strategy: .merge
        )
        XCTAssertEqual(dstState.appearanceMode, .light)
        XCTAssertEqual(restored.skippedUnsupportedModules.map(\.id), [futureModule.id])

        // 模拟用户在电脑上解压后把外层目录重新打包成单层嵌套 ZIP，同样应可识别
        let nestedStage = workDir.appendingPathComponent("nested_stage/Sonora-Backup-Manual", isDirectory: true)
        try ZIPArchive.extractArchive(at: zipURL, to: nestedStage)
        let wrappedZipURL = workDir.appendingPathComponent("wrapped.zip")
        try ZIPArchive.createArchive(from: workDir.appendingPathComponent("nested_stage"), to: wrappedZipURL)

        let wrappedReport = try await currentService.inspectBackup(at: wrappedZipURL)
        defer { wrappedReport.cleanup() }
        XCTAssertEqual(wrappedReport.supportedModules.map(\.id), [SettingsBackupModule.moduleID])
        XCTAssertEqual(wrappedReport.unsupportedModules.map(\.id), [futureModule.id])
    }

    @MainActor
    func testLegacyGeminiTTSDefaultsMigrateToSonoraKeysWithoutDataLoss() throws {
        let suite = "legacy_migration_\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        let libDir = FileManager.default.temporaryDirectory.appendingPathComponent(suite, isDirectory: true)
        defer {
            defaults.removePersistentDomain(forName: suite)
            try? FileManager.default.removeItem(at: libDir)
        }

        // 模拟旧版 1.0.7 写入的所有 gemini_tts_* 偏好、语气样板与 API 密钥元数据
        defaults.set(AppAppearanceMode.dark.rawValue, forKey: "gemini_tts_appearance_mode")
        defaults.set("https://legacy.example.org/tts", forKey: "gemini_tts_custom_base_url")
        defaults.set(ExportAudioFormat.m4a.rawValue, forKey: "gemini_tts_export_format")
        defaults.set(false, forKey: "gemini_tts_auto_save_library")
        defaults.set(Float(1.5), forKey: "gemini_tts_playback_rate")
        defaults.set(19.0, forKey: "gemini_tts_reader_font_size")
        defaults.set(GeminiTTSModel.pro25.rawValue, forKey: "gemini_tts_selected_model")
        defaults.set("Aoede", forKey: "gemini_tts_selected_voice")
        defaults.set(["Aoede", "Fenrir"], forKey: "gemini_tts_recent_voices")
        defaults.set("zh-CN", forKey: "gemini_tts_selected_language")

        let legacyPreset = StylePreset(name: "旧版样板", instruction: "温和从容")
        defaults.set(try JSONEncoder().encode([legacyPreset]), forKey: "gemini_tts_style_presets_v1")

        let legacyKey = APIKeyItem(label: "旧版主力", rawKey: "LEGACY_SECRET_123456")
        defaults.set(try JSONEncoder().encode([legacyKey]), forKey: "gemini_tts_api_key_metadata_v1")

        // 初始化 AppState 与 SynthesizeViewModel 后，应无损读出并迁移至 sonora_* 键
        let appState = AppState(defaults: defaults, libraryStore: SpeechLibraryStore(baseDirectory: libDir))
        let vm = SynthesizeViewModel(defaults: defaults)

        XCTAssertEqual(appState.appearanceMode, .dark)
        XCTAssertEqual(appState.customBaseURL, "https://legacy.example.org/tts")
        XCTAssertEqual(appState.exportFormat, .m4a)
        XCTAssertFalse(appState.autoSaveToLibrary)
        XCTAssertEqual(appState.audioPlayer.playbackRate, 1.5)
        XCTAssertEqual(defaults.double(forKey: SonoraDefaultsKey.readerFontSize), 19.0)
        XCTAssertEqual(appState.stylePresetStore.presets, [legacyPreset])
        XCTAssertEqual(appState.apiKeyStore.keys.map(\.id), [legacyKey.id])
        XCTAssertEqual(vm.selectedModel, .pro25)
        XCTAssertEqual(vm.selectedVoice.name, "Aoede")
        XCTAssertEqual(vm.recentVoices(limit: 2).map(\.name), ["Aoede", "Fenrir"])
        XCTAssertEqual(vm.selectedLanguage.code, "zh-CN")

        // 新键已写入后，再次迁移不会覆盖新值
        appState.appearanceMode = .light
        SonoraDefaultsMigration.migrateIfNeeded(defaults: defaults)
        XCTAssertEqual(defaults.string(forKey: SonoraDefaultsKey.appearanceMode), AppAppearanceMode.light.rawValue)
    }

    @MainActor
    func testAppThemePersistenceAndPaletteSwitching() throws {
        let suite = "theme_test_\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        let libDir = FileManager.default.temporaryDirectory.appendingPathComponent(suite, isDirectory: true)
        let originalTheme = AppTheme.current
        defer {
            AppTheme.current = originalTheme
            defaults.removePersistentDomain(forName: suite)
            try? FileManager.default.removeItem(at: libDir)
        }

        XCTAssertEqual(AppTheme.tech.displayName, "科技")
        XCTAssertEqual(AppTheme.forestPaper.displayName, "森纸")
        XCTAssertFalse(AppTheme.tech.usesWarmPaperStyle)
        XCTAssertTrue(AppTheme.forestPaper.usesWarmPaperStyle)
        XCTAssertGreaterThan(AppTheme.forestPaper.palette.cardBorderWidth, AppTheme.tech.palette.cardBorderWidth)

        let state1 = AppState(defaults: defaults, libraryStore: SpeechLibraryStore(baseDirectory: libDir))
        XCTAssertEqual(state1.appTheme, .tech)
        XCTAssertEqual(AppTheme.current, .tech)

        state1.appTheme = .forestPaper
        XCTAssertEqual(AppTheme.current, .forestPaper)
        XCTAssertEqual(defaults.string(forKey: SonoraDefaultsKey.appTheme), AppTheme.forestPaper.rawValue)

        let state2 = AppState(defaults: defaults, libraryStore: SpeechLibraryStore(baseDirectory: libDir))
        XCTAssertEqual(state2.appTheme, .forestPaper)
    }

    @MainActor
    func testBackupDocumentPickerAndIncomingURLImport() async throws {
        // 1. 验证允许导入的文件类型包含标准 ZIP 与泛归档类型
        let allowed = BackupImportFileHelper.allowedBackupContentTypes
        XCTAssertTrue(allowed.contains(.zip))
        XCTAssertTrue(allowed.contains(.archive))

        // 2. 验证原生 UIDocumentPickerViewController 配置正确
        let picker = BackupDocumentPickerPresenter.shared.makePickerController()
        XCTAssertFalse(picker.allowsMultipleSelection)
        XCTAssertTrue(picker.delegate === BackupDocumentPickerPresenter.shared)

        // 3. 导出真实备份包，验证 stageLocalCopy、delegate 回调与外部「用 Sonora 打开」入口均可解析
        let suite = "import_picker_test_\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        let libDir = FileManager.default.temporaryDirectory.appendingPathComponent(suite, isDirectory: true)
        defer {
            defaults.removePersistentDomain(forName: suite)
            try? FileManager.default.removeItem(at: libDir)
        }

        let state = AppState(defaults: defaults, libraryStore: SpeechLibraryStore(baseDirectory: libDir))
        let backupService = AppBackupService(appState: state)
        let exportedURL = try await backupService.exportBackup(selectedModuleIDs: [SettingsBackupModule.moduleID])
        defer { try? FileManager.default.removeItem(at: exportedURL.deletingLastPathComponent()) }

        let stagedCopy = try BackupImportFileHelper.stageLocalCopy(from: exportedURL)
        defer { try? FileManager.default.removeItem(at: stagedCopy) }
        XCTAssertTrue(FileManager.default.fileExists(atPath: stagedCopy.path))
        XCTAssertNotEqual(stagedCopy.standardizedFileURL, exportedURL.standardizedFileURL)

        let report = try await backupService.inspectBackup(at: stagedCopy)
        defer { report.cleanup() }
        XCTAssertEqual(report.supportedModules.map(\.id), [SettingsBackupModule.moduleID])

        // 4. 验证从「文件」App 用 Sonora 打开备份包时，自动切至设置页并挂起临时副本
        state.selectedTab = .synthesize
        state.handleIncomingBackupURL(exportedURL)
        XCTAssertEqual(state.selectedTab, .settings)
        let pendingURL = try XCTUnwrap(state.pendingImportBackupURL)
        defer { try? FileManager.default.removeItem(at: pendingURL) }
        XCTAssertTrue(FileManager.default.fileExists(atPath: pendingURL.path))

        let incomingReport = try await backupService.inspectBackup(at: pendingURL)
        defer { incomingReport.cleanup() }
        XCTAssertEqual(incomingReport.supportedModules.map(\.id), [SettingsBackupModule.moduleID])
    }

    private static func makeSingleEntryStoreZIP(entryName: String, content: Data) -> Data {
        func appendLE<T: FixedWidthInteger>(_ data: inout Data, _ value: T) {
            var le = value.littleEndian
            Swift.withUnsafeBytes(of: &le) { data.append(contentsOf: $0) }
        }
        let nameData = Data(entryName.utf8)
        var out = Data()
        appendLE(&out, UInt32(0x04034B50))
        appendLE(&out, UInt16(20))
        appendLE(&out, UInt16(0x0800))
        appendLE(&out, UInt16(0))
        appendLE(&out, UInt16(0))
        appendLE(&out, UInt16(0))
        appendLE(&out, UInt32(0))
        appendLE(&out, UInt32(content.count))
        appendLE(&out, UInt32(content.count))
        appendLE(&out, UInt16(nameData.count))
        appendLE(&out, UInt16(0))
        out.append(nameData)
        out.append(content)

        let cdOffset = UInt32(out.count)
        var cd = Data()
        appendLE(&cd, UInt32(0x02014B50))
        appendLE(&cd, UInt16(20))
        appendLE(&cd, UInt16(20))
        appendLE(&cd, UInt16(0x0800))
        appendLE(&cd, UInt16(0))
        appendLE(&cd, UInt16(0))
        appendLE(&cd, UInt16(0))
        appendLE(&cd, UInt32(0))
        appendLE(&cd, UInt32(content.count))
        appendLE(&cd, UInt32(content.count))
        appendLE(&cd, UInt16(nameData.count))
        appendLE(&cd, UInt16(0))
        appendLE(&cd, UInt16(0))
        appendLE(&cd, UInt16(0))
        appendLE(&cd, UInt16(0))
        appendLE(&cd, UInt32(0))
        appendLE(&cd, UInt32(0))
        cd.append(nameData)
        out.append(cd)

        appendLE(&out, UInt32(0x06054B50))
        appendLE(&out, UInt16(0))
        appendLE(&out, UInt16(0))
        appendLE(&out, UInt16(1))
        appendLE(&out, UInt16(1))
        appendLE(&out, UInt32(cd.count))
        appendLE(&out, cdOffset)
        appendLE(&out, UInt16(0))
        return out
    }

    // MARK: - Voice Design, Voice Remixing & Custom Voices Tests

    func testVoicesAPIDesignAndRemixPayloads() {
        let designBody = GeminiTTSClient.buildCreateVoiceRequestBody(
            prompt: "温暖低沉的深夜电台男声",
            baseVoice: nil,
            displayName: "深夜漫谈",
            gender: "male",
            languageCode: "zh-CN",
            modelID: GeminiTTSModel.flash38.rawValue
        )
        XCTAssertEqual(designBody["store"] as? Bool, true)
        let designVoice = designBody["voice"] as? [String: Any]
        XCTAssertEqual(designVoice?["model"] as? String, "gemini-3.8-flash-tts")
        XCTAssertEqual(designVoice?["type"] as? String, "prompted")
        XCTAssertEqual(designVoice?["display_name"] as? String, "深夜漫谈")
        XCTAssertEqual(designVoice?["gender"] as? String, "male")
        XCTAssertEqual(designVoice?["language_code"] as? String, "zh-CN")
        let designPrompted = designVoice?["prompted"] as? [String: Any]
        XCTAssertEqual(designPrompted?["input"] as? String, "温暖低沉的深夜电台男声")
        XCTAssertNil(designPrompted?["base_voice"])

        let remixBody = GeminiTTSClient.buildCreateVoiceRequestBody(
            prompt: "音调压低并放慢语速",
            baseVoice: "voices/voice_base_001",
            displayName: "Kore 沉稳版"
        )
        let remixVoice = remixBody["voice"] as? [String: Any]
        let remixPrompted = remixVoice?["prompted"] as? [String: Any]
        XCTAssertEqual(remixPrompted?["base_voice"] as? String, "voice_base_001")
        XCTAssertEqual(remixPrompted?["input"] as? String, "音调压低并放慢语速")
        XCTAssertEqual(GeminiTTSClient.normalizedVoicePathID("  voices/voice_abc123  "), "voice_abc123")
    }

    func testVoicesAPIResponseParsingAndPreferredKeyOrdering() throws {
        let samplePCM = DecodedPCM(pcmData: Data(repeating: 0x05, count: 4800), sampleRate: 24000, channels: 1, bitsPerSample: 16)
        let sampleWAV = AudioCodec.mergeAndEncodeWAV(segments: [samplePCM]).wavData
        let responseObj: [String: Any] = [
            "id": "voice_design_987654",
            "type": "prompted",
            "model": "gemini-3.8-flash-tts",
            "display_name": "深夜漫谈",
            "gender": "male",
            "language_code": "zh-CN",
            "expire_time": "2027-06-01T12:00:00Z",
            "prompted": [
                "input": "温暖低沉的电台男声",
                "base_voice": "Kore",
            ],
            "sample_audio": [
                "mime_type": "audio/wav",
                "data": sampleWAV.base64EncodedString(),
            ],
        ]
        let data = try JSONSerialization.data(withJSONObject: responseObj)
        let keyA = APIKeyItem(id: UUID(), label: "Key A", rawKey: "AIzaSyTestKeyA12345", isEnabled: true)
        let keyB = APIKeyItem(id: UUID(), label: "Key B", rawKey: "AIzaSyTestKeyB67890", isEnabled: true)

        let parsed = try GeminiTTSClient.parseVoiceResourceResponse(data, usedKeyID: keyB.id, usedKeyLabel: keyB.label)
        XCTAssertEqual(parsed.id, "voice_design_987654")
        XCTAssertEqual(parsed.displayName, "深夜漫谈")
        XCTAssertEqual(parsed.promptInput, "温暖低沉的电台男声")
        XCTAssertEqual(parsed.baseVoice, "Kore")
        XCTAssertNotNil(parsed.expireTime)
        XCTAssertEqual(parsed.sampleAudioWAV, sampleWAV)

        let prioritized = GeminiTTSClient.prioritizedKeys([(keyA, "secretA"), (keyB, "secretB")], preferredKeyID: keyB.id)
        XCTAssertEqual(prioritized.first?.item.id, keyB.id)
        XCTAssertEqual(prioritized.last?.item.id, keyA.id)
    }

    @MainActor
    func testCustomVoiceStoreCRUDAndSearchAndSelectionResolution() throws {
        let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent("SonoraCustomVoiceStoreTest_\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let store = CustomVoiceStore(baseDirectory: tempDir)
        let samplePCM = DecodedPCM(pcmData: Data(repeating: 0x11, count: 4800), sampleRate: 24000, channels: 1, bitsPerSample: 16)
        let sampleWAV = AudioCodec.mergeAndEncodeWAV(segments: [samplePCM]).wavData

        let designed = try store.addVoice(
            remoteVoiceID: "voice_late_night_01",
            displayName: "深夜漫谈",
            sourceKind: .designed,
            prompt: "温暖低沉的深夜电台男声",
            sampleAudioData: sampleWAV
        )
        let remixed = try store.addVoice(
            remoteVoiceID: "voice_kore_remix_02",
            displayName: "柔和女播音",
            sourceKind: .remixed,
            prompt: "更温柔从容",
            baseVoiceID: "Kore",
            baseVoiceDisplayName: "Kore"
        )

        XCTAssertEqual(store.voices.count, 2)
        XCTAssertTrue(store.hasSampleAudio(for: designed))
        XCTAssertFalse(store.hasSampleAudio(for: remixed))

        // 搜索同时匹配名称、prompt 与 baseVoice
        XCTAssertEqual(store.filteredVoices(matching: "深夜").map(\.id), [designed.id])
        XCTAssertEqual(store.filteredVoices(matching: "Kore").map(\.id), [remixed.id])
        XCTAssertEqual(store.filteredVoices(matching: "voice_late_night_01").map(\.id), [designed.id])

        // 存储标识解析
        let resolvedCustom = store.resolveSelection(fromStorageToken: VoiceSelection.custom(designed).storageToken)
        XCTAssertEqual(resolvedCustom, .custom(designed))
        let resolvedPrebuilt = store.resolveSelection(fromStorageToken: "Puck")
        XCTAssertEqual(resolvedPrebuilt, .prebuilt(TTSVoice.voice(named: "Puck")))

        // 重命名并重新加载验证持久化
        store.rename(id: designed.id, newName: "夜话电台")
        let reloaded = CustomVoiceStore(baseDirectory: tempDir)
        XCTAssertEqual(reloaded.voice(withID: designed.id)?.displayName, "夜话电台")

        // 删除后同步清理本地试听 WAV
        let sampleURL = try XCTUnwrap(reloaded.sampleAudioURL(for: designed))
        XCTAssertTrue(FileManager.default.fileExists(atPath: sampleURL.path))
        reloaded.delete(id: designed.id)
        XCTAssertFalse(FileManager.default.fileExists(atPath: sampleURL.path))
        XCTAssertEqual(reloaded.voices.count, 1)
    }

    @MainActor
    func testSynthesizeViewModelCustomVoiceModelGuardAndMixedRecents() throws {
        let suiteName = "com.sonora.tests.customVoiceGuard.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent("SonoraVMCustomVoiceTest_\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let voiceStore = CustomVoiceStore(baseDirectory: tempDir)
        let custom = try voiceStore.addVoice(
            remoteVoiceID: "voice_guard_01",
            displayName: "知性纪录片",
            sourceKind: .designed,
            prompt: "纪录片旁白"
        )

        let vm = SynthesizeViewModel(defaults: defaults, customVoiceStore: voiceStore)
        vm.selectedModel = .flash25
        vm.selectVoice(.custom(custom))

        // 选用定制音色时自动切至 Gemini 3.8 Flash
        XCTAssertEqual(vm.selectedModel, .flash38)
        XCTAssertEqual(vm.selectedVoiceSelection, .custom(custom))

        // 混合最近音色首位应为刚选中的定制音色
        let recents = vm.recentVoiceSelections(limit: 4, customVoices: voiceStore.voices)
        XCTAssertEqual(recents.first, .custom(custom))
        XCTAssertEqual(recents.count, 4)

        // 手动切回非 3.8 模型时自动回退至官方预构建音色
        vm.selectModel(.flashPreview31)
        XCTAssertEqual(vm.selectedModel, .flashPreview31)
        XCTAssertFalse(vm.selectedVoiceSelection.isCustom)

        // 再次选中定制音色后删除该音色，应自动回退至默认官方音色
        vm.selectVoice(.custom(custom))
        voiceStore.delete(id: custom.id)
        vm.reconcileCustomVoices(voiceStore.voices)
        XCTAssertEqual(vm.selectedVoiceSelection, .prebuilt(.defaultVoice))
    }

    @MainActor
    func testCustomVoicesBackupExportAndRestoreMergeReplace() async throws {
        let srcSuite = "com.sonora.tests.backupCustomSrc.\(UUID().uuidString)"
        let dstSuite = "com.sonora.tests.backupCustomDst.\(UUID().uuidString)"
        let srcDefaults = try XCTUnwrap(UserDefaults(suiteName: srcSuite))
        let dstDefaults = try XCTUnwrap(UserDefaults(suiteName: dstSuite))
        defer {
            srcDefaults.removePersistentDomain(forName: srcSuite)
            dstDefaults.removePersistentDomain(forName: dstSuite)
        }

        let tempRoot = FileManager.default.temporaryDirectory.appendingPathComponent("SonoraCustomBackupTest_\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempRoot) }

        let srcVoices = CustomVoiceStore(baseDirectory: tempRoot.appendingPathComponent("src_voices", isDirectory: true))
        let dstVoices = CustomVoiceStore(baseDirectory: tempRoot.appendingPathComponent("dst_voices", isDirectory: true))
        let srcLib = SpeechLibraryStore(baseDirectory: tempRoot.appendingPathComponent("src_lib", isDirectory: true))
        let dstLib = SpeechLibraryStore(baseDirectory: tempRoot.appendingPathComponent("dst_lib", isDirectory: true))

        let srcState = AppState(defaults: srcDefaults, libraryStore: srcLib, customVoiceStore: srcVoices)
        let dstState = AppState(defaults: dstDefaults, libraryStore: dstLib, customVoiceStore: dstVoices)

        let samplePCM = DecodedPCM(pcmData: Data(repeating: 0x22, count: 4800), sampleRate: 24000, channels: 1, bitsPerSample: 16)
        let sampleWAV = AudioCodec.mergeAndEncodeWAV(segments: [samplePCM]).wavData

        let v1 = try srcVoices.addVoice(
            remoteVoiceID: "voice_backup_001",
            displayName: "备份音色一",
            sourceKind: .designed,
            prompt: "温柔讲故事",
            sampleAudioData: sampleWAV
        )
        _ = try dstVoices.addVoice(
            remoteVoiceID: "voice_existing_local",
            displayName: "本地已有音色",
            sourceKind: .imported
        )

        let srcVM = SynthesizeViewModel(defaults: srcDefaults, customVoiceStore: srcVoices)
        srcVM.selectVoice(.custom(v1))

        let srcService = AppBackupService(appState: srcState)
        let archiveURL = try await srcService.exportBackup(
            selectedModuleIDs: [CustomVoicesBackupModule.moduleID, SettingsBackupModule.moduleID],
            outputDirectory: tempRoot.appendingPathComponent("out", isDirectory: true)
        )

        let dstService = AppBackupService(appState: dstState)
        let report = try await dstService.inspectBackup(at: archiveURL)
        defer { report.cleanup() }
        XCTAssertTrue(report.supportedModules.contains(where: { $0.id == CustomVoicesBackupModule.moduleID && $0.itemCount == 1 }))

        // 合并模式：保留本地已有 + 导入备份音色与试听缓存
        _ = try dstService.restoreBackup(
            from: report,
            selectedModuleIDs: [CustomVoicesBackupModule.moduleID, SettingsBackupModule.moduleID],
            strategy: .merge
        )
        XCTAssertEqual(dstVoices.voices.count, 2)
        let restoredV1 = try XCTUnwrap(dstVoices.voice(withRemoteID: "voice_backup_001"))
        XCTAssertTrue(dstVoices.hasSampleAudio(for: restoredV1))
        XCTAssertEqual(dstDefaults.string(forKey: SonoraDefaultsKey.selectedVoice), VoiceSelection.custom(v1).storageToken)

        // 覆盖模式：仅保留备份中的音色
        _ = try dstService.restoreBackup(
            from: report,
            selectedModuleIDs: [CustomVoicesBackupModule.moduleID],
            strategy: .replace
        )
        XCTAssertEqual(dstVoices.voices.count, 1)
        XCTAssertEqual(dstVoices.voices.first?.remoteVoiceID, "voice_backup_001")
    }

    func testVoiceReplicationConsentCatalogAndIconConsistency() {
        XCTAssertEqual(VoiceReplicationConsentCatalog.statements.count, 30)
        XCTAssertEqual(Set(VoiceReplicationConsentCatalog.statements.map(\.languageCode)).count, 30)

        let devZH = VoiceReplicationConsentCatalog.statement(for: "zh-CN")
        XCTAssertEqual(devZH.statement, "我是此声音的拥有者并授权谷歌使用此声音创建语音合成模型")

        let devEN = VoiceReplicationConsentCatalog.statement(for: "en-US")
        XCTAssertEqual(devEN.statement, "I am the owner of this voice and I consent to Google using this voice to create a synthetic voice model.")

        let devJA = VoiceReplicationConsentCatalog.statement(for: "ja-JP")
        XCTAssertEqual(devJA.statement, "私はこの音声の所有者であり、Googleがこの音声を使用して音声合成モデルを作成することを承認します。")

        let devKO = VoiceReplicationConsentCatalog.statement(for: "ko-KR")
        XCTAssertEqual(devKO.statement, "나는 이 음성의 소유자이며 구글이 이 음성을 사용하여 음성 합성 모델을 생성할 것을 허용합니다.")

        XCTAssertTrue(VoiceReplicationConsentCatalog.defaultAuditionScript(for: "zh-CN").contains("声音复刻"))
        XCTAssertTrue(VoiceReplicationConsentCatalog.defaultAuditionScript(for: "en-US").lowercased().contains("replicated"))

        XCTAssertEqual(VoiceReplicationConsentCatalog.requiredSampleRateHz, 24_000)
        XCTAssertEqual(VoiceReplicationConsentCatalog.requiredBitDepth, 16)
        XCTAssertEqual(VoiceReplicationConsentCatalog.requiredChannelCount, 1)

        // 验证定制音色角标图标与创作入口卡片图标严格一致
        XCTAssertEqual(CustomVoiceSourceKind.designed.symbolName, "wand.and.stars")
        XCTAssertEqual(CustomVoiceSourceKind.remixed.symbolName, "tuningfork")
        XCTAssertEqual(CustomVoiceSourceKind.imported.symbolName, "square.and.arrow.down")
        XCTAssertEqual(CustomVoiceSourceKind.replicated.symbolName, "mic.badge.plus")
    }

    func testVoiceReplicationPayloadAndStatelessKeyResponseParsing() async throws {
        let sourceWAV = AudioCodec.encodeWAV(pcmData: Data(repeating: 0x11, count: 4800))
        let consentWAV = AudioCodec.encodeWAV(pcmData: Data(repeating: 0x22, count: 2400))

        // 1. 验证有状态与无状态请求体结构严格符合 Gemini Voices API 官方规范
        let statefulBody = GeminiTTSClient.buildCreateReplicatedVoiceRequestBody(
            sourceAudioWAV: sourceWAV,
            consentAudioWAV: consentWAV,
            displayName: "我的原声",
            storeRemotely: true
        )
        XCTAssertEqual(statefulBody["store"] as? Bool, true)
        let statefulVoice = try XCTUnwrap(statefulBody["voice"] as? [String: Any])
        XCTAssertEqual(statefulVoice["type"] as? String, "replicated")
        XCTAssertEqual(statefulVoice["model"] as? String, "gemini-3.8-flash-tts")
        XCTAssertEqual(statefulVoice["display_name"] as? String, "我的原声")
        let repPayload = try XCTUnwrap(statefulVoice["replicated"] as? [String: Any])
        let srcObj = try XCTUnwrap(repPayload["source_audio"] as? [String: Any])
        let conObj = try XCTUnwrap(repPayload["consent_audio"] as? [String: Any])
        XCTAssertEqual(srcObj["mime_type"] as? String, "audio/wav")
        XCTAssertEqual(srcObj["data"] as? String, sourceWAV.base64EncodedString())
        XCTAssertEqual(conObj["mime_type"] as? String, "audio/wav")
        XCTAssertEqual(conObj["data"] as? String, consentWAV.base64EncodedString())

        let statelessBody = GeminiTTSClient.buildCreateReplicatedVoiceRequestBody(
            sourceAudioWAV: sourceWAV,
            consentAudioWAV: consentWAV,
            displayName: nil,
            storeRemotely: false
        )
        XCTAssertEqual(statelessBody["store"] as? Bool, false)

        // 2. 验证解析 store=false 返回的 `key` (`voicekey_...`)，即使 `id` 为空字符串
        let keyID = UUID()
        let statelessJSON: [String: Any] = [
            "id": "",
            "key": "voicekey_ephemeral_xyz789",
            "type": "replicated",
            "model": "gemini-3.8-flash-tts",
            "expire_time": "2026-12-25T12:00:00Z",
        ]
        let statelessData = try JSONSerialization.data(withJSONObject: statelessJSON)
        let parsedStateless = try GeminiTTSClient.parseVoiceResourceResponse(
            statelessData,
            usedKeyID: keyID,
            usedKeyLabel: "主力 Key"
        )
        XCTAssertEqual(parsedStateless.id, "voicekey_ephemeral_xyz789")
        XCTAssertEqual(parsedStateless.type, "replicated")
        XCTAssertNotNil(parsedStateless.expireTime)

        // 3. 验证 createReplicatedVoice 网络发送与故障提示助手
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [MockFailoverURLProtocol.self]
        let session = URLSession(configuration: config)
        defer {
            session.invalidateAndCancel()
            MockFailoverURLProtocol.handler = nil
        }

        MockFailoverURLProtocol.handler = { request in
            XCTAssertEqual(request.httpMethod, "POST")
            XCTAssertTrue(request.url?.path.hasSuffix("/v1beta/voices") == true)
            let respObj: [String: Any] = [
                "id": "voice_replicated_live_001",
                "type": "replicated",
                "display_name": "我的原声",
                "model": "gemini-3.8-flash-tts",
            ]
            let data = try JSONSerialization.data(withJSONObject: respObj)
            return (HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!, data)
        }

        let client = GeminiTTSClient(session: session)
        let keyItem = APIKeyItem(label: "主力 Key", rawKey: "AIzaTestReplicationKey")
        let created = try await client.createReplicatedVoice(
            request: VoiceReplicationRequest(
                sourceAudioWAV: sourceWAV,
                consentAudioWAV: consentWAV,
                displayName: "我的原声",
                storeRemotely: true
            ),
            keys: [(keyItem, "AIzaTestReplicationKey")],
            baseURLString: GeminiTTSClient.defaultBaseURL
        )
        XCTAssertEqual(created.id, "voice_replicated_live_001")
        XCTAssertEqual(created.type, "replicated")

        XCTAssertNotNil(GeminiTTSClient.replicationFailureHint(for: "Consent flow failed: phrase mismatch"))
        XCTAssertNotNil(GeminiTTSClient.replicationFailureHint(for: "Audio contains SynthID watermark"))
        XCTAssertNotNil(GeminiTTSClient.replicationFailureHint(for: "Requires Paid Tier 1 billing"))
    }

    func testVoiceAudioProcessorAutoConversionAndManualTrimming() async throws {
        let tmpDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("SonoraVoiceAudioTest_\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tmpDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmpDir) }

        // 构造 4 秒 44.1kHz 双声道 16-bit 立体声正弦波 WAV（非官方格式，需自动重采样 + 转单声道）
        let srcSampleRate = 44_100
        let srcChannels = 2
        let durationSec = 4.0
        let totalFrames = Int(Double(srcSampleRate) * durationSec)
        var stereoPCM = Data(capacity: totalFrames * srcChannels * 2)
        for frame in 0..<totalFrames {
            let t = Double(frame) / Double(srcSampleRate)
            let sampleVal = Int16(sin(2.0 * .pi * 440.0 * t) * 14_000.0)
            var le = sampleVal.littleEndian
            withUnsafeBytes(of: &le) { bytes in
                stereoPCM.append(contentsOf: bytes) // L
                stereoPCM.append(contentsOf: bytes) // R
            }
        }
        let stereoWAV = AudioCodec.encodeWAV(
            pcmData: stereoPCM,
            sampleRate: srcSampleRate,
            channels: srcChannels,
            bitsPerSample: 16
        )
        let stereoURL = tmpDir.appendingPathComponent("stereo_44k.wav")
        try stereoWAV.write(to: stereoURL)

        // 1. 检查元信息与真实波形提取
        let info = try await VoiceAudioProcessor.inspectAudio(at: stereoURL, waveformBars: 64)
        XCTAssertEqual(info.duration, durationSec, accuracy: 0.1)
        XCTAssertEqual(info.originalSampleRate, 44_100, accuracy: 1.0)
        XCTAssertEqual(info.originalChannels, 2)
        XCTAssertTrue(info.needsConversion)
        XCTAssertEqual(info.waveformSamples.count, 64)
        XCTAssertTrue(info.waveformSamples.allSatisfy { $0 >= 0.05 && $0 <= 1.0 })

        // 2. 自动转换并手动裁剪 [1.0s, 3.0s] -> 必须输出 24kHz 16-bit 单声道 WAV，时长约 2.0s
        let trimmed = try await VoiceAudioProcessor.convertToReplicationWAV(
            sourceURL: stereoURL,
            trimStart: 1.0,
            trimEnd: 3.0,
            minimumDuration: 1.5
        )
        XCTAssertTrue(AudioCodec.isRIFFWAV(trimmed.wavData))
        let parsedTrimmed = try XCTUnwrap(AudioCodec.parseWAV(trimmed.wavData))
        XCTAssertEqual(parsedTrimmed.sampleRate, 24_000)
        XCTAssertEqual(parsedTrimmed.channels, 1)
        XCTAssertEqual(parsedTrimmed.bitsPerSample, 16)
        XCTAssertEqual(parsedTrimmed.durationSeconds, 2.0, accuracy: 0.15)
        XCTAssertEqual(trimmed.duration, 2.0, accuracy: 0.15)

        // 3. 验证 M4A (AAC) 压缩格式也能自动转换并裁剪为 24kHz 单声道 WAV
        let m4aCopies = try await AudioCodec.prepareBatchExportCopies(
            entries: [(stereoURL, "upload_sample")],
            format: .m4a
        )
        defer { ExportPayload(fileURLs: m4aCopies).removeCopies() }
        let m4aURL = try XCTUnwrap(m4aCopies.first)
        let m4aInfo = try await VoiceAudioProcessor.inspectAudio(at: m4aURL)
        XCTAssertTrue(m4aInfo.needsConversion)
        let m4aConverted = try await VoiceAudioProcessor.convertToReplicationWAV(
            sourceURL: m4aURL,
            trimStart: 0.5,
            trimEnd: 2.5,
            minimumDuration: 1.5
        )
        let parsedM4A = try XCTUnwrap(AudioCodec.parseWAV(m4aConverted.wavData))
        XCTAssertEqual(parsedM4A.sampleRate, 24_000)
        XCTAssertEqual(parsedM4A.channels, 1)
        XCTAssertEqual(parsedM4A.bitsPerSample, 16)
        XCTAssertEqual(parsedM4A.durationSeconds, 2.0, accuracy: 0.2)

        // 4. 裁剪过短时应拦截报错
        do {
            _ = try await VoiceAudioProcessor.convertToReplicationWAV(
                sourceURL: stereoURL,
                trimStart: 1.0,
                trimEnd: 1.4,
                minimumDuration: 1.5
            )
            XCTFail("Expected tooShort error for 0.4s trim")
        } catch let err as VoiceAudioProcessingError {
            if case .tooShort = err {
                // expected
            } else {
                XCTFail("Unexpected error: \(err)")
            }
        }
    }

    @MainActor
    func testCustomVoiceTagsIconsBackwardCompatibilityAndProfileUpdate() async throws {
        // 1. 验证向后兼容旧版不含 tags / customIconSymbol 的 JSON
        let legacyJSON = """
        {
          "id": "11111111-2222-3333-4444-555555555555",
          "remoteVoiceID": "voice_legacy_01",
          "displayName": "旧版音色",
          "sourceKind": "designed",
          "modelID": "gemini-3.8-flash-tts",
          "createdAt": "2026-12-17T00:00:00Z"
        }
        """.data(using: .utf8)!
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let decodedLegacy = try decoder.decode(CustomVoice.self, from: legacyJSON)
        XCTAssertEqual(decodedLegacy.displayName, "旧版音色")
        XCTAssertEqual(decodedLegacy.tags, [])
        XCTAssertNil(decodedLegacy.customIconSymbol)
        XCTAssertFalse(decodedLegacy.isStatelessKey)

        // 2. 验证声音复刻标签、自定义图标保存、标签搜索、编辑资料与无状态密钥标记
        let tempRoot = FileManager.default.temporaryDirectory
            .appendingPathComponent("SonoraProfileTagIconTest_\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempRoot) }

        let store = CustomVoiceStore(baseDirectory: tempRoot.appendingPathComponent("voices", isDirectory: true))
        let replicated = try store.addVoice(
            remoteVoiceID: "voicekey_local_7day_001",
            displayName: "我的播客声线",
            sourceKind: .replicated,
            tags: ["#本人声线", "播客", "温暖", "播客"],
            customIconSymbol: "mic.fill",
            customIconPaletteIndex: 2
        )

        XCTAssertTrue(replicated.isStatelessKey)
        XCTAssertEqual(replicated.tags, ["本人声线", "播客", "温暖"])
        XCTAssertEqual(replicated.customIconSymbol, "mic.fill")
        XCTAssertEqual(replicated.customIconPaletteIndex, 2)
        XCTAssertEqual(store.filteredVoices(matching: "播客").map(\.id), [replicated.id])

        store.updateProfile(
            id: replicated.id,
            displayName: "深夜电台原声",
            tags: ["电台", "低沉"],
            customIconSymbol: "radio.fill",
            customIconPaletteIndex: 4
        )
        let reloaded = CustomVoiceStore(baseDirectory: tempRoot.appendingPathComponent("voices", isDirectory: true))
        let updated = try XCTUnwrap(reloaded.voice(withID: replicated.id))
        XCTAssertEqual(updated.displayName, "深夜电台原声")
        XCTAssertEqual(updated.tags, ["电台", "低沉"])
        XCTAssertEqual(updated.customIconSymbol, "radio.fill")
        XCTAssertEqual(updated.customIconPaletteIndex, 4)
    }
}

@MainActor
private final class MockFutureFeatureBackupModule: BackupModule {
    let id = "future_pronunciation_dict"
    let displayName = "发音词典"
    let symbolName = "character.book.closed"
    let schemaVersion = 1
    let defaultExportSelected = true
    let isSensitive = false
    var hasExportableData: Bool { true }

    func currentSummary() -> String { "2 条词条" }

    func exportData(to moduleDirectory: URL) throws -> BackupModuleExportResult {
        try FileManager.default.createDirectory(at: moduleDirectory, withIntermediateDirectories: true)
        let data = Data(#"{"entries":[{"word":"Sonora","ipa":"səˈnɔːrə"}]}"#.utf8)
        try data.write(to: moduleDirectory.appendingPathComponent("dict.json"), options: .atomic)
        return BackupModuleExportResult(itemCount: 1, byteCount: Int64(data.count))
    }

    func inspectBackup(entry: BackupManifest.ModuleEntry, moduleDirectory: URL) throws -> BackupModuleInspection {
        BackupModuleInspection(
            id: id, displayName: displayName, symbolName: symbolName,
            summary: "\(entry.itemCount) 条词条", itemCount: entry.itemCount, byteCount: entry.byteCount, isSensitive: false
        )
    }

    func importData(entry: BackupManifest.ModuleEntry, moduleDirectory: URL, strategy: BackupImportStrategy) throws -> BackupModuleImportResult {
        BackupModuleImportResult(moduleID: id, displayName: displayName, summary: "发音词典 \(entry.itemCount) 条")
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
