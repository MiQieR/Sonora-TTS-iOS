import Foundation

struct TTSRequestPayload {
    let text: String
    let model: GeminiTTSModel
    let voiceIdentifier: String
    let voiceDisplayName: String
    let preferredKeyID: UUID?
    let language: TTSLanguage
    let styleInstruction: String

    init(
        text: String,
        model: GeminiTTSModel,
        voice: TTSVoice,
        language: TTSLanguage,
        styleInstruction: String
    ) {
        self.text = text
        self.model = model
        self.voiceIdentifier = voice.name
        self.voiceDisplayName = voice.name
        self.preferredKeyID = nil
        self.language = language
        self.styleInstruction = styleInstruction
    }

    init(
        text: String,
        model: GeminiTTSModel,
        voiceSelection: VoiceSelection,
        language: TTSLanguage,
        styleInstruction: String
    ) {
        self.text = text
        self.model = model
        self.voiceIdentifier = voiceSelection.apiVoiceIdentifier
        self.voiceDisplayName = voiceSelection.displayName
        self.preferredKeyID = voiceSelection.preferredKeyID
        self.language = language
        self.styleInstruction = styleInstruction
    }

    init(
        text: String,
        model: GeminiTTSModel,
        voiceIdentifier: String,
        voiceDisplayName: String? = nil,
        preferredKeyID: UUID? = nil,
        language: TTSLanguage = .auto,
        styleInstruction: String = ""
    ) {
        self.text = text
        self.model = model
        self.voiceIdentifier = voiceIdentifier
        self.voiceDisplayName = voiceDisplayName ?? voiceIdentifier
        self.preferredKeyID = preferredKeyID
        self.language = language
        self.styleInstruction = styleInstruction
    }
}

struct VoiceDesignRequest {
    let prompt: String
    let displayName: String?
    let gender: CustomVoiceGenderHint
    let languageCode: String?
    let modelID: String

    init(
        prompt: String,
        displayName: String? = nil,
        gender: CustomVoiceGenderHint = .unspecified,
        languageCode: String? = nil,
        modelID: String = GeminiTTSModel.flash38.rawValue
    ) {
        self.prompt = prompt
        self.displayName = displayName
        self.gender = gender
        self.languageCode = languageCode
        self.modelID = modelID
    }
}

struct VoiceRemixRequest {
    let baseVoiceIdentifier: String
    let prompt: String
    let displayName: String?
    let gender: CustomVoiceGenderHint
    let languageCode: String?
    let modelID: String

    init(
        baseVoiceIdentifier: String,
        prompt: String,
        displayName: String? = nil,
        gender: CustomVoiceGenderHint = .unspecified,
        languageCode: String? = nil,
        modelID: String = GeminiTTSModel.flash38.rawValue
    ) {
        self.baseVoiceIdentifier = baseVoiceIdentifier
        self.prompt = prompt
        self.displayName = displayName
        self.gender = gender
        self.languageCode = languageCode
        self.modelID = modelID
    }
}

struct VoiceReplicationRequest {
    let sourceAudioWAV: Data
    let consentAudioWAV: Data
    let displayName: String?
    /// `true` 为云端托管（`voice_...`，1年活跃续期）；`false` 为零云端留存无状态密钥（`voicekey_...`，固定7天有效）
    let storeRemotely: Bool
    let modelID: String

    init(
        sourceAudioWAV: Data,
        consentAudioWAV: Data,
        displayName: String? = nil,
        storeRemotely: Bool = true,
        modelID: String = GeminiTTSModel.flash38.rawValue
    ) {
        self.sourceAudioWAV = sourceAudioWAV
        self.consentAudioWAV = consentAudioWAV
        self.displayName = displayName
        self.storeRemotely = storeRemotely
        self.modelID = modelID
    }
}

struct RemoteVoiceResource {
    let id: String
    let type: String
    let model: String?
    let displayName: String?
    let gender: String?
    let languageCode: String?
    let promptInput: String?
    let baseVoice: String?
    let expireTime: Date?
    let sampleAudioWAV: Data?
    let usedKeyID: UUID
    let usedKeyLabel: String
}

struct TTSSynthesisOutput {
    let wavData: Data
    let durationSeconds: TimeInterval
    let usedKeyID: UUID
    let usedKeyLabel: String
    let chunkCount: Int
}

struct KeyAttemptReport: Sendable {
    let keyID: UUID
    let keyLabel: String
    let status: APIKeyStatus
    let message: String
}

enum GeminiTTSError: LocalizedError {
    case noEnabledKeys
    case emptyText
    case invalidBaseURL
    case httpError(statusCode: Int, message: String, keyStatus: APIKeyStatus)
    case emptyAudioResponse(String)
    case allKeysFailed([KeyAttemptReport])
    case cancelled

    var errorDescription: String? {
        switch self {
        case .noEnabledKeys:
            return "请先在“设置”中添加并启用至少一个 Gemini API Key。"
        case .emptyText:
            return "请输入要转换为语音的文本。"
        case .invalidBaseURL:
            return "API 服务器地址格式无效，请检查设置中的 Base URL。"
        case .httpError(let code, let message, _):
            return "HTTP \(code)：\(message)"
        case .emptyAudioResponse(let detail):
            return "模型未返回有效音频数据（\(detail)）。"
        case .allKeysFailed(let reports):
            let lines = reports.map { "• \($0.keyLabel)：\($0.message)" }.joined(separator: "\n")
            return "所有可用 API Key 均调用失败：\n\(lines)"
        case .cancelled:
            return "已取消语音生成。"
        }
    }
}

final class GeminiTTSClient {
    static let defaultBaseURL = "https://generativelanguage.googleapis.com"

    private let session: URLSession

    init(session: URLSession? = nil) {
        if let session {
            self.session = session
        } else {
            let config = URLSessionConfiguration.default
            config.timeoutIntervalForRequest = 120
            config.timeoutIntervalForResource = 240
            config.waitsForConnectivity = false
            self.session = URLSession(configuration: config)
        }
    }

    /// 合成长文本或短文本，自动在多 API Key 之间故障转移
    func synthesize(
        request: TTSRequestPayload,
        keys: [(item: APIKeyItem, secret: String)],
        baseURLString: String,
        onProgress: @escaping @Sendable (String) -> Void,
        onKeyAttempt: @escaping @Sendable (UUID, APIKeyStatus, String?) -> Void
    ) async throws -> TTSSynthesisOutput {
        let trimmedText = request.text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedText.isEmpty else { throw GeminiTTSError.emptyText }
        guard !keys.isEmpty else { throw GeminiTTSError.noEnabledKeys }

        guard let normalizedBase = Self.validatedBaseURL(baseURLString) else { throw GeminiTTSError.invalidBaseURL }

        let orderedKeys = Self.prioritizedKeys(keys, preferredKeyID: request.preferredKeyID)

        let chunks = TextChunker.split(trimmedText, maxCharacters: request.model.recommendedChunkLimit)
        var segments: [DecodedPCM] = []
        var lastUsedKey: APIKeyItem = orderedKeys[0].item

        // 维护当前优先 Key 索引：如果前一个 Key 在某一段失败并切换成功，后续分段直接复用健康的 Key
        var preferredKeyStartIndex = 0

        for (chunkIndex, chunkText) in chunks.enumerated() {
            try Task.checkCancellation()

            let rotatedKeys = Array(orderedKeys[preferredKeyStartIndex...]) + Array(orderedKeys[..<preferredKeyStartIndex])
            var chunkReports: [KeyAttemptReport] = []
            var chunkPCM: DecodedPCM?

            for (attemptOffset, candidate) in rotatedKeys.enumerated() {
                try Task.checkCancellation()

                if chunks.count > 1 {
                    onProgress("第 \(chunkIndex + 1)/\(chunks.count) 段 · \(candidate.item.label)")
                } else if attemptOffset > 0 {
                    onProgress("切换备用密钥 · \(candidate.item.label)")
                } else {
                    onProgress("正在合成 · \(candidate.item.label)")
                }

                do {
                    let pcm = try await synthesizeSingleChunk(
                        text: chunkText,
                        model: request.model,
                        voiceIdentifier: request.voiceIdentifier,
                        language: request.language,
                        styleInstruction: request.styleInstruction,
                        apiKey: candidate.secret,
                        baseURL: normalizedBase
                    )
                    try Task.checkCancellation()
                    chunkPCM = pcm
                    lastUsedKey = candidate.item
                    onKeyAttempt(candidate.item.id, .healthy, nil)

                    if let actualIdx = orderedKeys.firstIndex(where: { $0.item.id == candidate.item.id }) {
                        preferredKeyStartIndex = actualIdx
                    }
                    break
                } catch is CancellationError {
                    throw GeminiTTSError.cancelled
                } catch where Task.isCancelled {
                    throw GeminiTTSError.cancelled
                } catch let error as GeminiTTSError {
                    let (status, msg) = classify(error: error)
                    onKeyAttempt(candidate.item.id, status, msg)
                    chunkReports.append(KeyAttemptReport(
                        keyID: candidate.item.id,
                        keyLabel: candidate.item.label,
                        status: status,
                        message: msg
                    ))
                    // 自动尝试下一个 API Key
                    continue
                } catch {
                    let msg = error.localizedDescription
                    onKeyAttempt(candidate.item.id, .failed, msg)
                    chunkReports.append(KeyAttemptReport(
                        keyID: candidate.item.id,
                        keyLabel: candidate.item.label,
                        status: .failed,
                        message: msg
                    ))
                    continue
                }
            }

            guard let validPCM = chunkPCM else {
                throw GeminiTTSError.allKeysFailed(chunkReports)
            }
            segments.append(validPCM)
        }

        let merged = AudioCodec.mergeAndEncodeWAV(segments: segments)
        guard !merged.wavData.isEmpty else {
            throw GeminiTTSError.emptyAudioResponse("合并后的音频为空")
        }
        return TTSSynthesisOutput(
            wavData: merged.wavData,
            durationSeconds: merged.duration,
            usedKeyID: lastUsedKey.id,
            usedKeyLabel: lastUsedKey.label,
            chunkCount: chunks.count
        )
    }

    /// 免费测试单个 API Key 连通性（调用只读 GET /v1beta/models，不消耗 TTS 额度）
    func testAPIKey(_ apiKey: String, baseURLString: String) async -> (status: APIKeyStatus, message: String) {
        guard let base = Self.validatedBaseURL(baseURLString),
              let url = URL(string: "\(base)/v1beta/models?pageSize=1") else {
            return (.failed, GeminiTTSError.invalidBaseURL.localizedDescription)
        }
        var req = URLRequest(url: url)
        req.httpMethod = "GET"
        req.timeoutInterval = 15
        req.setValue(apiKey, forHTTPHeaderField: "x-goog-api-key")

        do {
            let (data, response) = try await session.data(for: req, delegate: EndpointRedirectPolicy.shared)
            guard let http = response as? HTTPURLResponse else {
                return (.failed, "无效的网络响应")
            }
            if (200...299).contains(http.statusCode) {
                return (.healthy, "密钥验证通过")
            }
            let apiMsg = extractErrorMessage(from: data) ?? "HTTP \(http.statusCode)"
            let status = mapHTTPStatus(http.statusCode, message: apiMsg)
            return (status, apiMsg)
        } catch {
            return (.failed, error.localizedDescription)
        }
    }

    // MARK: - Gemini Voices API (Voice Design / Voice Remixing / Get / Delete)

    static func normalizedVoicePathID(_ rawID: String) -> String {
        let trimmed = rawID.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.lowercased().hasPrefix("voices/") {
            return String(trimmed.dropFirst("voices/".count))
        }
        return trimmed
    }

    static func buildCreateVoiceRequestBody(
        prompt: String,
        baseVoice: String? = nil,
        displayName: String? = nil,
        gender: String? = nil,
        languageCode: String? = nil,
        modelID: String = GeminiTTSModel.flash38.rawValue
    ) -> [String: Any] {
        var promptedPayload: [String: Any] = [
            "input": prompt.trimmingCharacters(in: .whitespacesAndNewlines),
        ]
        if let base = baseVoice?.trimmingCharacters(in: .whitespacesAndNewlines), !base.isEmpty {
            promptedPayload["base_voice"] = normalizedVoicePathID(base)
        }

        var voiceObject: [String: Any] = [
            "model": modelID,
            "type": "prompted",
            "prompted": promptedPayload,
        ]
        if let name = displayName?.trimmingCharacters(in: .whitespacesAndNewlines), !name.isEmpty {
            voiceObject["display_name"] = name
        }
        if let gender = gender?.trimmingCharacters(in: .whitespacesAndNewlines), !gender.isEmpty {
            voiceObject["gender"] = gender
        }
        if let lang = languageCode?.trimmingCharacters(in: .whitespacesAndNewlines), !lang.isEmpty {
            voiceObject["language_code"] = lang
        }

        return [
            "store": true,
            "voice": voiceObject,
        ]
    }

    static func buildCreateReplicatedVoiceRequestBody(
        sourceAudioWAV: Data,
        consentAudioWAV: Data,
        displayName: String? = nil,
        storeRemotely: Bool = true,
        modelID: String = GeminiTTSModel.flash38.rawValue
    ) -> [String: Any] {
        var voiceObject: [String: Any] = [
            "model": modelID,
            "type": "replicated",
            "replicated": [
                "source_audio": [
                    "mime_type": "audio/wav",
                    "data": sourceAudioWAV.base64EncodedString(),
                ],
                "consent_audio": [
                    "mime_type": "audio/wav",
                    "data": consentAudioWAV.base64EncodedString(),
                ],
            ],
        ]
        if let name = displayName?.trimmingCharacters(in: .whitespacesAndNewlines), !name.isEmpty {
            voiceObject["display_name"] = name
        }
        return [
            "store": storeRemotely,
            "voice": voiceObject,
        ]
    }

    static func parseVoiceResourceResponse(
        _ data: Data,
        usedKeyID: UUID,
        usedKeyLabel: String
    ) throws -> RemoteVoiceResource {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw GeminiTTSError.emptyAudioResponse("音色响应 JSON 解析失败")
        }
        // 兼容直接返回 Voice 对象、外层包裹 {"voice": {...}}，以及 store=false 返回的 `key` (`voicekey_...`)
        let json = (root["voice"] as? [String: Any]) ?? root

        let rawID = [
            json["id"] as? String,
            json["key"] as? String,
            json["name"] as? String,
            root["id"] as? String,
            root["key"] as? String,
        ]
        .compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }
        .first(where: { !$0.isEmpty })

        guard let rawID else {
            throw GeminiTTSError.emptyAudioResponse("音色响应缺少 voice ID 或 voice key")
        }
        let voiceID = normalizedVoicePathID(rawID)

        let type = (json["type"] as? String) ?? "prompted"
        let model = json["model"] as? String
        let displayName = (json["display_name"] as? String) ?? (json["displayName"] as? String)
        let gender = json["gender"] as? String
        let languageCode = (json["language_code"] as? String) ?? (json["languageCode"] as? String)

        let prompted = json["prompted"] as? [String: Any]
        let promptInput = prompted?["input"] as? String
        let baseVoice = (prompted?["base_voice"] as? String) ?? (prompted?["baseVoice"] as? String)

        let expireTime: Date?
        if let rawExpire = (json["expire_time"] as? String) ?? (json["expireTime"] as? String) {
            let formatterWithFrac = ISO8601DateFormatter()
            formatterWithFrac.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
            let formatterPlain = ISO8601DateFormatter()
            formatterPlain.formatOptions = [.withInternetDateTime]
            expireTime = formatterWithFrac.date(from: rawExpire) ?? formatterPlain.date(from: rawExpire)
        } else {
            expireTime = nil
        }

        var sampleWAV: Data?
        let sampleObj = (json["sample_audio"] as? [String: Any])
            ?? (json["sampleAudio"] as? [String: Any])
            ?? (root["sample_audio"] as? [String: Any])
            ?? (root["sampleAudio"] as? [String: Any])
        if let sampleObj,
           let b64 = sampleObj["data"] as? String,
           let rawAudio = Data(base64Encoded: b64, options: .ignoreUnknownCharacters),
           !rawAudio.isEmpty {
            let mime = (sampleObj["mime_type"] as? String) ?? (sampleObj["mimeType"] as? String)
            if rawAudio.count >= 12,
               rawAudio.prefix(4) == Data("RIFF".utf8),
               rawAudio.subdata(in: 8..<12) == Data("WAVE".utf8) {
                sampleWAV = rawAudio
            } else {
                let pcm = AudioCodec.extractPCM(from: rawAudio, mimeType: mime)
                let encoded = AudioCodec.mergeAndEncodeWAV(segments: [pcm])
                if !encoded.wavData.isEmpty {
                    sampleWAV = encoded.wavData
                }
            }
        }

        return RemoteVoiceResource(
            id: voiceID,
            type: type,
            model: model,
            displayName: displayName,
            gender: gender,
            languageCode: languageCode,
            promptInput: promptInput,
            baseVoice: baseVoice,
            expireTime: expireTime,
            sampleAudioWAV: sampleWAV,
            usedKeyID: usedKeyID,
            usedKeyLabel: usedKeyLabel
        )
    }

    /// Voice Design：通过自然语言描述创建持久化音色（`POST /v1beta/voices`）
    func createDesignedVoice(
        request: VoiceDesignRequest,
        keys: [(item: APIKeyItem, secret: String)],
        baseURLString: String,
        onKeyAttempt: @escaping @Sendable (UUID, APIKeyStatus, String?) -> Void = { _, _, _ in }
    ) async throws -> RemoteVoiceResource {
        let prompt = request.prompt.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !prompt.isEmpty else { throw GeminiTTSError.emptyText }
        let body = Self.buildCreateVoiceRequestBody(
            prompt: prompt,
            baseVoice: nil,
            displayName: request.displayName,
            gender: request.gender.apiValue,
            languageCode: request.languageCode,
            modelID: request.modelID
        )
        return try await executeVoiceCreation(
            body: body,
            keys: keys,
            preferredKeyID: nil,
            baseURLString: baseURLString,
            onKeyAttempt: onKeyAttempt
        )
    }

    /// Voice Remixing：基于现有音色 + 相对微调指令创建独立持久化音色（`POST /v1beta/voices`）
    func createRemixedVoice(
        request: VoiceRemixRequest,
        keys: [(item: APIKeyItem, secret: String)],
        preferredKeyID: UUID? = nil,
        baseURLString: String,
        onKeyAttempt: @escaping @Sendable (UUID, APIKeyStatus, String?) -> Void = { _, _, _ in }
    ) async throws -> RemoteVoiceResource {
        let prompt = request.prompt.trimmingCharacters(in: .whitespacesAndNewlines)
        let base = Self.normalizedVoicePathID(request.baseVoiceIdentifier)
        guard !prompt.isEmpty, !base.isEmpty else { throw GeminiTTSError.emptyText }
        let body = Self.buildCreateVoiceRequestBody(
            prompt: prompt,
            baseVoice: base,
            displayName: request.displayName,
            gender: request.gender.apiValue,
            languageCode: request.languageCode,
            modelID: request.modelID
        )
        return try await executeVoiceCreation(
            body: body,
            keys: keys,
            preferredKeyID: preferredKeyID,
            baseURLString: baseURLString,
            onKeyAttempt: onKeyAttempt
        )
    }

    /// Voice Replication：通过参考音频 + 逐字授权声明音频克隆真实人声（`POST /v1beta/voices`，`type = "replicated"`）
    func createReplicatedVoice(
        request: VoiceReplicationRequest,
        keys: [(item: APIKeyItem, secret: String)],
        baseURLString: String,
        onKeyAttempt: @escaping @Sendable (UUID, APIKeyStatus, String?) -> Void = { _, _, _ in }
    ) async throws -> RemoteVoiceResource {
        guard !request.sourceAudioWAV.isEmpty, !request.consentAudioWAV.isEmpty else {
            throw GeminiTTSError.emptyAudioResponse("缺少参考音频或授权声明音频")
        }
        let body = Self.buildCreateReplicatedVoiceRequestBody(
            sourceAudioWAV: request.sourceAudioWAV,
            consentAudioWAV: request.consentAudioWAV,
            displayName: request.displayName,
            storeRemotely: request.storeRemotely,
            modelID: request.modelID
        )
        return try await executeVoiceCreation(
            body: body,
            keys: keys,
            preferredKeyID: nil,
            baseURLString: baseURLString,
            onKeyAttempt: onKeyAttempt
        )
    }

    /// 针对声音复刻常见校验失败返回简洁的中文排查建议
    static func replicationFailureHint(for rawError: String) -> String? {
        let lower = rawError.lowercased()
        if lower.contains("consent") || lower.contains("phrase") || lower.contains("verbatim") {
            return "提示：授权声明录音须一字不差地清晰朗读对应语言的 Gemini API 官方声明文本，请检查是否漏字、错字或环境噪声过大。"
        }
        if lower.contains("speaker") || lower.contains("match") || lower.contains("same") {
            return "提示：参考音频与授权声明须为同一位成年说话人在相似安静环境下录制。"
        }
        if lower.contains("watermark") || lower.contains("synthid") || lower.contains("c2pa") || lower.contains("synthetic") {
            return "提示：仅支持真实人声干声录音，AI 合成语音或含 SynthID / C2PA 水印的音频会被拒绝。"
        }
        if lower.contains("tier") || lower.contains("billing") || lower.contains("permission") || lower.contains("403") {
            return "提示：Gemini API 声音复刻要求 API Key 所属项目处于 Paid Tier 1 及以上计费层级。"
        }
        return nil
    }

    /// 获取已存储音色详情及 `sample_audio`（`GET /v1beta/voices/{voiceId}`）
    func fetchVoice(
        voiceID: String,
        keys: [(item: APIKeyItem, secret: String)],
        preferredKeyID: UUID? = nil,
        baseURLString: String,
        onKeyAttempt: @escaping @Sendable (UUID, APIKeyStatus, String?) -> Void = { _, _, _ in }
    ) async throws -> RemoteVoiceResource {
        guard !keys.isEmpty else { throw GeminiTTSError.noEnabledKeys }
        guard let normalizedBase = Self.validatedBaseURL(baseURLString) else {
            throw GeminiTTSError.invalidBaseURL
        }
        let cleanID = Self.normalizedVoicePathID(voiceID)
        guard !cleanID.isEmpty,
              let encodedID = cleanID.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed),
              let url = URL(string: "\(normalizedBase)/v1beta/voices/\(encodedID)") else {
            throw GeminiTTSError.invalidBaseURL
        }

        let orderedKeys = Self.prioritizedKeys(keys, preferredKeyID: preferredKeyID)
        var reports: [KeyAttemptReport] = []

        for candidate in orderedKeys {
            try Task.checkCancellation()
            do {
                let data = try await sendRequest(url: url, method: "GET", apiKey: candidate.secret, body: nil)
                let resource = try Self.parseVoiceResourceResponse(
                    data,
                    usedKeyID: candidate.item.id,
                    usedKeyLabel: candidate.item.label
                )
                onKeyAttempt(candidate.item.id, .healthy, nil)
                return resource
            } catch is CancellationError {
                throw GeminiTTSError.cancelled
            } catch where Task.isCancelled {
                throw GeminiTTSError.cancelled
            } catch let error as GeminiTTSError {
                let (status, msg) = classify(error: error)
                onKeyAttempt(candidate.item.id, status, msg)
                reports.append(KeyAttemptReport(
                    keyID: candidate.item.id,
                    keyLabel: candidate.item.label,
                    status: status,
                    message: msg
                ))
            } catch {
                let msg = error.localizedDescription
                onKeyAttempt(candidate.item.id, .failed, msg)
                reports.append(KeyAttemptReport(
                    keyID: candidate.item.id,
                    keyLabel: candidate.item.label,
                    status: .failed,
                    message: msg
                ))
            }
        }
        throw GeminiTTSError.allKeysFailed(reports)
    }

    /// 删除云端存储的定制音色（`DELETE /v1beta/voices/{voiceId}`）
    func deleteVoice(
        voiceID: String,
        keys: [(item: APIKeyItem, secret: String)],
        preferredKeyID: UUID? = nil,
        baseURLString: String
    ) async throws {
        guard !keys.isEmpty else { throw GeminiTTSError.noEnabledKeys }
        guard let normalizedBase = Self.validatedBaseURL(baseURLString) else {
            throw GeminiTTSError.invalidBaseURL
        }
        let cleanID = Self.normalizedVoicePathID(voiceID)
        guard !cleanID.isEmpty,
              let encodedID = cleanID.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed),
              let url = URL(string: "\(normalizedBase)/v1beta/voices/\(encodedID)") else {
            throw GeminiTTSError.invalidBaseURL
        }

        let orderedKeys = Self.prioritizedKeys(keys, preferredKeyID: preferredKeyID)
        var reports: [KeyAttemptReport] = []

        for candidate in orderedKeys {
            try Task.checkCancellation()
            do {
                _ = try await sendRequest(url: url, method: "DELETE", apiKey: candidate.secret, body: nil)
                return
            } catch is CancellationError {
                throw GeminiTTSError.cancelled
            } catch where Task.isCancelled {
                throw GeminiTTSError.cancelled
            } catch let error as GeminiTTSError {
                // 若返回 404，说明云端已不存在该音色，视为成功清理
                if case .httpError(let code, _, _) = error, code == 404 {
                    return
                }
                let (status, msg) = classify(error: error)
                reports.append(KeyAttemptReport(
                    keyID: candidate.item.id,
                    keyLabel: candidate.item.label,
                    status: status,
                    message: msg
                ))
            } catch {
                reports.append(KeyAttemptReport(
                    keyID: candidate.item.id,
                    keyLabel: candidate.item.label,
                    status: .failed,
                    message: error.localizedDescription
                ))
            }
        }
        throw GeminiTTSError.allKeysFailed(reports)
    }

    private func executeVoiceCreation(
        body: [String: Any],
        keys: [(item: APIKeyItem, secret: String)],
        preferredKeyID: UUID?,
        baseURLString: String,
        onKeyAttempt: @escaping @Sendable (UUID, APIKeyStatus, String?) -> Void
    ) async throws -> RemoteVoiceResource {
        guard !keys.isEmpty else { throw GeminiTTSError.noEnabledKeys }
        guard let normalizedBase = Self.validatedBaseURL(baseURLString),
              let url = URL(string: "\(normalizedBase)/v1beta/voices") else {
            throw GeminiTTSError.invalidBaseURL
        }

        let orderedKeys = Self.prioritizedKeys(keys, preferredKeyID: preferredKeyID)
        var reports: [KeyAttemptReport] = []

        for candidate in orderedKeys {
            try Task.checkCancellation()
            do {
                let data = try await sendJSONRequest(url: url, apiKey: candidate.secret, body: body)
                let resource = try Self.parseVoiceResourceResponse(
                    data,
                    usedKeyID: candidate.item.id,
                    usedKeyLabel: candidate.item.label
                )
                onKeyAttempt(candidate.item.id, .healthy, nil)
                return resource
            } catch is CancellationError {
                throw GeminiTTSError.cancelled
            } catch where Task.isCancelled {
                throw GeminiTTSError.cancelled
            } catch let error as GeminiTTSError {
                let (status, msg) = classify(error: error)
                onKeyAttempt(candidate.item.id, status, msg)
                reports.append(KeyAttemptReport(
                    keyID: candidate.item.id,
                    keyLabel: candidate.item.label,
                    status: status,
                    message: msg
                ))
            } catch {
                let msg = error.localizedDescription
                onKeyAttempt(candidate.item.id, .failed, msg)
                reports.append(KeyAttemptReport(
                    keyID: candidate.item.id,
                    keyLabel: candidate.item.label,
                    status: .failed,
                    message: msg
                ))
            }
        }
        throw GeminiTTSError.allKeysFailed(reports)
    }

    static func prioritizedKeys(
        _ keys: [(item: APIKeyItem, secret: String)],
        preferredKeyID: UUID?
    ) -> [(item: APIKeyItem, secret: String)] {
        guard let preferredKeyID,
              let index = keys.firstIndex(where: { $0.item.id == preferredKeyID }),
              index > 0 else {
            return keys
        }
        var reordered = keys
        let preferred = reordered.remove(at: index)
        reordered.insert(preferred, at: 0)
        return reordered
    }

    // MARK: - Single Chunk Protocol Routing (Supports all 5 official models)

    private func synthesizeSingleChunk(
        text: String,
        model: GeminiTTSModel,
        voiceIdentifier: String,
        language: TTSLanguage,
        styleInstruction: String,
        apiKey: String,
        baseURL: String
    ) async throws -> DecodedPCM {
        if model.isGemini38 {
            // 官方 Gemini Developer API 3.8 TTS 首选 Interactions API (/v1beta/interactions)
            do {
                return try await callInteractionsAPI(
                    text: text,
                    modelID: model.rawValue,
                    voiceIdentifier: voiceIdentifier,
                    language: language,
                    styleInstruction: styleInstruction,
                    apiKey: apiKey,
                    baseURL: baseURL
                )
            } catch let error as GeminiTTSError {
                // 若反代或旧网关不支持 /v1beta/interactions (404/405/501)，自动回退到 generateContent
                if case .httpError(let code, _, _) = error, [404, 405, 501].contains(code) {
                    return try await callGenerateContentAPI(
                        text: text,
                        modelID: model.rawValue,
                        isGemini38: true,
                        voiceIdentifier: voiceIdentifier,
                        language: language,
                        styleInstruction: styleInstruction,
                        apiKey: apiKey,
                        baseURL: baseURL
                    )
                }
                throw error
            }
        } else {
            // Gemini 3.1 / 2.5 系列使用 generateContent API
            do {
                return try await callGenerateContentAPI(
                    text: text,
                    modelID: model.rawValue,
                    isGemini38: false,
                    voiceIdentifier: voiceIdentifier,
                    language: language,
                    styleInstruction: styleInstruction,
                    apiKey: apiKey,
                    baseURL: baseURL
                )
            } catch let error as GeminiTTSError {
                // 若 2.5 preview 名称返回 404，自动尝试正式别名 (gemini-2.5-pro-tts / gemini-2.5-flash-tts)
                if case .httpError(let code, _, _) = error, code == 404, let fallbackID = model.fallbackModelID {
                    return try await callGenerateContentAPI(
                        text: text,
                        modelID: fallbackID,
                        isGemini38: false,
                        voiceIdentifier: voiceIdentifier,
                        language: language,
                        styleInstruction: styleInstruction,
                        apiKey: apiKey,
                        baseURL: baseURL
                    )
                }
                throw error
            }
        }
    }

    // MARK: - Gemini 3.8 Interactions API

    static func buildInteractionsRequestBody(
        text: String,
        modelID: String,
        voiceName: String,
        language: TTSLanguage,
        styleInstruction: String
    ) -> [String: Any] {
        var contentItem: [String: Any] = [
            "type": "text",
            "text": text,
        ]

        let combinedStyle = composeStyleInstruction(language: language, customStyle: styleInstruction)
        if !combinedStyle.isEmpty {
            contentItem["annotations"] = [
                [
                    "type": "speech_metadata",
                    "style": combinedStyle,
                ]
            ]
        }

        return [
            "model": modelID,
            "input": [
                [
                    "type": "user_input",
                    "content": [contentItem],
                ]
            ],
            "response_format": [
                "type": "audio",
            ],
            "generation_config": [
                "speech_config": [
                    ["voice": voiceName],
                ]
            ],
        ]
    }

    private func callInteractionsAPI(
        text: String,
        modelID: String,
        voiceIdentifier: String,
        language: TTSLanguage,
        styleInstruction: String,
        apiKey: String,
        baseURL: String
    ) async throws -> DecodedPCM {
        guard let url = URL(string: "\(baseURL)/v1beta/interactions") else {
            throw GeminiTTSError.invalidBaseURL
        }
        let body = Self.buildInteractionsRequestBody(
            text: text,
            modelID: modelID,
            voiceName: voiceIdentifier,
            language: language,
            styleInstruction: styleInstruction
        )
        let data = try await sendJSONRequest(url: url, apiKey: apiKey, body: body)
        return try Self.parseInteractionsAudioResponse(data)
    }

    static func parseInteractionsAudioResponse(_ data: Data) throws -> DecodedPCM {
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw GeminiTTSError.emptyAudioResponse("响应 JSON 解析失败")
        }

        // 1. 标准 REST 结构: steps[].content[] where type == "audio"
        if let steps = json["steps"] as? [[String: Any]] {
            for step in steps.reversed() {
                if let contents = step["content"] as? [[String: Any]] {
                    for part in contents.reversed() {
                        if let type = part["type"] as? String, type == "audio",
                           let b64 = part["data"] as? String,
                           let audioData = Data(base64Encoded: b64) {
                            let mime = part["mime_type"] as? String ?? part["mimeType"] as? String
                            return AudioCodec.extractPCM(from: audioData, mimeType: mime)
                        }
                    }
                }
            }
        }

        // 2. 兼容 outputs[] 扁平结构
        if let outputs = json["outputs"] as? [[String: Any]] {
            for part in outputs.reversed() {
                if let type = part["type"] as? String, type == "audio",
                   let b64 = part["data"] as? String,
                   let audioData = Data(base64Encoded: b64) {
                    let mime = part["mime_type"] as? String ?? part["mimeType"] as? String
                    return AudioCodec.extractPCM(from: audioData, mimeType: mime)
                }
            }
        }

        // 3. 兼容某些反代返回 generateContent 形状
        if let fallback = try? parseGenerateContentAudioResponse(data) {
            return fallback
        }

        throw GeminiTTSError.emptyAudioResponse("Interactions 响应中未包含音频块")
    }

    // MARK: - GenerateContent API (Gemini 3.1 / 2.5 & 3.8 fallback)

    static func buildGenerateContentRequestBody(
        text: String,
        isGemini38: Bool,
        voiceName: String,
        language: TTSLanguage,
        styleInstruction: String
    ) -> [String: Any] {
        let combinedStyle = composeStyleInstruction(language: language, customStyle: styleInstruction)

        if isGemini38 {
            var part: [String: Any] = ["text": text]
            if !combinedStyle.isEmpty {
                part["speechMetadata"] = ["style": combinedStyle]
            }
            return [
                "contents": [
                    [
                        "role": "user",
                        "parts": [part],
                    ]
                ],
                "generationConfig": [
                    "responseModalities": ["AUDIO"],
                    "speechConfig": [
                        "voiceConfig": [
                            "voice": voiceName,
                        ]
                    ],
                ],
            ]
        } else {
            // Gemini 3.1 / 2.5: 采用 prebuiltVoiceConfig；若用户指定语言或风格则附简明导演指令
            let finalText: String
            if combinedStyle.isEmpty {
                finalText = text
            } else {
                finalText = "Read the following text aloud (\(combinedStyle)):\n\(text)"
            }
            return [
                "contents": [
                    [
                        "parts": [
                            ["text": finalText]
                        ]
                    ]
                ],
                "generationConfig": [
                    "responseModalities": ["AUDIO"],
                    "speechConfig": [
                        "voiceConfig": [
                            "prebuiltVoiceConfig": [
                                "voiceName": voiceName,
                            ]
                        ]
                    ],
                ],
            ]
        }
    }

    private func callGenerateContentAPI(
        text: String,
        modelID: String,
        isGemini38: Bool,
        voiceIdentifier: String,
        language: TTSLanguage,
        styleInstruction: String,
        apiKey: String,
        baseURL: String
    ) async throws -> DecodedPCM {
        guard let url = URL(string: "\(baseURL)/v1beta/models/\(modelID):generateContent") else {
            throw GeminiTTSError.invalidBaseURL
        }
        let body = Self.buildGenerateContentRequestBody(
            text: text,
            isGemini38: isGemini38,
            voiceName: voiceIdentifier,
            language: language,
            styleInstruction: styleInstruction
        )
        let data = try await sendJSONRequest(url: url, apiKey: apiKey, body: body)
        return try Self.parseGenerateContentAudioResponse(data)
    }

    static func parseGenerateContentAudioResponse(_ data: Data) throws -> DecodedPCM {
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let candidates = json["candidates"] as? [[String: Any]] else {
            throw GeminiTTSError.emptyAudioResponse("未返回 candidates")
        }

        for candidate in candidates {
            if let content = candidate["content"] as? [String: Any],
               let parts = content["parts"] as? [[String: Any]] {
                for part in parts {
                    if let inlineData = (part["inlineData"] as? [String: Any]) ?? (part["inline_data"] as? [String: Any]),
                       let b64 = inlineData["data"] as? String,
                       let audioData = Data(base64Encoded: b64) {
                        let mime = inlineData["mimeType"] as? String ?? inlineData["mime_type"] as? String
                        return AudioCodec.extractPCM(from: audioData, mimeType: mime)
                    }
                }
            }
        }

        if let first = candidates.first, let reason = first["finishReason"] as? String {
            throw GeminiTTSError.emptyAudioResponse("finishReason: \(reason)")
        }
        throw GeminiTTSError.emptyAudioResponse("响应中未包含 inlineData 音频")
    }

    // MARK: - Networking Helpers

    private func sendJSONRequest(url: URL, apiKey: String, body: [String: Any]) async throws -> Data {
        try await sendRequest(url: url, method: "POST", apiKey: apiKey, body: body)
    }

    private func sendRequest(url: URL, method: String, apiKey: String, body: [String: Any]?) async throws -> Data {
        var req = URLRequest(url: url)
        req.httpMethod = method
        req.setValue(apiKey, forHTTPHeaderField: "x-goog-api-key")
        if let body {
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
            req.httpBody = try JSONSerialization.data(withJSONObject: body)
        }

        let (data, response) = try await session.data(for: req, delegate: EndpointRedirectPolicy.shared)
        guard let http = response as? HTTPURLResponse else {
            throw GeminiTTSError.httpError(statusCode: 0, message: "无效的网络响应", keyStatus: .failed)
        }
        guard (200...299).contains(http.statusCode) else {
            let msg = extractErrorMessage(from: data) ?? HTTPURLResponse.localizedString(forStatusCode: http.statusCode)
            let keyStatus = mapHTTPStatus(http.statusCode, message: msg)
            throw GeminiTTSError.httpError(statusCode: http.statusCode, message: msg, keyStatus: keyStatus)
        }
        return data
    }

    private func extractErrorMessage(from data: Data) -> String? {
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            let raw = String(data: data, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines)
            return raw?.isEmpty == false ? String(raw!.prefix(160)) : nil
        }
        if let errObj = json["error"] as? [String: Any], let msg = errObj["message"] as? String {
            return msg
        }
        if let msg = json["message"] as? String {
            return msg
        }
        return nil
    }

    private func mapHTTPStatus(_ code: Int, message: String) -> APIKeyStatus {
        let lower = message.lowercased()
        if code == 429 || lower.contains("quota") || lower.contains("rate limit") || lower.contains("resource_exhausted") {
            return .rateLimited
        }
        if code == 401 || code == 403 || lower.contains("api key not valid") || lower.contains("permission denied") {
            return .invalid
        }
        return .failed
    }

    private func classify(error: GeminiTTSError) -> (APIKeyStatus, String) {
        switch error {
        case .httpError(let code, let message, let keyStatus):
            return (keyStatus, "HTTP \(code): \(message)")
        case .emptyAudioResponse(let detail):
            return (.failed, detail)
        default:
            return (.failed, error.localizedDescription)
        }
    }

    static func composeStyleInstruction(language: TTSLanguage, customStyle: String) -> String {
        var parts: [String] = []
        if !language.isAuto && !language.promptDescriptor.isEmpty {
            parts.append("Speak in \(language.promptDescriptor)")
        }
        let trimmedStyle = customStyle.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedStyle.isEmpty {
            parts.append(trimmedStyle)
        }
        return parts.joined(separator: ", ")
    }

    static func validatedBaseURL(_ raw: String) -> String? {
        let value = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = URL(string: value, encodingInvalidCharacters: false),
              let parts = URLComponents(url: url, resolvingAgainstBaseURL: false),
              parts.scheme?.lowercased() == "https", let host = parts.host, !host.isEmpty,
              parts.user == nil, parts.password == nil, parts.query == nil, parts.fragment == nil
        else { return nil }
        return String(value.reversed().drop(while: { $0 == "/" }).reversed())
    }
}

final class EndpointRedirectPolicy: NSObject, URLSessionTaskDelegate {
    static let shared = EndpointRedirectPolicy()

    static func allows(from original: URL?, to target: URL?) -> Bool {
        guard let original, let target, let host = original.host,
              original.scheme?.lowercased() == "https", target.scheme?.lowercased() == "https",
              target.user == nil, target.password == nil else { return false }
        return host.lowercased() == target.host?.lowercased() && (original.port ?? 443) == (target.port ?? 443)
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
        completionHandler(Self.allows(from: task.originalRequest?.url, to: request.url) ? request : nil)
    }
}
