import AVFoundation
@testable import MotivationStation
import XCTest

final class FolderLibraryTests: XCTestCase {
    @MainActor
    func testChosenFolderListsVideosAndLoadsThemForPlayback() async throws {
        let folderURL = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folderURL, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folderURL) }

        for name in ["b clip.mov", "a clip.mov"] {
            let fixture = try await VideoFixture.make()
            try FileManager.default.moveItem(at: fixture, to: folderURL.appending(path: name))
        }
        try Data("notes".utf8).write(to: folderURL.appending(path: "notes.txt"))
        try Data().write(to: folderURL.appending(path: ".hidden.mov"))

        try FolderLibrary.main.choose(folderURL)
        let folder = try XCTUnwrap(FolderLibrary.main.folder())
        let clips = FolderLibrary.main.videos(in: folder)
        XCTAssertEqual(clips.map(\.file), ["a clip.mov", "b clip.mov"])

        let item = try await FolderLibrary.main.playerItem(for: clips[0])
        let duration = try await item.asset.load(.duration)
        XCTAssertGreaterThan(duration.seconds, 0)
    }
}
