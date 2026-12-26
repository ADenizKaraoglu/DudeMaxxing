import AVFoundation
import UniformTypeIdentifiers

struct VideoClip: Identifiable, Hashable, Sendable {
    /// File name inside the chosen folder.
    let file: String
    let modifiedAt: Date?
    /// Which pass of the endless feed this entry belongs to.
    var round = 0

    var id: String { round == 0 ? file : "\(file)#\(round)" }
}

struct VideoFolder: Equatable, Sendable {
    let url: URL
    var name: String { url.lastPathComponent }
}

@MainActor
final class FolderLibrary {
    static let main = FolderLibrary(bookmarkKey: "videoFolderBookmark")
    static let hidden = FolderLibrary(bookmarkKey: "secondFolderBookmark")

    private let bookmarkKey: String
    private var accessedURL: URL?

    private init(bookmarkKey: String) {
        self.bookmarkKey = bookmarkKey
    }

    var hasFolder: Bool {
        UserDefaults.standard.data(forKey: bookmarkKey) != nil
    }

    func choose(_ url: URL) throws {
        let started = url.startAccessingSecurityScopedResource()
        defer { if started { url.stopAccessingSecurityScopedResource() } }
        let data = try url.bookmarkData(options: [], includingResourceValuesForKeys: nil, relativeTo: nil)
        UserDefaults.standard.set(data, forKey: bookmarkKey)
        stopAccessing()
    }

    /// Resolves the saved folder and keeps it accessible for playback.
    func folder() -> VideoFolder? {
        guard let data = UserDefaults.standard.data(forKey: bookmarkKey) else { return nil }
        var stale = false
        guard let url = try? URL(resolvingBookmarkData: data, options: [], relativeTo: nil, bookmarkDataIsStale: &stale) else {
            return nil
        }
        if accessedURL != url {
            stopAccessing()
            guard url.startAccessingSecurityScopedResource() else { return nil }
            accessedURL = url
        }
        if stale, let fresh = try? url.bookmarkData(options: [], includingResourceValuesForKeys: nil, relativeTo: nil) {
            UserDefaults.standard.set(fresh, forKey: bookmarkKey)
        }
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory), isDirectory.boolValue else {
            return nil
        }
        return VideoFolder(url: url)
    }

    /// Lists videos, including iCloud items not yet on the device, and starts downloading those.
    func videos(in folder: VideoFolder) -> [VideoClip] {
        let keys: [URLResourceKey] = [
            .contentModificationDateKey, .isUbiquitousItemKey, .ubiquitousItemDownloadingStatusKey,
        ]
        let coordinator = NSFileCoordinator()
        var urls: [URL] = []
        coordinator.coordinate(readingItemAt: folder.url, options: .withoutChanges, error: nil) { url in
            urls = (try? FileManager.default.contentsOfDirectory(at: url, includingPropertiesForKeys: keys)) ?? []
        }

        var clips: [String: VideoClip] = [:]
        for url in urls {
            guard let name = Self.videoName(for: url) else { continue }
            let fileURL = folder.url.appending(path: name)
            let values = try? url.resourceValues(forKeys: Set(keys))
            if url.lastPathComponent != name || (values?.isUbiquitousItem == true && values?.ubiquitousItemDownloadingStatus != .current) {
                try? FileManager.default.startDownloadingUbiquitousItem(at: fileURL)
            }
            clips[name] = VideoClip(file: name, modifiedAt: values?.contentModificationDate)
        }
        return clips.values.sorted { $0.file.localizedStandardCompare($1.file) == .orderedAscending }
    }

    func playerItem(for clip: VideoClip) async throws -> AVPlayerItem {
        AVPlayerItem(url: try await localURL(for: clip))
    }

    /// The clip's file once it is on the device, downloading it from iCloud if needed.
    func localURL(for clip: VideoClip) async throws -> URL {
        guard let folder = accessedURL else { throw PlaybackError.unavailable }
        return try await Self.downloaded(folder.appending(path: clip.file))
    }

    /// Moves the file to the Files trash; for iCloud Drive that is Recently Deleted.
    func trash(_ clip: VideoClip) async throws {
        guard let folder = accessedURL else { throw PlaybackError.unavailable }
        let url = folder.appending(path: clip.file)
        try await Task.detached(priority: .userInitiated) {
            var coordinationError: NSError?
            var trashError: Error?
            NSFileCoordinator().coordinate(writingItemAt: url, options: .forDeleting, error: &coordinationError) { url in
                do {
                    try FileManager.default.trashItem(at: url, resultingItemURL: nil)
                } catch {
                    do { try FileManager.default.removeItem(at: url) } catch { trashError = error }
                }
            }
            if let coordinationError { throw coordinationError }
            if let trashError { throw trashError }
        }.value
    }

    /// A coordinated read waits for iCloud to finish downloading the file.
    private nonisolated static func downloaded(_ url: URL) async throws -> URL {
        try await Task.detached(priority: .userInitiated) {
            var coordinationError: NSError?
            var readURL: URL?
            NSFileCoordinator().coordinate(readingItemAt: url, options: [], error: &coordinationError) { readURL = $0 }
            if let coordinationError { throw coordinationError }
            try Task.checkCancellation()
            guard let readURL else { throw PlaybackError.unavailable }
            return readURL
        }.value
    }

    /// Real file name for a listing entry; iCloud placeholders look like ".name.mp4.icloud".
    private nonisolated static func videoName(for url: URL) -> String? {
        var name = url.lastPathComponent
        if name.hasPrefix("."), name.hasSuffix(".icloud") {
            name = String(name.dropFirst().dropLast(".icloud".count))
        } else if name.hasPrefix(".") {
            return nil
        }
        let ext = (name as NSString).pathExtension
        guard let type = UTType(filenameExtension: ext), type.conforms(to: .movie) else { return nil }
        return name
    }

    func stopAccessing() {
        accessedURL?.stopAccessingSecurityScopedResource()
        accessedURL = nil
    }
}
