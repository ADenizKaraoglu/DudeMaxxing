import UIKit

/// Copies a clip's video to a temporary file and shows the system share sheet for it.
@MainActor
enum ClipSharing {
    private static var shareDirectory: URL {
        FileManager.default.temporaryDirectory.appending(path: "Share", directoryHint: .isDirectory)
    }

    /// A shareable copy of the clip, outside the folder's security scope and downloaded from iCloud.
    static func file(for clip: VideoClip, in library: FolderLibrary) async throws -> URL {
        try await copy(library.localURL(for: clip), named: clip.file, into: shareDirectory)
    }

    static func removeCopies() {
        try? FileManager.default.removeItem(at: shareDirectory)
    }

    static func present(_ url: URL) {
        guard let presenter = topViewController() else { return }
        let controller = UIActivityViewController(activityItems: [url], applicationActivities: nil)
        controller.popoverPresentationController?.sourceView = presenter.view
        presenter.present(controller, animated: true)
    }

    private nonisolated static func copy(_ source: URL, named name: String, into directory: URL) async throws -> URL {
        try await Task.detached(priority: .userInitiated) {
            let fileManager = FileManager.default
            try? fileManager.removeItem(at: directory)
            try fileManager.createDirectory(at: directory, withIntermediateDirectories: true)
            let destination = directory.appending(path: name)
            var coordinationError: NSError?
            var copyError: Error?
            NSFileCoordinator().coordinate(readingItemAt: source, options: [], error: &coordinationError) { url in
                do { try fileManager.copyItem(at: url, to: destination) } catch { copyError = error }
            }
            if let error = coordinationError ?? copyError { throw error }
            return destination
        }.value
    }

    private static func topViewController() -> UIViewController? {
        let scene = UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .first { $0.activationState == .foregroundActive }
        var controller = scene?.keyWindow?.rootViewController
        while let presented = controller?.presentedViewController { controller = presented }
        return controller
    }
}
