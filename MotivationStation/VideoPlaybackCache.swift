import AVFoundation
import Observation
import os

private let log = Logger(subsystem: "com.motivationstation.ios", category: "playback")

@MainActor @Observable
final class VideoPlaybackCache {
    private(set) var entries: [VideoClip: LoopingPlayback] = [:]
    private(set) var unavailable: Set<VideoClip> = []
    @ObservationIgnored private var loads: [VideoClip: Task<Void, Never>] = [:]
    @ObservationIgnored private var activeClip: VideoClip?
    @ObservationIgnored private let loadItem: @MainActor (VideoClip) async throws -> AVPlayerItem

    init(loadItem: @escaping @MainActor (VideoClip) async throws -> AVPlayerItem = FolderLibrary.main.playerItem) {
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

    func retainFailures(for clips: [VideoClip]) {
        unavailable.formIntersection(clips)
    }

    func clear() {
        for clip in Array(entries.keys) {
            remove(clip)
        }
        activeClip = nil
        unavailable.removeAll()
    }

    private func load(_ clip: VideoClip) {
        let playback = LoopingPlayback()
        entries[clip] = playback
        loads[clip] = Task(priority: clip == activeClip ? .userInitiated : .utility) { [weak self, playback] in
            guard let loadItem = self?.loadItem else { return }
            do {
                let item = try await loadItem(clip)
                try Task.checkCancellation()
                try await playback.prepare(item) { [weak self, weak playback] error in
                    log.error("Playback failed for \(clip.file, privacy: .private): \(String(describing: error), privacy: .public)")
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
                    log.error("Load failed for \(clip.file, privacy: .private): \(String(describing: error), privacy: .public)")
                    self?.markUnavailable(clip, for: playback)
                }
            }
        }
    }

    private func markUnavailable(_ clip: VideoClip, for playback: LoopingPlayback) {
        guard entries[clip] === playback else { return }
        unavailable.insert(clip)
        remove(clip)
    }

    private func remove(_ clip: VideoClip) {
        loads.removeValue(forKey: clip)?.cancel()
        entries.removeValue(forKey: clip)?.clear()
    }
}
