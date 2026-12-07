import SwiftUI

struct StationView: View {
    /// Coming back after this long behaves like a cold launch.
    static let freshStartInterval: TimeInterval = 12 * 60 * 60

    @Environment(\.scenePhase) private var scenePhase
    @AppStorage("lastPlayedClipID") private var lastPlayedClipID = ""
    @AppStorage("lastBackgroundedAt") private var lastBackgroundedAt: Double = 0
    @State private var folder: VideoFolder?
    @State private var clips: [VideoClip] = []
    @State private var feedSession = UUID()
    @State private var showsPicker = false

    var body: some View {
        VStack(spacing: 0) {
            if folder != nil, !clips.isEmpty {
                VideoFeed(
                    clips: clips,
                    suspended: scenePhase != .active || showsPicker,
                    openSettings: { showsPicker = true },
                    nearEnd: { clips = FeedOrder.extended(clips, views: ClipViews.all) }
                )
                .id(feedSession)
            } else {
                setup
            }
        }
        .background(.black)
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
        .fileImporter(isPresented: $showsPicker, allowedContentTypes: [.folder]) { result in
            if case .success(let url) = result, (try? FolderLibrary.choose(url)) != nil {
                refreshLibrary(freshStart: true)
            }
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
                    Button("Choose Folder") { showsPicker = true }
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
        if let folder { return "\(folder.name) is empty" }
        if FolderLibrary.hasFolder { return "Folder unavailable" }
        return "DudeMaxxing"
    }

    private var setupMessage: String {
        if let folder { return "Add videos to \(folder.name) in Files, then pull down to refresh." }
        if FolderLibrary.hasFolder { return "Choose your videos folder again to get your feed back." }
        return "Choose a folder in Files with your videos. iCloud Drive works."
    }

    private func refreshLibrary(freshStart: Bool) {
        guard let newFolder = FolderLibrary.folder() else {
            folder = nil
            clips = []
            return
        }

        let available = FolderLibrary.videos(in: newFolder)
        if !freshStart, folder == newFolder, !clips.isEmpty {
            clips = FeedOrder.refreshed(clips, available: available, views: ClipViews.all)
        } else {
            clips = FeedOrder.shuffled(available, avoiding: lastPlayedClipID, views: ClipViews.all)
            feedSession = UUID()
        }
        folder = newFolder
    }
}
