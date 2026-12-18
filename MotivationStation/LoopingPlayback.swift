import AVFoundation
import Observation

@MainActor @Observable
final class LoopingPlayback {
    private(set) var player: AVQueuePlayer?
    private(set) var duration: Double = 0
    private(set) var seekFraction: Double?
    /// Whether the clip is tall enough (about 9:16 or taller) to fill the screen without losing much.
    private(set) var fillsScreen = true
    @ObservationIgnored private var looper: AVPlayerLooper?
    @ObservationIgnored private var statusObservation: NSKeyValueObservation?
    @ObservationIgnored private var warmUpObservation: NSKeyValueObservation?
    @ObservationIgnored private var pendingSeek: CMTime?
    @ObservationIgnored private var seekTask: Task<Void, Never>?

    var loopCount: Int { looper?.loopCount ?? 0 }

    func prepare(_ item: AVPlayerItem, onFailure: @escaping @MainActor (Error?) -> Void = { _ in }) async throws {
        let (duration, isPlayable) = try await item.asset.load(.duration, .isPlayable)
        try Task.checkCancellation()
        guard isPlayable, duration.seconds.isFinite, duration.seconds > 0 else {
            throw PlaybackError.unavailable
        }

        let fills = await Self.fillsScreen(item.asset)
        try Task.checkCancellation()

        clear()
        fillsScreen = fills
        let player = AVQueuePlayer()
        let looper = AVPlayerLooper(player: player, templateItem: item)
        guard looper.status != .failed else { throw PlaybackError.unavailable }

        self.player = player
        self.looper = looper
        self.duration = duration.seconds
        statusObservation = looper.observe(\.status, options: [.initial, .new]) { @Sendable [weak self] observed, _ in
            guard observed.status == .failed else { return }
            Task { @MainActor in
                guard self?.looper === observed else { return }
                onFailure(observed.error)
            }
        }
    }

    private nonisolated static func fillsScreen(_ asset: AVAsset) async -> Bool {
        guard let track = try? await asset.loadTracks(withMediaType: .video).first,
              let (size, transform) = try? await track.load(.naturalSize, .preferredTransform)
        else { return true }
        let shown = CGRect(origin: .zero, size: size).applying(transform).size
        return VideoAspect.fillsScreen(shown)
    }

    func setPlaying(_ shouldPlay: Bool, muted: Bool, rate: Float = 1) {
        guard let player else { return }
        player.isMuted = muted
        player.defaultRate = rate
        if shouldPlay {
            warmUpObservation = nil
            player.play()
        } else {
            player.pause()
        }
    }

    func warmUp() {
        guard let player else { return }
        player.isMuted = true
        warmUpObservation = player.observe(\.status, options: [.initial, .new]) { @Sendable [weak self] observed, _ in
            guard observed.status != .unknown else { return }
            Task { @MainActor in
                guard let self, self.player === observed, self.warmUpObservation != nil else { return }
                self.warmUpObservation = nil
                if observed.status == .readyToPlay, observed.timeControlStatus == .paused, observed.rate == 0 {
                    observed.preroll(atRate: 1, completionHandler: nil)
                }
            }
        }
    }

    func seek(to fraction: Double) {
        guard let player, duration > 0 else { return }
        let fraction = min(max(fraction, 0), 1)
        guard seekFraction != fraction else { return }
        seekFraction = fraction
        let seconds = min(fraction * duration, max(0, duration - 1.0 / 600))
        pendingSeek = CMTime(seconds: seconds, preferredTimescale: 600)

        guard seekTask == nil else { return }
        seekTask = Task { [weak self, weak player] in
            while !Task.isCancelled, let player, let target = self?.pendingSeek {
                self?.pendingSeek = nil
                await player.seek(to: target, toleranceBefore: .zero, toleranceAfter: .zero)
            }
            guard !Task.isCancelled else { return }
            self?.seekTask = nil
            self?.seekFraction = nil
        }
    }

    func clear() {
        statusObservation = nil
        warmUpObservation = nil
        seekTask?.cancel()
        seekTask = nil
        pendingSeek = nil
        seekFraction = nil
        player?.cancelPendingPrerolls()
        player?.currentItem?.cancelPendingSeeks()
        player?.pause()
        looper?.disableLooping()
        player?.removeAllItems()
        looper = nil
        player = nil
        duration = 0
    }
}

enum VideoAspect {
    /// Portrait clips near 9:16 or taller fill the screen; wider ones are letterboxed.
    static func fillsScreen(_ size: CGSize) -> Bool {
        let width = abs(size.width), height = abs(size.height)
        guard width > 0, height > 0 else { return true }
        return width / height <= 0.6
    }
}

enum PlaybackError: Error {
    case unavailable
}
