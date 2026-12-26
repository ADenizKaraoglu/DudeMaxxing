import SwiftUI

struct StationView: View {
    /// Coming back after this long behaves like a cold launch.
    static let freshStartInterval: TimeInterval = 12 * 60 * 60

    @Environment(\.scenePhase) private var scenePhase
    @AppStorage("lastPlayedClipID") private var lastPlayedClipID = ""
    @AppStorage("lastBackgroundedAt") private var lastBackgroundedAt: Double = 0
    @State private var selection: VideoFolder?
    @State private var clips: [VideoClip] = []
    @State private var feedSession = UUID()
    @State private var showsSettings = false
    @State private var showsSplash = true
    @State private var showsSecondFeed = false
    @State private var isUnlocking = false
    @State private var shakeDetector = ShakeDetector()

    var body: some View {
        VStack(spacing: 0) {
            if selection != nil, !clips.isEmpty {
                VideoFeed(
                    clips: clips,
                    suspended: scenePhase != .active || showsSettings || showsSecondFeed,
                    openSettings: { showsSettings = true },
                    nearEnd: { clips = FeedOrder.extended(clips, views: ClipViews.all) },
                    removed: { file in clips.removeAll { $0.file == file } }
                )
                .id(feedSession)
            } else {
                setup
            }
        }
        .background(.black)
        .overlay {
            if showsSecondFeed {
                SecondFeed(suspended: scenePhase != .active)
            }
        }
        .overlay {
            if showsSplash {
                LaunchSplash()
                    .transition(.opacity)
                    .task {
                        try? await Task.sleep(for: LaunchSplash.duration)
                        withAnimation(.easeInOut(duration: 0.35)) { showsSplash = false }
                    }
            }
        }
        .onChange(of: scenePhase, initial: true) { _, phase in
            switch phase {
            case .active:
                PrivacyCover.hide()
                shakeDetector.start { shaken() }
                let away = Date().timeIntervalSince1970 - lastBackgroundedAt
                let freshStart = lastBackgroundedAt > 0 && away >= Self.freshStartInterval
                // Only a real return from the background counts, not Face ID or Control Center.
                lastBackgroundedAt = 0
                refreshLibrary(freshStart: freshStart)
            case .inactive:
                if showsSecondFeed { PrivacyCover.show() }
            case .background:
                shakeDetector.stop()
                if showsSecondFeed { lock() }
                lastBackgroundedAt = Date().timeIntervalSince1970
            default:
                break
            }
        }
        .sheet(isPresented: $showsSettings) {
            SourceSettingsView { refreshLibrary(freshStart: true) }
                .preferredColorScheme(.dark)
        }
    }

    private func shaken() {
        if showsSecondFeed { return lock() }
        guard scenePhase == .active, !showsSettings, !showsSplash, !isUnlocking else { return }
        isUnlocking = true
        Task {
            let passed = await DeviceOwner.confirm()
            isUnlocking = false
            if passed, UIApplication.shared.applicationState != .background { showsSecondFeed = true }
        }
    }

    private func lock() {
        PrivacyCover.dismissPresented()
        showsSecondFeed = false
        FolderLibrary.hidden.stopAccessing()
        ClipSharing.removeCopies()
    }

    private var setup: some View {
        GeometryReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    Image(systemName: "bolt.fill")
                        .font(.system(.title, design: .rounded, weight: .semibold))
                        .foregroundStyle(Color.stationAccent)
                        .accessibilityHidden(true)
                    Text(setupTitle)
                        .font(.system(.largeTitle, design: .default, weight: .bold))
                        .accessibilityAddTraits(.isHeader)
                    Text(setupMessage)
                        .font(.body)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    Button("Choose Videos") { showsSettings = true }
                        .buttonStyle(.borderedProminent)
                        .tint(.stationAccent)
                        .foregroundStyle(.black)
                        .controlSize(.large)
                        .padding(.top, 6)
                }
                .frame(maxWidth: 360, alignment: .leading)
                .padding(28)
                .frame(maxWidth: .infinity, minHeight: proxy.size.height, alignment: .center)
            }
            .refreshable { refreshLibrary(freshStart: true) }
        }
        .background {
            RadialGradient(
                colors: [Color(red: 0.13, green: 0.19, blue: 0.12), .black],
                center: .topTrailing, startRadius: 0, endRadius: 560
            )
            .ignoresSafeArea()
        }
    }

    private var setupTitle: String {
        if let selection { return "\(selection.name) is empty" }
        if FolderLibrary.main.hasFolder { return "Folder unavailable" }
        return "DudeMaxxing"
    }

    private var setupMessage: String {
        if let selection { return "Add videos to \(selection.name) in Files, then pull down to refresh." }
        if FolderLibrary.main.hasFolder { return "Choose your folder again to get your feed back." }
        return "Pick a Files folder with your videos. iCloud Drive works."
    }

    private func refreshLibrary(freshStart: Bool) {
        guard let newSelection = FolderLibrary.main.folder() else {
            selection = nil
            clips = []
            return
        }

        let available = FolderLibrary.main.videos(in: newSelection)
        Task.detached(priority: .background) { PosterCache.prune(keeping: available) }
        if !freshStart, selection == newSelection, !clips.isEmpty {
            clips = FeedOrder.refreshed(clips, available: available, views: ClipViews.all)
        } else {
            clips = FeedOrder.shuffled(available, avoiding: lastPlayedClipID, views: ClipViews.all)
            feedSession = UUID()
        }
        selection = newSelection
    }
}
