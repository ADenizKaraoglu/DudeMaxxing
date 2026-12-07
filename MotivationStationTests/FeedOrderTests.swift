import Foundation
@testable import MotivationStation
import XCTest

final class FeedOrderTests: XCTestCase {
    let a = VideoClip(file: "a", modifiedAt: nil)
    let b = VideoClip(file: "b", modifiedAt: nil)
    let c = VideoClip(file: "c", modifiedAt: nil)

    func testShuffleAvoidsLastPlayedWhenThereIsAnotherClip() {
        for _ in 0..<20 {
            let order = FeedOrder.shuffled([a, b, c], avoiding: b.id)
            XCTAssertNotEqual(order.first?.id, b.id)
            XCTAssertEqual(Set(order), [a, b, c])
        }
        XCTAssertEqual(FeedOrder.shuffled([b], avoiding: b.id), [b])
        XCTAssertTrue(FeedOrder.shuffled([], avoiding: b.id).isEmpty)
    }

    func testRefreshKeepsOrderAndUpdatesOrRemovesClips() {
        let updatedC = VideoClip(file: c.file, modifiedAt: Date(timeIntervalSince1970: 100))
        let newClip = VideoClip(file: "new", modifiedAt: nil)
        let order = FeedOrder.refreshed([c, a, b], available: [newClip, b, updatedC])
        XCTAssertEqual(order, [updatedC, b, newClip])
    }

    func testFallbackSkipsUnavailableClipsAndStopsWhenAllAreUnavailable() {
        XCTAssertEqual(FeedOrder.nextAvailable(in: [a, b, c], after: a.id, skipping: [a.id, b.id]), c)
        XCTAssertEqual(FeedOrder.nextAvailable(in: [a, b, c], after: c.id, skipping: [b.id, c.id]), a)
        XCTAssertNil(FeedOrder.nextAvailable(in: [a, b, c], after: c.id, skipping: [a.id, b.id, c.id]))
    }

    func testPlaybackWindowStopsAtBothEndsOfTheFeed() {
        let clips = (0..<7).map { VideoClip(file: "\($0)", modifiedAt: nil) }
        XCTAssertEqual(FeedOrder.playbackWindow(in: clips, around: "0"), [clips[0], clips[1], clips[2], clips[3]])
        XCTAssertEqual(FeedOrder.playbackWindow(in: clips, around: "3"), [clips[3], clips[4], clips[2], clips[5], clips[6]])
        XCTAssertEqual(FeedOrder.playbackWindow(in: clips, around: "6"), [clips[6], clips[5]])
        XCTAssertTrue(FeedOrder.playbackWindow(in: clips, around: "removed").isEmpty)
    }

    func testEndlessFeedAppendsUniquelyIdentifiedRound() {
        let extended = FeedOrder.extended([a, b, c])
        XCTAssertEqual(extended.count, 6)
        XCTAssertEqual(Set(extended.map(\.id)).count, 6)
        XCTAssertEqual(Set(extended.suffix(3).map(\.file)), ["a", "b", "c"])
        XCTAssertNotEqual(extended[3].file, c.file)
        XCTAssertEqual(FeedOrder.extended(extended).suffix(3).map(\.round), [2, 2, 2])
    }

    func testShuffleFavorsLeastSeenClips() {
        var unseenFirst = 0
        for _ in 0..<500 {
            let order = FeedOrder.shuffled([a, b], avoiding: "", views: ["a": 10])
            if order.first == b { unseenFirst += 1 }
        }
        XCTAssertGreaterThan(unseenFirst, 400)
    }
}
