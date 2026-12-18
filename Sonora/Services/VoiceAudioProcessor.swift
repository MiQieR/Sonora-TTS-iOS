import AVFoundation
import CoreMedia
import Foundation
import UIKit
import UniformTypeIdentifiers

/// 已导入或录制的音频元信息与可视化波形数据
struct ImportedAudioAssetInfo: Equatable {
    let url: URL
    let fileName: String
    let duration: TimeInterval
    let originalSampleRate: Double
    let originalChannels: Int
    let originalFormatLabel: String
    let needsConversion: Bool
    let waveformSamples: [Float]

    var sampleRateLabel: String {
        guard originalSampleRate > 0 else { return "未知采样率" }
        if originalSampleRate >= 1000 {
            let khz = originalSampleRate / 1000.0
            return khz.truncatingRemainder(dividingBy: 1) == 0
                ? "\(Int(khz))kHz"
                : String(format: "%.1fkHz", khz)
        }
        return "\(Int(originalSampleRate))Hz"
    }

    var channelLabel: String {
        switch originalChannels {
        case 1: return "单声道"
        case 2: return "双声道"
        default: return originalChannels > 2 ? "\(originalChannels) 声道" : "未知声道"
        }
    }

    var formatSummaryLine: String {
        "\(originalFormatLabel) · \(sampleRateLabel) · \(channelLabel)"
    }
}

enum VoiceAudioProcessingError: LocalizedError {
    case unreadableAudio(String)
    case noAudioTrack
    case invalidTrimRange
    case tooShort(minimumSeconds: TimeInterval)
    case conversionFailed(String)

    var errorDescription: String? {
        switch self {
        case .unreadableAudio(let detail):
            return "无法读取该音频文件（\(detail)）。"
        case .noAudioTrack:
            return "所选文件不包含有效音频轨道。"
        case .invalidTrimRange:
            return "裁剪区间无效，请重新调整起点与终点。"
        case .tooShort(let minSec):
            return String(format: "音频时长过短，至少需要 %.1f 秒有效语音。", minSec)
        case .conversionFailed(let detail):
            return "音频格式转换失败：\(detail)"
        }
    }
}

/// 声音复刻音频处理引擎：负责多格式解析、真实波形提取、自动转码至官方 24kHz 16-bit 单声道 WAV 与精准区间裁剪
enum VoiceAudioProcessor {
    static let targetSampleRate = VoiceReplicationConsentCatalog.requiredSampleRateHz
    static let targetChannels = VoiceReplicationConsentCatalog.requiredChannelCount
    static let targetBitsPerSample = VoiceReplicationConsentCatalog.requiredBitDepth

    /// 允许通过文件选择器导入的音频格式（WAV / M4A / MP3 / AAC / AIFF / CAF / FLAC 及含音轨的视频）
    static var allowedAudioContentTypes: [UTType] {
        var types: [UTType] = [.audio, .wav, .mp3, .mpeg4Audio, .aiff]
        for ext in ["m4a", "aac", "flac", "caf", "mp4", "mov"] {
            if let ut = UTType(filenameExtension: ext), !types.contains(ut) {
                types.append(ut)
            }
        }
        return types
    }

    /// 将用户通过系统文件选择器选中的音频安全拷贝到本地临时目录（保留扩展名供 AVFoundation 正确识别格式）
    static func stageLocalAudioCopy(from sourceURL: URL, fileManager: FileManager = .default) throws -> URL {
        let didAccess = sourceURL.startAccessingSecurityScopedResource()
        defer {
            if didAccess {
                sourceURL.stopAccessingSecurityScopedResource()
            }
        }

        let ext = sourceURL.pathExtension.isEmpty ? "m4a" : sourceURL.pathExtension.lowercased()
        let tempCopy = fileManager.temporaryDirectory
            .appendingPathComponent("Sonora_VoiceAudio_\(UUID().uuidString).\(ext)")

        var coordinationError: NSError?
        var copyError: Error?
        let coordinator = NSFileCoordinator()
        coordinator.coordinate(readingItemAt: sourceURL, options: [], error: &coordinationError) { coordinatedURL in
            do {
                if fileManager.fileExists(atPath: tempCopy.path) {
                    try fileManager.removeItem(at: tempCopy)
                }
                try fileManager.copyItem(at: coordinatedURL, to: tempCopy)
            } catch {
                copyError = error
            }
        }

        if let copyError {
            throw copyError
        }
        if let coordinationError {
            do {
                if fileManager.fileExists(atPath: tempCopy.path) {
                    try fileManager.removeItem(at: tempCopy)
                }
                try fileManager.copyItem(at: sourceURL, to: tempCopy)
            } catch {
                throw coordinationError
            }
        }
        return tempCopy
    }

    /// 读取音频元信息（时长、采样率、声道、格式）并提取用于手动裁剪的真实波形振幅柱
    static func inspectAudio(at url: URL, waveformBars: Int = 72) async throws -> ImportedAudioAssetInfo {
        let asset = AVURLAsset(url: url)
        let audioTracks = try await asset.loadTracks(withMediaType: .audio)
        let durationTime = try await asset.load(.duration)
        var duration = CMTimeGetSeconds(durationTime)
        var sampleRate: Double = 0
        var channels: Int = 0
        var bitsPerChannel: Int = 0
        var isLinearPCM = false

        if let track = audioTracks.first {
            let descriptions = try await track.load(.formatDescriptions)
            if let desc = descriptions.first,
               let asbd = CMAudioFormatDescriptionGetStreamBasicDescription(desc)?.pointee {
                sampleRate = asbd.mSampleRate
                channels = Int(asbd.mChannelsPerFrame)
                bitsPerChannel = Int(asbd.mBitsPerChannel)
                isLinearPCM = asbd.mFormatID == kAudioFormatLinearPCM
            }
        }

        // 若 AVURLAsset 未读取出完整基础参数，回退使用 AVAudioFile 读取
        if sampleRate <= 0 || channels <= 0 || !duration.isFinite || duration <= 0 {
            if let audioFile = try? AVAudioFile(forReading: url) {
                let fmt = audioFile.fileFormat
                if sampleRate <= 0 { sampleRate = fmt.sampleRate }
                if channels <= 0 { channels = Int(fmt.channelCount) }
                if !duration.isFinite || duration <= 0 {
                    duration = Double(audioFile.length) / max(1, fmt.sampleRate)
                }
            }
        }

        guard duration.isFinite, duration > 0.05 else {
            throw VoiceAudioProcessingError.unreadableAudio("音频时长无效或为空")
        }

        let ext = url.pathExtension.uppercased()
        let formatLabel = ext.isEmpty ? "AUDIO" : ext
        let isAlreadyCompliantWAV = (ext == "WAV")
            && isLinearPCM
            && abs(sampleRate - Double(targetSampleRate)) < 1
            && channels == targetChannels
            && bitsPerChannel == targetBitsPerSample

        let samples = (try? await extractWaveformSamples(from: url, barCount: max(16, waveformBars)))
            ?? Array(repeating: Float(0.25), count: max(16, waveformBars))

        return ImportedAudioAssetInfo(
            url: url,
            fileName: url.lastPathComponent,
            duration: duration,
            originalSampleRate: sampleRate,
            originalChannels: channels,
            originalFormatLabel: formatLabel,
            needsConversion: !isAlreadyCompliantWAV,
            waveformSamples: samples
        )
    }

    /// 将任意可解码音频裁剪（可选）并自动转换为 Gemini 官方推荐的 24kHz · 16-bit 线性 PCM 单声道 WAV
    static func convertToReplicationWAV(
        sourceURL: URL,
        trimStart: TimeInterval? = nil,
        trimEnd: TimeInterval? = nil,
        minimumDuration: TimeInterval = 0.2
    ) async throws -> (wavData: Data, duration: TimeInterval) {
        let asset = AVURLAsset(url: sourceURL)
        let durationTime = try await asset.load(.duration)
        var totalDuration = CMTimeGetSeconds(durationTime)
        if !totalDuration.isFinite || totalDuration <= 0 {
            if let file = try? AVAudioFile(forReading: sourceURL) {
                totalDuration = Double(file.length) / max(1, file.fileFormat.sampleRate)
            }
        }
        guard totalDuration.isFinite, totalDuration > 0 else {
            throw VoiceAudioProcessingError.unreadableAudio("无法读取音频时长")
        }

        let startSec = max(0, min(trimStart ?? 0, totalDuration))
        let endSec = max(startSec, min(trimEnd ?? totalDuration, totalDuration))
        let requestedDuration = endSec - startSec
        guard requestedDuration > 0 else {
            throw VoiceAudioProcessingError.invalidTrimRange
        }
        guard requestedDuration >= minimumDuration else {
            throw VoiceAudioProcessingError.tooShort(minimumSeconds: minimumDuration)
        }

        let pcmData: Data
        if let readerPCM = try? await decodeViaAssetReader(
            asset: asset,
            startSeconds: startSec,
            endSeconds: endSec,
            sampleRate: targetSampleRate
        ), !readerPCM.isEmpty {
            pcmData = readerPCM
        } else {
            pcmData = try decodeViaAVAudioFile(
                sourceURL: sourceURL,
                startSeconds: startSec,
                endSeconds: endSec,
                sampleRate: targetSampleRate
            )
        }

        // 确保 16-bit 单声道字节对齐，并裁剪可能因压缩帧边界多出的极少量尾部样本
        let bytesPerFrame = targetChannels * (targetBitsPerSample / 8)
        let maxRequestedBytes = Int(ceil(requestedDuration * Double(targetSampleRate))) * bytesPerFrame
        var alignedCount = min(pcmData.count, max(bytesPerFrame, maxRequestedBytes))
        alignedCount -= alignedCount % bytesPerFrame
        let finalPCM = alignedCount < pcmData.count ? pcmData.prefix(alignedCount) : pcmData

        guard !finalPCM.isEmpty else {
            throw VoiceAudioProcessingError.conversionFailed("转码结果为空")
        }

        let wavData = AudioCodec.encodeWAV(
            pcmData: Data(finalPCM),
            sampleRate: targetSampleRate,
            channels: targetChannels,
            bitsPerSample: targetBitsPerSample
        )
        let actualDuration = Double(finalPCM.count) / Double(targetSampleRate * bytesPerFrame)
        guard actualDuration >= minimumDuration * 0.9 else {
            throw VoiceAudioProcessingError.tooShort(minimumSeconds: minimumDuration)
        }
        return (wavData, actualDuration)
    }

    /// 提取标准化波形柱振幅（0.06...1.0）
    static func extractWaveformSamples(from url: URL, barCount: Int = 72) async throws -> [Float] {
        let count = max(16, barCount)
        let asset = AVURLAsset(url: url)
        let durationSec = CMTimeGetSeconds(try await asset.load(.duration))
        let safeDuration = durationSec.isFinite && durationSec > 0 ? durationSec : 60
        let pcm: Data
        if let fastPCM = try? await decodeViaAssetReader(
            asset: asset,
            startSeconds: 0,
            endSeconds: safeDuration,
            sampleRate: 8_000
        ), !fastPCM.isEmpty {
            pcm = fastPCM
        } else {
            pcm = try decodeViaAVAudioFile(
                sourceURL: url,
                startSeconds: 0,
                endSeconds: safeDuration,
                sampleRate: 8_000
            )
        }
        return computeWaveformBars(fromInt16MonoPCM: pcm, barCount: count)
    }

    /// 纯计算函数：从 16-bit 小端单声道 PCM 数据计算等分 RMS 波形柱
    static func computeWaveformBars(fromInt16MonoPCM pcm: Data, barCount: Int) -> [Float] {
        let count = max(1, barCount)
        let totalSamples = pcm.count / 2
        guard totalSamples > 0 else {
            return Array(repeating: 0.08, count: count)
        }

        var rawBars = [Float](repeating: 0, count: count)
        pcm.withUnsafeBytes { rawBuffer in
            let samples = rawBuffer.bindMemory(to: Int16.self)
            let samplesPerBar = max(1, totalSamples / count)
            for barIdx in 0..<count {
                let start = barIdx * samplesPerBar
                let end = (barIdx == count - 1) ? totalSamples : min(totalSamples, start + samplesPerBar)
                guard start < end else { continue }

                // 稀疏采样保证大文件耗时控制在几毫秒内
                let step = max(1, (end - start) / 256)
                var sumSquares: Double = 0
                var sampled = 0
                var idx = start
                while idx < end {
                    let normalized = Double(samples[idx]) / 32768.0
                    sumSquares += normalized * normalized
                    sampled += 1
                    idx += step
                }
                let rms = sampled > 0 ? sqrt(sumSquares / Double(sampled)) : 0
                rawBars[barIdx] = Float(rms)
            }
        }

        let maxPeak = max(rawBars.max() ?? 0, 0.001)
        return rawBars.map { value in
            // 轻微非线性压缩，让轻声与响亮段都有清晰视觉层次
            let scaled = pow(Double(value / maxPeak), 0.72)
            return Float(min(1.0, max(0.08, scaled)))
        }
    }

    // MARK: - Private Decoding Paths

    private static func decodeViaAssetReader(
        asset: AVAsset,
        startSeconds: TimeInterval,
        endSeconds: TimeInterval,
        sampleRate: Int
    ) async throws -> Data {
        let tracks = try await asset.loadTracks(withMediaType: .audio)
        guard let track = tracks.first else {
            throw VoiceAudioProcessingError.noAudioTrack
        }

        let reader = try AVAssetReader(asset: asset)
        let outputSettings: [String: Any] = [
            AVFormatIDKey: kAudioFormatLinearPCM,
            AVSampleRateKey: sampleRate,
            AVNumberOfChannelsKey: targetChannels,
            AVLinearPCMBitDepthKey: targetBitsPerSample,
            AVLinearPCMIsFloatKey: false,
            AVLinearPCMIsBigEndianKey: false,
            AVLinearPCMIsNonInterleaved: false,
        ]
        let output = AVAssetReaderTrackOutput(track: track, outputSettings: outputSettings)
        output.alwaysCopiesSampleData = false
        guard reader.canAdd(output) else {
            throw VoiceAudioProcessingError.conversionFailed("无法配置音频解码输出")
        }
        reader.add(output)

        let timescale: CMTimeScale = CMTimeScale(max(1, sampleRate))
        let startTime = CMTime(seconds: startSeconds, preferredTimescale: timescale)
        let durationTime = CMTime(seconds: max(0.01, endSeconds - startSeconds), preferredTimescale: timescale)
        reader.timeRange = CMTimeRange(start: startTime, duration: durationTime)

        guard reader.startReading() else {
            throw VoiceAudioProcessingError.conversionFailed(reader.error?.localizedDescription ?? "无法启动音频读取器")
        }

        var pcmData = Data()
        while reader.status == .reading {
            guard let sampleBuffer = output.copyNextSampleBuffer() else { break }
            if let blockBuffer = CMSampleBufferGetDataBuffer(sampleBuffer) {
                let length = CMBlockBufferGetDataLength(blockBuffer)
                if length > 0 {
                    var chunk = Data(count: length)
                    let status = chunk.withUnsafeMutableBytes { rawPtr -> OSStatus in
                        guard let base = rawPtr.baseAddress else { return kCMBlockBufferBadLengthParameterErr }
                        return CMBlockBufferCopyDataBytes(blockBuffer, atOffset: 0, dataLength: length, destination: base)
                    }
                    if status == kCMBlockBufferNoErr {
                        pcmData.append(chunk)
                    }
                }
            }
        }

        if reader.status == .failed {
            throw VoiceAudioProcessingError.conversionFailed(reader.error?.localizedDescription ?? "解码过程出错")
        }
        return pcmData
    }

    private static func decodeViaAVAudioFile(
        sourceURL: URL,
        startSeconds: TimeInterval,
        endSeconds: TimeInterval,
        sampleRate: Int
    ) throws -> Data {
        let inputFile = try AVAudioFile(forReading: sourceURL)
        let inputFormat = inputFile.processingFormat
        let sourceRate = inputFormat.sampleRate

        guard let targetFormat = AVAudioFormat(
            commonFormat: .pcmFormatInt16,
            sampleRate: Double(sampleRate),
            channels: AVAudioChannelCount(targetChannels),
            interleaved: true
        ) else {
            throw VoiceAudioProcessingError.conversionFailed("无法创建目标 24kHz PCM 格式")
        }

        guard let converter = AVAudioConverter(from: inputFormat, to: targetFormat) else {
            throw VoiceAudioProcessingError.conversionFailed("不支持该音频格式的重采样转换")
        }

        let startFrame = AVAudioFramePosition(max(0, floor(startSeconds * sourceRate)))
        let endFrame = min(inputFile.length, AVAudioFramePosition(ceil(endSeconds * sourceRate)))
        guard endFrame > startFrame else {
            throw VoiceAudioProcessingError.invalidTrimRange
        }
        inputFile.framePosition = startFrame
        var remainingInputFrames = endFrame - startFrame

        var pcmData = Data()
        let inputChunkCapacity: AVAudioFrameCount = 4096
        let outputRatio = Double(sampleRate) / max(1, sourceRate)
        let outputChunkCapacity = AVAudioFrameCount(max(4096, ceil(Double(inputChunkCapacity) * outputRatio) + 256))

        guard let inputBuffer = AVAudioPCMBuffer(pcmFormat: inputFormat, frameCapacity: inputChunkCapacity),
              let outputBuffer = AVAudioPCMBuffer(pcmFormat: targetFormat, frameCapacity: outputChunkCapacity) else {
            throw VoiceAudioProcessingError.conversionFailed("内存缓冲区分配失败")
        }

        while remainingInputFrames > 0 {
            let framesToRead = AVAudioFrameCount(min(AVAudioFramePosition(inputChunkCapacity), remainingInputFrames))
            try inputFile.read(into: inputBuffer, frameCount: framesToRead)
            guard inputBuffer.frameLength > 0 else { break }
            remainingInputFrames -= AVAudioFramePosition(inputBuffer.frameLength)

            var didSupplyInput = false
            var conversionError: NSError?
            let status = converter.convert(to: outputBuffer, error: &conversionError) { _, outStatus in
                if didSupplyInput {
                    outStatus.pointee = .noDataNow
                    return nil
                }
                didSupplyInput = true
                outStatus.pointee = .haveData
                return inputBuffer
            }

            if let conversionError {
                throw VoiceAudioProcessingError.conversionFailed(conversionError.localizedDescription)
            }
            if status == .error {
                throw VoiceAudioProcessingError.conversionFailed("音频重采样转换失败")
            }

            let frameCount = Int(outputBuffer.frameLength)
            if frameCount > 0, let channelPtr = outputBuffer.int16ChannelData {
                let byteCount = frameCount * targetChannels * 2
                pcmData.append(UnsafeBufferPointer(start: channelPtr[0], count: frameCount))
                _ = byteCount
            }
        }

        return pcmData
    }
}

/// 原生 UIKit 音频文件选择器（`asCopy: true` 模式，避免与 SwiftUI `.sheet` 冲突及 iCloud FileProvider 权限问题）
@MainActor
final class AudioDocumentPickerPresenter: NSObject, UIDocumentPickerDelegate, UIAdaptivePresentationControllerDelegate {
    static let shared = AudioDocumentPickerPresenter()

    private var onComplete: ((Result<URL, Error>?) -> Void)?
    private weak var activePicker: UIDocumentPickerViewController?

    func present(completion: @escaping (Result<URL, Error>?) -> Void) {
        if let activePicker, activePicker.presentingViewController != nil, !activePicker.isBeingDismissed {
            return
        }
        guard let host = Self.topMostViewController() else {
            completion(.failure(VoiceAudioProcessingError.unreadableAudio("未找到可用的界面窗口")))
            return
        }

        let picker = UIDocumentPickerViewController(
            forOpeningContentTypes: VoiceAudioProcessor.allowedAudioContentTypes,
            asCopy: true
        )
        picker.allowsMultipleSelection = false
        picker.shouldShowFileExtensions = true
        picker.delegate = self
        picker.presentationController?.delegate = self

        onComplete = completion
        activePicker = picker
        host.present(picker, animated: true)
    }

    func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
        let completion = onComplete
        onComplete = nil
        activePicker = nil

        let outcome: Result<URL, Error>?
        if let sourceURL = urls.first {
            do {
                let stagedURL = try VoiceAudioProcessor.stageLocalAudioCopy(from: sourceURL)
                outcome = .success(stagedURL)
            } catch {
                outcome = .failure(error)
            }
        } else {
            outcome = nil
        }

        deliverAfterDismiss(controller: controller) {
            completion?(outcome)
        }
    }

    func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
        let completion = onComplete
        onComplete = nil
        activePicker = nil
        completion?(nil)
    }

    func presentationControllerDidDismiss(_ presentationController: UIPresentationController) {
        let completion = onComplete
        onComplete = nil
        activePicker = nil
        completion?(nil)
    }

    private func deliverAfterDismiss(controller: UIDocumentPickerViewController, action: @escaping () -> Void) {
        if let coordinator = controller.transitionCoordinator {
            coordinator.animate(alongsideTransition: nil) { _ in
                action()
            }
        } else if controller.presentingViewController != nil && !controller.isBeingDismissed {
            controller.dismiss(animated: true, completion: action)
        } else {
            action()
        }
    }

    private static func topMostViewController() -> UIViewController? {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        let activeScene = scenes.first { $0.activationState == .foregroundActive } ?? scenes.first
        let keyWindow = activeScene?.windows.first(where: \.isKeyWindow) ?? activeScene?.windows.first
        var top = keyWindow?.rootViewController
        while let presented = top?.presentedViewController, !presented.isBeingDismissed {
            top = presented
        }
        return top
    }
}
