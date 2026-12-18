import AVFoundation
import Foundation

/// 声音复刻原生麦克风录音器：直录 24kHz · 16-bit 线性 PCM 单声道 WAV，并实时输出电平波形与计时
@MainActor
final class VoiceAudioRecorder: NSObject, ObservableObject {
    @Published private(set) var isRecording: Bool = false
    @Published private(set) var elapsedTime: TimeInterval = 0
    @Published private(set) var liveLevels: [Float] = []
    @Published private(set) var permissionDenied: Bool = false
    @Published private(set) var errorMessage: String?

    private var recorder: AVAudioRecorder?
    private var meterTimer: Timer?
    private var recordingURL: URL?
    private var maxDurationLimit: TimeInterval = 60
    private var autoStopHandler: ((URL) -> Void)?

    private static let maxVisibleBars = 44

    /// 请求麦克风权限并开始录制 24kHz 16-bit 单声道 WAV
    func startRecording(
        maxDuration: TimeInterval = VoiceReplicationConsentCatalog.maximumReferenceSeconds,
        onAutoStop: ((URL) -> Void)? = nil
    ) async -> Bool {
        errorMessage = nil
        permissionDenied = false

        let granted = await requestMicrophonePermission()
        guard granted else {
            permissionDenied = true
            errorMessage = "未获得麦克风权限，请在系统设置中允许 Sonora 访问麦克风。"
            return false
        }

        stopInternal(deleteFile: true)

        do {
            try configureRecordingSession()
            let fileURL = FileManager.default.temporaryDirectory
                .appendingPathComponent("Sonora_VoiceRec_\(UUID().uuidString).wav")

            let settings: [String: Any] = [
                AVFormatIDKey: kAudioFormatLinearPCM,
                AVSampleRateKey: VoiceReplicationConsentCatalog.requiredSampleRateHz,
                AVNumberOfChannelsKey: VoiceReplicationConsentCatalog.requiredChannelCount,
                AVLinearPCMBitDepthKey: VoiceReplicationConsentCatalog.requiredBitDepth,
                AVLinearPCMIsFloatKey: false,
                AVLinearPCMIsBigEndianKey: false,
            ]

            let newRecorder = try AVAudioRecorder(url: fileURL, settings: settings)
            newRecorder.delegate = self
            newRecorder.isMeteringEnabled = true

            guard newRecorder.prepareToRecord(), newRecorder.record() else {
                throw NSError(
                    domain: "VoiceAudioRecorder",
                    code: 1,
                    userInfo: [NSLocalizedDescriptionKey: "无法启动麦克风录音，请重试。"]
                )
            }

            recorder = newRecorder
            recordingURL = fileURL
            maxDurationLimit = maxDuration
            autoStopHandler = onAutoStop
            elapsedTime = 0
            liveLevels = []
            isRecording = true
            startMeterTimer()
            return true
        } catch {
            errorMessage = "录音启动失败：\(error.localizedDescription)"
            stopInternal(deleteFile: true)
            return false
        }
    }

    /// 停止录制并返回本地 WAV 临时文件 URL
    func stopRecording() -> URL? {
        guard isRecording else { return nil }
        let finishedURL = recordingURL
        stopInternal(deleteFile: false)
        return finishedURL
    }

    /// 取消录制并清理临时录音文件
    func cancelRecording() {
        stopInternal(deleteFile: true)
    }

    // MARK: - Private

    private func requestMicrophonePermission() async -> Bool {
        switch AVAudioApplication.shared.recordPermission {
        case .granted:
            return true
        case .denied:
            return false
        case .undetermined:
            return await AVAudioApplication.requestRecordPermission()
        @unknown default:
            return await AVAudioApplication.requestRecordPermission()
        }
    }

    private func configureRecordingSession() throws {
        let session = AVAudioSession.sharedInstance()
        do {
            try session.setCategory(.playAndRecord, mode: .default, options: [.defaultToSpeaker, .allowBluetooth])
        } catch {
            do {
                try session.setCategory(.playAndRecord, mode: .default, options: [.defaultToSpeaker])
            } catch {
                try session.setCategory(.playAndRecord)
            }
        }
        try session.setActive(true)
    }

    private func startMeterTimer() {
        meterTimer?.invalidate()
        meterTimer = Timer.scheduledTimer(withTimeInterval: 0.06, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self, let recorder = self.recorder, recorder.isRecording else { return }
                recorder.updateMeters()
                self.elapsedTime = recorder.currentTime

                let power = recorder.averagePower(forChannel: 0) // -160...0 dB
                let minDb: Float = -54
                let clamped = max(minDb, min(0, power))
                let normalized = max(0.08, (clamped - minDb) / abs(minDb))
                self.liveLevels.append(normalized)
                if self.liveLevels.count > Self.maxVisibleBars {
                    self.liveLevels.removeFirst(self.liveLevels.count - Self.maxVisibleBars)
                }

                if self.elapsedTime >= self.maxDurationLimit {
                    let callback = self.autoStopHandler
                    if let url = self.stopRecording() {
                        callback?(url)
                    }
                }
            }
        }
    }

    private func stopInternal(deleteFile: Bool) {
        meterTimer?.invalidate()
        meterTimer = nil
        recorder?.stop()
        recorder = nil
        isRecording = false
        autoStopHandler = nil

        if deleteFile, let url = recordingURL {
            try? FileManager.default.removeItem(at: url)
        }
        recordingURL = nil

        // 恢复系统音频会话，避免影响后续 AudioPlayerManager 正常外放
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }
}

extension VoiceAudioRecorder: AVAudioRecorderDelegate {
    nonisolated func audioRecorderEncodeErrorDidOccur(_ recorder: AVAudioRecorder, error: Error?) {
        Task { @MainActor in
            self.errorMessage = error?.localizedDescription ?? "录音编码出错"
            self.stopInternal(deleteFile: true)
        }
    }
}
