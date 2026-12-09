import AVFoundation
import Observation
import UIKit

/// First-frame stills shown while a clip's player loads, kept on disk between launches.
@MainActor @Observable
final class PosterCache {
    private(set) var images: [String: UIImage] = [:]
    @ObservationIgnored private var loading: Set<String> = []

    private static let directory: URL = {
        let url = URL.cachesDirectory.appending(path: "Posters", directoryHint: .isDirectory)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }()

    func request(_ clips: [VideoClip]) {
        for clip in clips where images[clip.file] == nil && !loading.contains(clip.file) {
            loading.insert(clip.file)
            Task {
                let image = await Self.poster(for: clip)
                loading.remove(clip.file)
                if let image { images[clip.file] = image }
            }
        }
    }

    private static func poster(for clip: VideoClip) async -> UIImage? {
        let stamp = Int(clip.modifiedAt?.timeIntervalSince1970 ?? 0)
        let name = "\(clip.file)-\(stamp)".addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? clip.file
        let cached = directory.appending(path: name + ".jpg")
        if let data = try? Data(contentsOf: cached), let image = UIImage(data: data) {
            return image
        }
        guard let asset = try? await VideoLibrary.asset(for: clip),
              let cgImage = await firstFrame(of: AssetBox(asset: asset))
        else { return nil }
        let image = UIImage(cgImage: cgImage)
        try? image.jpegData(compressionQuality: 0.7)?.write(to: cached)
        return image
    }

    private nonisolated static func firstFrame(of box: AssetBox) async -> CGImage? {
        let generator = AVAssetImageGenerator(asset: box.asset)
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: 720, height: 1280)
        return try? await generator.image(at: .zero).image
    }
}
