import AVFoundation
import Photos

struct PhotoAlbum: Identifiable, Equatable, Sendable {
    let id: String
    let name: String
    let videoCount: Int
}

/// Plays clips from one Photos album, identified by the album's local identifier.
@MainActor
enum AlbumLibrary {
    private static let albumKey = "videoAlbumID"

    static var hasAlbum: Bool { savedID != nil }

    static var isAuthorized: Bool {
        let status = PHPhotoLibrary.authorizationStatus(for: .readWrite)
        return status == .authorized || status == .limited
    }

    static func requestAccess() async -> Bool {
        let status = await PHPhotoLibrary.requestAuthorization(for: .readWrite)
        return status == .authorized || status == .limited
    }

    static func choose(_ album: PhotoAlbum) {
        UserDefaults.standard.set(album.id, forKey: albumKey)
    }

    /// The saved album, if Photos access is granted and the album still exists.
    static func album() -> PhotoAlbum? {
        guard let id = savedID, isAuthorized,
              let collection = PHAssetCollection.fetchAssetCollections(withLocalIdentifiers: [id], options: nil).firstObject
        else { return nil }
        return PhotoAlbum(id: id, name: collection.localizedTitle ?? "Album", videoCount: videoAssets(in: collection).count)
    }

    /// Albums that hold at least one video, user albums first.
    static func albums() -> [PhotoAlbum] {
        var result: [PhotoAlbum] = []
        let groups: [(PHAssetCollectionType, PHAssetCollectionSubtype)] = [
            (.album, .any),
            (.smartAlbum, .smartAlbumVideos),
            (.smartAlbum, .smartAlbumFavorites),
        ]
        for (type, subtype) in groups {
            PHAssetCollection.fetchAssetCollections(with: type, subtype: subtype, options: nil)
                .enumerateObjects { collection, _, _ in
                    let count = videoAssets(in: collection).count
                    if count > 0 {
                        result.append(PhotoAlbum(id: collection.localIdentifier, name: collection.localizedTitle ?? "Album", videoCount: count))
                    }
                }
        }
        return result
    }

    static func videos(in album: PhotoAlbum) -> [VideoClip] {
        guard let collection = PHAssetCollection.fetchAssetCollections(withLocalIdentifiers: [album.id], options: nil).firstObject
        else { return [] }
        var clips: [VideoClip] = []
        videoAssets(in: collection).enumerateObjects { asset, _, _ in
            clips.append(VideoClip(file: asset.localIdentifier, modifiedAt: asset.creationDate))
        }
        return clips
    }

    /// Photos asks for its own confirmation, then keeps the video in Recently Deleted.
    static func delete(_ clip: VideoClip) async throws {
        let assets = PHAsset.fetchAssets(withLocalIdentifiers: [clip.file], options: nil)
        guard assets.count > 0 else { return }
        try await PHPhotoLibrary.shared().performChanges {
            PHAssetChangeRequest.deleteAssets(assets)
        }
    }

    /// The clip's video, downloading it from iCloud Photos if needed.
    static func asset(for clip: VideoClip) async throws -> AVAsset {
        guard let asset = PHAsset.fetchAssets(withLocalIdentifiers: [clip.file], options: nil).firstObject else {
            throw PlaybackError.unavailable
        }
        return try await request(asset).asset
    }

    /// Photos calls back on its own queue, so this must not be main-actor isolated.
    private nonisolated static func request(_ asset: PHAsset) async throws -> AssetBox {
        let options = PHVideoRequestOptions()
        options.isNetworkAccessAllowed = true
        options.deliveryMode = .highQualityFormat
        options.version = .current
        let manager = PHImageManager.default()
        let request = RequestID()
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                request.value = manager.requestAVAsset(forVideo: asset, options: options) { avAsset, _, info in
                    if let avAsset {
                        continuation.resume(returning: AssetBox(asset: avAsset))
                    } else if (info?[PHImageCancelledKey] as? Bool) == true {
                        continuation.resume(throwing: CancellationError())
                    } else {
                        continuation.resume(throwing: (info?[PHImageErrorKey] as? Error) ?? PlaybackError.unavailable)
                    }
                }
            }
        } onCancel: {
            if let id = request.value { manager.cancelImageRequest(id) }
        }
    }

    private static var savedID: String? {
        UserDefaults.standard.string(forKey: albumKey)
    }

    private static func videoAssets(in collection: PHAssetCollection) -> PHFetchResult<PHAsset> {
        let options = PHFetchOptions()
        options.predicate = NSPredicate(format: "mediaType == %d", PHAssetMediaType.video.rawValue)
        return PHAsset.fetchAssets(in: collection, options: options)
    }
}

private final class RequestID: @unchecked Sendable {
    var value: PHImageRequestID?
}

/// Carries a freshly made asset that nothing else holds on to across isolation.
struct AssetBox: @unchecked Sendable {
    let asset: AVAsset
}
