import SwiftUI

struct StationView: View {
    /// Coming back after this long behaves like a cold launch.
    static let freshStartInterval: TimeInterval = 12 * 60 * 60

    @Environment(\.scenePhase) private var scenePhase
    @AppStorage("lastPlayedClipID") private var lastPlayedClipID = ""
    @AppStorage("lastBackgroundedAt") private var lastBackgroundedAt: Double = 0
    @State private var selection: LibrarySelection?
    @State private var clips: [VideoClip] = []
    @State private var feedSession = UUID()
    @State private var showsSettings = false
    @State private var showsSplash = true

    var body: some View {
        VStack(spacing: 0) {
            if selection != nil, !clips.isEmpty {
                VideoFeed(
                    clips: clips,
                    suspended: scenePhase != .active || showsSettings,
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
                let away = Date().timeIntervalSince1970 - lastBackgroundedAt
                refreshLibrary(freshStart: lastBackgroundedAt > 0 && away >= Self.freshStartInterval)
            case .background:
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
        if VideoLibrary.isConfigured(VideoLibrary.source) {
            return VideoLibrary.source == .album ? "Album unavailable" : "Folder unavailable"
        }
        return "DudeMaxxing"
    }

    private var setupMessage: String {
        if let selection {
            let app = selection.source == .album ? "Photos" : "Files"
            return "Add videos to \(selection.name) in \(app), then pull down to refresh."
        }
        if VideoLibrary.isConfigured(VideoLibrary.source) {
            return "Choose your videos again to get your feed back."
        }
        return "Pick a Photos album or a Files folder with your videos. iCloud Drive works."
    }

    private func refreshLibrary(freshStart: Bool) {
        guard let newSelection = VideoLibrary.current() else {
            selection = nil
            clips = []
            return
        }

        let available = VideoLibrary.videos(in: newSelection)
        if !freshStart, selection == newSelection, !clips.isEmpty {
            clips = FeedOrder.refreshed(clips, available: available, views: ClipViews.all)
        } else {
            clips = FeedOrder.shuffled(available, avoiding: lastPlayedClipID, views: ClipViews.all)
            feedSession = UUID()
        }
        selection = newSelection
    }
}
