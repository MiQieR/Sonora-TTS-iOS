import AVFoundation
import Foundation
import MediaPlayer

enum ActivePlaybackSource: Equatable {
    case none
    case voiceSample(voiceName: String)
    case speechItem(GeneratedSpeechItem)
    case transientDraft(id: UUID, title: String, voiceName: String)
}

@MainActor
final class AudioPlayerManager: NSObject, ObservableObject {
    @Published private(set) var activeSource: ActivePlaybackSource = .none
    @Published private(set) var isPlaying: Bool = false
    @Published private(set) var currentTime: TimeInterval = 0
    @Published private(set) var duration: TimeInterval = 0
    @Published var playbackRate: Float = 1.0 {
        didSet {
            if let player, isPlaying {
                player.rate = playbackRate
            }
            updateNowPlayingInfo()
        }
    }

    private var player: AVAudioPlayer?
    private var progressTimer: Timer?
    private var activeURL: URL?

    override init() {
        super.init()
        configureRemoteCommands()
    }

    var progress: Double {
        guard duration > 0 else { return 0 }
        return min(1, max(0, currentTime / duration))
    }

    func isPlayingVoiceSample(_ voiceName: String) -> Bool {
        if case .voiceSample(let active) = activeSource, active == voiceName {
            return isPlaying
        }
        return false
    }

    func isPlayingSpeechItem(_ id: UUID) -> Bool {
        switch activeSource {
        case .speechItem(let item):
            return item.id == id && isPlaying
        case .transientDraft(let draftID, _, _):
            return draftID == id && isPlaying
        default:
            return false
        }
    }

    func isCurrentSpeechItem(_ id: UUID) -> Bool {
        switch activeSource {
        case .speechItem(let item):
            return item.id == id
        case .transientDraft(let draftID, _, _):
            return draftID == id
        default:
            return false
        }
    }

    func play(url: URL, source: ActivePlaybackSource) throws {
        // 如果点击的是正在播放的同一音源，切换暂停/继续
        if activeSource == source, activeURL == url, let player {
            if player.isPlaying {
                pause()
            } else {
                resume()
            }
            return
        }
        try startPlaying(url: url, source: source, startingAt: 0)
    }

    /// 原子跳转到指定时间点并开始播放（若已是当前音源直接 seek + resume，避免从 0s 起播杂音）
    func play(url: URL, source: ActivePlaybackSource, startingAt time: TimeInterval) throws {
        if activeSource == source, activeURL == url, let player {
            let clamped = min(max(0, time), max(0, player.duration - 0.05))
            player.currentTime = clamped
            currentTime = clamped
            if !player.isPlaying {
                try? activateAudioSession()
                if source.supportsSpeedControl {
                    player.rate = playbackRate
                }
                if player.play() {
                    isPlaying = true
                    startTimer()
                }
            }
            updateNowPlayingInfo()
            return
        }
        try startPlaying(url: url, source: source, startingAt: time)
    }

    private func startPlaying(url: URL, source: ActivePlaybackSource, startingAt time: TimeInterval) throws {
        stop()
        try activateAudioSession()

        let newPlayer = try AVAudioPlayer(contentsOf: url)
        newPlayer.delegate = self
        newPlayer.enableRate = true
        newPlayer.rate = source.supportsSpeedControl ? playbackRate : 1.0
        newPlayer.prepareToPlay()

        let clampedStart = min(max(0, time), max(0, newPlayer.duration - 0.05))
        if clampedStart > 0 {
            newPlayer.currentTime = clampedStart
        }

        self.player = newPlayer
        self.activeURL = url
        self.activeSource = source
        self.duration = newPlayer.duration
        self.currentTime = clampedStart

        if newPlayer.play() {
            isPlaying = true
            startTimer()
            updateNowPlayingInfo()
        }
    }

    func togglePlayPause() {
        guard let player else { return }
        if player.isPlaying {
            pause()
        } else {
            resume()
        }
    }

    func pause() {
        player?.pause()
        isPlaying = false
        stopTimer()
        updateNowPlayingInfo()
    }

    func resume() {
        guard let player else { return }
        try? activateAudioSession()
        if activeSource.supportsSpeedControl {
            player.rate = playbackRate
        }
        if player.play() {
            isPlaying = true
            startTimer()
            updateNowPlayingInfo()
        }
    }

    func seek(to time: TimeInterval) {
        guard let player else { return }
        let clamped = min(max(0, time), max(0, player.duration - 0.05))
        player.currentTime = clamped
        currentTime = clamped
        updateNowPlayingInfo()
    }

    func skip(by delta: TimeInterval) {
        seek(to: currentTime + delta)
    }

    func stop() {
        stopTimer()
        player?.stop()
        player = nil
        activeURL = nil
        isPlaying = false
        currentTime = 0
        duration = 0
        activeSource = .none
        MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
    }

    private func activateAudioSession() throws {
        let session = AVAudioSession.sharedInstance()
        // 注意：.playback 类别下系统默认支持蓝牙 A2DP / AirPlay，传入 .allowBluetoothA2DP 会触发真机 OSStatus -50 (paramErr)
        do {
            try session.setCategory(.playback, mode: .spokenAudio, options: [])
        } catch {
            try session.setCategory(.playback)
        }
        try session.setActive(true)
    }

    private func startTimer() {
        stopTimer()
        progressTimer = Timer.scheduledTimer(withTimeInterval: 0.1, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self, let player = self.player else { return }
                self.currentTime = player.currentTime
                self.duration = player.duration
            }
        }
    }

    private func stopTimer() {
        progressTimer?.invalidate()
        progressTimer = nil
    }

    private func configureRemoteCommands() {
        let center = MPRemoteCommandCenter.shared()
        center.playCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.resume() }
            return .success
        }
        center.pauseCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.pause() }
            return .success
        }
        center.togglePlayPauseCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.togglePlayPause() }
            return .success
        }
    }

    private func updateNowPlayingInfo() {
        guard activeSource != .none else { return }
        var info: [String: Any] = [
            MPMediaItemPropertyPlaybackDuration: duration,
            MPNowPlayingInfoPropertyElapsedPlaybackTime: currentTime,
            MPNowPlayingInfoPropertyPlaybackRate: isPlaying ? Double(activeSource.supportsSpeedControl ? playbackRate : 1.0) : 0.0,
        ]
        switch activeSource {
        case .speechItem(let item):
            info[MPMediaItemPropertyTitle] = item.title
            info[MPMediaItemPropertyArtist] = "\(item.voiceName) · \(item.modelName)"
        case .transientDraft(_, let title, let voiceName):
            info[MPMediaItemPropertyTitle] = title
            info[MPMediaItemPropertyArtist] = "\(voiceName) · Gemini TTS"
        case .voiceSample(let voiceName):
            info[MPMediaItemPropertyTitle] = "\(voiceName) 官方试听"
            info[MPMediaItemPropertyArtist] = "Gemini TTS"
        case .none:
            return
        }
        MPNowPlayingInfoCenter.default().nowPlayingInfo = info
    }
}

extension AudioPlayerManager: AVAudioPlayerDelegate {
    nonisolated func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        Task { @MainActor in
            self.isPlaying = false
            self.currentTime = 0
            self.stopTimer()
            if case .voiceSample = self.activeSource {
                self.activeSource = .none
            }
            self.updateNowPlayingInfo()
        }
    }
}

private extension ActivePlaybackSource {
    var supportsSpeedControl: Bool {
        switch self {
        case .speechItem, .transientDraft:
            return true
        case .voiceSample, .none:
            return false
        }
    }
}
