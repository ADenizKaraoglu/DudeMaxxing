import CoreMotion
import LocalAuthentication
import SwiftUI

/// Fires only on a hard back-and-forth shake, read from the motion sensors.
@MainActor
final class ShakeDetector {
    static let thresholdKey = "shakeThreshold"
    /// Peak acceleration in g, without gravity. Higher needs a harder shake.
    static let thresholds = 1.2...3.5
    static let defaultThreshold = 2.2

    private let motion = CMMotionManager()
    private var peaks: [TimeInterval] = []
    private var lastPeak = (x: 0.0, y: 0.0, z: 0.0)
    private var quietUntil: TimeInterval = 0

    func start(onShake: @escaping @MainActor () -> Void) {
        guard motion.isDeviceMotionAvailable, !motion.isDeviceMotionActive else { return }
        motion.deviceMotionUpdateInterval = 1.0 / 50
        motion.startDeviceMotionUpdates(to: .main) { [weak self] data, _ in
            guard let data else { return }
            let a = data.userAcceleration
            let time = data.timestamp
            MainActor.assumeIsolated {
                if self?.register(a.x, a.y, a.z, at: time) == true { onShake() }
            }
        }
    }

    func stop() {
        motion.stopDeviceMotionUpdates()
        peaks = []
    }

    /// True on the third strong swing in opposite directions within a second.
    func register(_ x: Double, _ y: Double, _ z: Double, at time: TimeInterval) -> Bool {
        let stored = UserDefaults.standard.double(forKey: Self.thresholdKey)
        let threshold = stored > 0 ? stored : Self.defaultThreshold
        guard time >= quietUntil, (x * x + y * y + z * z).squareRoot() >= threshold else { return false }
        peaks.removeAll { time - $0 > 1 }
        // The same swing stays above the threshold for several samples; count it once.
        if !peaks.isEmpty, x * lastPeak.x + y * lastPeak.y + z * lastPeak.z >= 0 { return false }
        peaks.append(time)
        lastPeak = (x, y, z)
        guard peaks.count >= 3 else { return false }
        peaks = []
        quietUntil = time + 1.5
        return true
    }
}

enum DeviceOwner {
    /// Face ID or Touch ID, falling back to the passcode.
    static func confirm() async -> Bool {
        (try? await LAContext().evaluatePolicy(.deviceOwnerAuthentication, localizedReason: "Confirm it's you")) ?? false
    }
}

/// Blanks the whole window, sheets included, so the app switcher shows nothing.
@MainActor
enum PrivacyCover {
    private static var cover: UIView?

    static func show() {
        guard cover == nil, let window else { return }
        let view = UIView(frame: window.bounds)
        view.backgroundColor = .black
        view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        window.addSubview(view)
        cover = view
    }

    static func hide() {
        cover?.removeFromSuperview()
        cover = nil
    }

    static func dismissPresented() {
        window?.rootViewController?.dismiss(animated: false)
    }

    private static var window: UIWindow? {
        UIApplication.shared.connectedScenes.compactMap { ($0 as? UIWindowScene)?.keyWindow }.first
    }
}

/// The feed for the second folder. It exists only while unlocked.
struct SecondFeed: View {
    private static let viewsKey = "secondClipViewCounts"
    private static let lastPlayedKey = "secondLastPlayedClipID"

    let suspended: Bool

    @State private var clips: [VideoClip] = []
    @State private var feedSession = UUID()
    @State private var showsFolderPicker = false
    @State private var showsOptions = false
    @AppStorage(ShakeDetector.thresholdKey) private var shakeThreshold = ShakeDetector.defaultThreshold

    private let library = FolderLibrary.hidden

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            if clips.isEmpty {
                Button("Choose folder") { showsFolderPicker = true }
                    .tint(.stationAccent)
            } else {
                VideoFeed(
                    clips: clips,
                    suspended: suspended || showsFolderPicker || showsOptions,
                    openSettings: { showsOptions = true },
                    library: library,
                    viewsKey: Self.viewsKey,
                    lastPlayedKey: Self.lastPlayedKey,
                    savesPosters: false,
                    nearEnd: { clips = FeedOrder.extended(clips, views: ClipViews.counts(key: Self.viewsKey)) },
                    removed: { file in clips.removeAll { $0.file == file } }
                )
                .id(feedSession)
            }
        }
        .task {
            load()
            guard !library.hasFolder else { return }
            // Let the Face ID sheet finish closing before presenting another.
            try? await Task.sleep(for: .milliseconds(500))
            if !Task.isCancelled { showsFolderPicker = true }
        }
        .fileImporter(isPresented: $showsFolderPicker, allowedContentTypes: [.folder], onCompletion: chose)
        .sheet(isPresented: $showsOptions) { options }
    }

    private var options: some View {
        NavigationStack {
            List {
                Button("Choose folder") {
                    showsOptions = false
                    Task {
                        try? await Task.sleep(for: .milliseconds(500))
                        showsFolderPicker = true
                    }
                }
                Section("Shake strength") {
                    Slider(value: $shakeThreshold, in: ShakeDetector.thresholds) {
                        Text("Shake strength")
                    } minimumValueLabel: {
                        Text("Light").font(.footnote)
                    } maximumValueLabel: {
                        Text("Hard").font(.footnote)
                    }
                }
            }
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { showsOptions = false }
                }
            }
        }
        .tint(.stationAccent)
        .presentationDetents([.medium])
        .preferredColorScheme(.dark)
    }

    private func chose(_ result: Result<URL, Error>) {
        if case .success(let url) = result, (try? library.choose(url)) != nil { load() }
    }

    private func load() {
        guard let folder = library.folder() else {
            clips = []
            return
        }
        clips = FeedOrder.shuffled(
            library.videos(in: folder),
            avoiding: UserDefaults.standard.string(forKey: Self.lastPlayedKey) ?? "",
            views: ClipViews.counts(key: Self.viewsKey)
        )
        feedSession = UUID()
    }
}
