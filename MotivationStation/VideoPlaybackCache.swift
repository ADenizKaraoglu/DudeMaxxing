import AVFoundation
import Observation

@MainActor @Observable
final class VideoPlaybackCache {
    private(set) var entries: [VideoClip: LoopingPlayback] = [:]
    private(set) var unavailable: Set<VideoClip> = []
    @ObservationIgnored private var loads: [VideoClip: Task<Void, Never>] = [:]
    @ObservationIgnored private var activeClip: VideoClip?
    @ObservationIgnored private var retried: Set<VideoClip> = []
    @ObservationIgnored private var reloaded: Set<VideoClip> = []
    @ObservationIgnored private let loadItem: @MainActor (VideoClip) async throws -> AVPlayerItem

    init(loadItem: @escaping @MainActor (VideoClip) async throws -> AVPlayerItem = VideoLibrary.playerItem) {
        self.loadItem = loadItem
    }

    // The window starts with the active clip, followed by neighbors in loading order.
    func update(_ window: [VideoClip]) {
        activeClip = window.first
        let keptClips = Set(window)
        for clip in Set(entries.keys).subtracting(keptClips) {
            remove(clip)
        }
        for clip in window where entries[clip] == nil && !unavailable.contains(clip) {
            load(clip)
        }
    }

    func retry(_ clip: VideoClip) {
        guard clip == activeClip, unavailable.remove(clip) != nil else { return }
        load(clip)
    }

    /// Reloads a failed clip the first time it comes on screen; false once that retry has been used.
    func retryOnce(_ clip: VideoClip) -> Bool {
        guard unavailable.contains(clip), retried.insert(clip).inserted else { return false }
        unavailable.remove(clip)
        if entries[clip] == nil { load(clip) }
        return true
    }

    func retainFailures(for clips: [VideoClip]) {
        unavailable.formIntersection(clips)
    }

    func clear() {
        for clip in Array(entries.keys) {
            remove(clip)
        }
        activeClip = nil
        unavailable.removeAll()
        retried.removeAll()
        reloaded.removeAll()
    }

    private func load(_ clip: VideoClip) {
        let playback = LoopingPlayback()
        entries[clip] = playback
        loads[clip] = Task(priority: clip == activeClip ? .userInitiated : .utility) { [weak self, playback] in
            guard let loadItem = self?.loadItem else { return }
            do {
                let item = try await loadItem(clip)
                try Task.checkCancellation()
                try await playback.prepare(item) { [weak self, weak playback] in
                    guard let playback else { return }
                    self?.markUnavailable(clip, for: playback)
                }
                guard let self, self.entries[clip] === playback else { return }
                self.loads[clip] = nil
                if clip != self.activeClip {
                    playback.warmUp()
                }
            } catch {
                if !Task.isCancelled {
                    self?.markUnavailable(clip, for: playback)
                }
            }
        }
    }

    private func markUnavailable(_ clip: VideoClip, for playback: LoopingPlayback) {
        guard entries[clip] === playback else { return }
        remove(clip)
        // Loads can fail once for passing reasons, mostly right at launch while the app and iCloud are
        // still starting up. Reload quietly once before showing the clip as unavailable.
        if reloaded.insert(clip).inserted {
            entries[clip] = LoopingPlayback()
            loads[clip] = Task { [weak self] in
                try? await Task.sleep(for: .milliseconds(600))
                guard let self, !Task.isCancelled, self.entries[clip] != nil else { return }
                self.entries[clip] = nil
                self.load(clip)
            }
            return
        }
        unavailable.insert(clip)
    }

    private func remove(_ clip: VideoClip) {
        loads.removeValue(forKey: clip)?.cancel()
        entries.removeValue(forKey: clip)?.clear()
    }
}
