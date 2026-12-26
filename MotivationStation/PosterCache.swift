import AVFoundation
import Observation
import UIKit

/// First-frame stills shown while a clip's player loads, kept on disk between launches.
/// Only the stills for the clips around the current one stay in memory.
@MainActor @Observable
final class PosterCache {
    private(set) var images: [String: UIImage] = [:]
    @ObservationIgnored private var loading: Set<String> = []
    @ObservationIgnored private var wanted: Set<String> = []
    @ObservationIgnored private let library: FolderLibrary
    /// Off, stills stay in memory only and never reach the disk or the launch splash.
    @ObservationIgnored private let persists: Bool

    init(library: FolderLibrary = .main, persists: Bool = true) {
        self.library = library
        self.persists = persists
    }

    private nonisolated static let directory: URL = {
        let url = URL.cachesDirectory.appending(path: "Posters", directoryHint: .isDirectory)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }()

    /// Up to `count` stills saved by earlier launches, in random order. Reads from disk, so call it off the main thread.
    nonisolated static func storedStills(count: Int) -> [UIImage] {
        let files = (try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)) ?? []
        return files.filter { $0.pathExtension == "jpg" }
            .shuffled()
            .prefix(count)
            .compactMap { UIImage(contentsOfFile: $0.path)?.preparingThumbnail(of: CGSize(width: 240, height: 426)) }
    }

    /// Deletes saved stills that belong to no clip in the folder any more.
    nonisolated static func prune(keeping clips: [VideoClip]) {
        guard !clips.isEmpty else { return }
        let kept = Set(clips.map { fileURL(for: $0).lastPathComponent })
        let files = (try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)) ?? []
        for file in files where !kept.contains(file.lastPathComponent) {
            try? FileManager.default.removeItem(at: file)
        }
    }

    func request(_ clips: [VideoClip]) {
        wanted = Set(clips.map(\.file))
        if images.keys.contains(where: { !wanted.contains($0) }) {
            images = images.filter { wanted.contains($0.key) }
        }
        for clip in clips where images[clip.file] == nil && !loading.contains(clip.file) {
            loading.insert(clip.file)
            Task {
                let image = await Self.poster(for: clip, in: library, persists: persists)
                loading.remove(clip.file)
                if let image, wanted.contains(clip.file) { images[clip.file] = image }
            }
        }
    }

    private nonisolated static func fileURL(for clip: VideoClip) -> URL {
        let stamp = Int(clip.modifiedAt?.timeIntervalSince1970 ?? 0)
        let name = "\(clip.file)-\(stamp)".addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? clip.file
        return directory.appending(path: name + ".jpg")
    }

    private static func poster(for clip: VideoClip, in library: FolderLibrary, persists: Bool) async -> UIImage? {
        let cached = fileURL(for: clip)
        if persists, let data = try? Data(contentsOf: cached), let image = UIImage(data: data) {
            return image
        }
        guard let url = try? await library.localURL(for: clip),
              let cgImage = await firstFrame(of: url)
        else { return nil }
        let image = UIImage(cgImage: cgImage)
        if persists { try? image.jpegData(compressionQuality: 0.7)?.write(to: cached) }
        return image
    }

    private nonisolated static func firstFrame(of url: URL) async -> CGImage? {
        let generator = AVAssetImageGenerator(asset: AVURLAsset(url: url))
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: 720, height: 1280)
        return try? await generator.image(at: .zero).image
    }
}
