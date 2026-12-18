import AVFoundation

enum VideoSource: String, Sendable {
    case album, folder
}

/// The feed's current source: a Photos album or a Files folder.
struct LibrarySelection: Equatable, Sendable {
    let source: VideoSource
    let id: String
    let name: String
}

@MainActor
enum VideoLibrary {
    private static let sourceKey = "videoSource"

    /// Defaults to the folder, the source used before albums came back.
    static var source: VideoSource {
        get { UserDefaults.standard.string(forKey: sourceKey).flatMap(VideoSource.init) ?? .folder }
        set { UserDefaults.standard.set(newValue.rawValue, forKey: sourceKey) }
    }

    static func isConfigured(_ source: VideoSource) -> Bool {
        switch source {
        case .album: AlbumLibrary.hasAlbum
        case .folder: FolderLibrary.hasFolder
        }
    }

    static func current() -> LibrarySelection? {
        switch source {
        case .album:
            AlbumLibrary.album().map { LibrarySelection(source: .album, id: $0.id, name: $0.name) }
        case .folder:
            FolderLibrary.folder().map { LibrarySelection(source: .folder, id: $0.url.path, name: $0.name) }
        }
    }

    static func videos(in selection: LibrarySelection) -> [VideoClip] {
        switch selection.source {
        case .album:
            AlbumLibrary.album().map(AlbumLibrary.videos) ?? []
        case .folder:
            FolderLibrary.folder().map(FolderLibrary.videos) ?? []
        }
    }

    static func playerItem(for clip: VideoClip) async throws -> AVPlayerItem {
        AVPlayerItem(asset: try await asset(for: clip))
    }

    /// Moves the clip's video to Recently Deleted (Files or Photos), so it can be recovered.
    static func delete(_ clip: VideoClip) async throws {
        switch source {
        case .album: try await AlbumLibrary.delete(clip)
        case .folder: try await FolderLibrary.trash(clip)
        }
    }

    static func asset(for clip: VideoClip) async throws -> AVAsset {
        switch source {
        case .album: try await AlbumLibrary.asset(for: clip)
        case .folder: AVURLAsset(url: try await FolderLibrary.localURL(for: clip))
        }
    }
}
