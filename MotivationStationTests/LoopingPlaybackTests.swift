import AVFoundation
@testable import MotivationStation
import XCTest

final class LoopingPlaybackTests: XCTestCase {
    @MainActor
    func testPortraitClipsFillAndWiderClipsLetterbox() async throws {
        let portrait = try await VideoFixture.make()
        let square = try await VideoFixture.make(width: 256, height: 256)
        defer {
            try? FileManager.default.removeItem(at: portrait)
            try? FileManager.default.removeItem(at: square)
        }
        let playback = LoopingPlayback()
        try await playback.prepare(AVPlayerItem(url: portrait))
        XCTAssertTrue(playback.fillsScreen)
        try await playback.prepare(AVPlayerItem(url: square))
        XCTAssertFalse(playback.fillsScreen)
        playback.clear()
    }

    @MainActor
    func testClipLoopsPausesAndReleasesItsQueueWhenReplaced() async throws {
        let fixture = try await VideoFixture.make()
        defer { try? FileManager.default.removeItem(at: fixture) }

        let playback = LoopingPlayback()
        defer { playback.clear() }
        try await playback.prepare(AVPlayerItem(url: fixture))
        let first = try XCTUnwrap(playback.player)
        playback.setPlaying(true, muted: true)

        let clock = ContinuousClock()
        let deadline = clock.now.advanced(by: .seconds(8))
        while playback.loopCount < 2, clock.now < deadline {
            try await Task.sleep(for: .milliseconds(50))
        }
        XCTAssertGreaterThanOrEqual(playback.loopCount, 2)
        XCTAssertTrue(first.isMuted)

        playback.setPlaying(false, muted: false)
        XCTAssertEqual(first.rate, 0)
        XCTAssertFalse(first.isMuted)

        try await playback.prepare(AVPlayerItem(url: fixture))
        XCTAssertTrue(first.items().isEmpty)
        XCTAssertEqual(first.rate, 0)
        XCTAssertFalse(playback.player === first)
    }

    @MainActor
    func testSeekingWhilePlayingKeepsTheRateAndUsesTheLatestPosition() async throws {
        let fixture = try await VideoFixture.make(frameCount: 90)
        defer { try? FileManager.default.removeItem(at: fixture) }
        let playback = LoopingPlayback()
        defer { playback.clear() }
        try await playback.prepare(AVPlayerItem(url: fixture))
        let player = try XCTUnwrap(playback.player)

        playback.setPlaying(true, muted: true, rate: 2)
        playback.seek(to: 0.8)
        playback.seek(to: 0.35)
        let clock = ContinuousClock()
        let deadline = clock.now.advanced(by: .seconds(4))
        while (playback.seekFraction != nil || player.timeControlStatus != .playing), clock.now < deadline {
            try await Task.sleep(for: .milliseconds(20))
        }

        XCTAssertNil(playback.seekFraction)
        XCTAssertEqual(player.timeControlStatus, .playing)
        XCTAssertEqual(player.rate, 2)
        XCTAssertEqual(player.currentTime().seconds, playback.duration * 0.35, accuracy: 0.5)

        playback.setPlaying(true, muted: true)
        XCTAssertEqual(player.rate, 1)
    }

    @MainActor
    func testPrefetchReusesPreviousPlayerAndEvictsClipsOutsideWindow() async throws {
        let fixture = try await VideoFixture.make()
        defer { try? FileManager.default.removeItem(at: fixture) }
        let clips = (0..<7).map { VideoClip(file: "\($0)", modifiedAt: nil) }
        var requests: [VideoClip: Int] = [:]
        let cache = VideoPlaybackCache { clip in
            requests[clip, default: 0] += 1
            return AVPlayerItem(url: fixture)
        }
        defer { cache.clear() }

        cache.update(FeedOrder.playbackWindow(in: clips, around: clips[1].id))
        XCTAssertEqual(Set(cache.entries.keys), Set(clips[0...4]))
        let clock = ContinuousClock()
        let deadline = clock.now.advanced(by: .seconds(5))
        while cache.entries.values.contains(where: { $0.player == nil }), clock.now < deadline {
            try await Task.sleep(for: .milliseconds(20))
        }
        let oldest = try XCTUnwrap(cache.entries[clips[0]]?.player)
        let current = try XCTUnwrap(cache.entries[clips[1]]?.player)
        let next = try XCTUnwrap(cache.entries[clips[2]]?.player)
        XCTAssertTrue(next.isMuted)
        XCTAssertEqual(next.rate, 0)
        XCTAssertEqual(requests[clips[3]], 1)
        XCTAssertEqual(requests[clips[4]], 1)

        cache.update(FeedOrder.playbackWindow(in: clips, around: clips[2].id))
        XCTAssertEqual(Set(cache.entries.keys), Set(clips[1...5]))
        XCTAssertTrue(cache.entries[clips[1]]?.player === current)
        XCTAssertTrue(cache.entries[clips[2]]?.player === next)
        XCTAssertTrue(oldest.items().isEmpty)

        cache.update(FeedOrder.playbackWindow(in: clips, around: clips[1].id))
        XCTAssertTrue(cache.entries[clips[1]]?.player === current)
        XCTAssertTrue(cache.entries[clips[2]]?.player === next)
        XCTAssertEqual(requests[clips[1]], 1)
        XCTAssertEqual(requests[clips[2]], 1)
        XCTAssertNil(cache.entries[clips[5]])
    }
}
