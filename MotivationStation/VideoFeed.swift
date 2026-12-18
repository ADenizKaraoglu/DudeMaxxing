import AVFoundation
import Combine
import SwiftUI

struct VideoFeed: View {
    @AppStorage("isMuted") private var isMuted = false
    @AppStorage("lastPlayedClipID") private var lastPlayedClipID = ""
    @State private var cache = VideoPlaybackCache()
    @State private var posters = PosterCache()
    @State private var scrollID: String?
    @State private var activeID: String
    @State private var isScrolling = false
    @State private var userPaused = false
    @State private var isFastForwarding = false
    @State private var sharingClip: VideoClip?
    @State private var deletionCandidate: VideoClip?
    @State private var deletingClip: VideoClip?
    @State private var timelineDragPages: Bool?
    @State private var movingBack = false

    let clips: [VideoClip]
    let suspended: Bool
    let openSettings: () -> Void
    let nearEnd: () -> Void
    let removed: (String) -> Void

    init(
        clips: [VideoClip], suspended: Bool, openSettings: @escaping () -> Void,
        nearEnd: @escaping () -> Void = {}, removed: @escaping (String) -> Void = { _ in }
    ) {
        self.clips = clips
        self.suspended = suspended
        self.openSettings = openSettings
        self.nearEnd = nearEnd
        self.removed = removed
        _activeID = State(initialValue: clips.first?.id ?? "")
        _scrollID = State(initialValue: clips.first?.id)
    }

    var body: some View {
        let window = FeedOrder.playbackWindow(in: clips, around: activeID)

        GeometryReader { geometry in
            ZStack(alignment: .bottom) {
                ScrollView(.vertical) {
                    LazyVStack(spacing: 0) {
                        ForEach(clips) { clip in
                            page(for: clip)
                                .containerRelativeFrame([.horizontal, .vertical])
                                .id(clip.id)
                        }
                    }
                    .scrollTargetLayout()
                }
                .scrollPosition(id: $scrollID, anchor: .center)
                .scrollTargetBehavior(.paging)
                .scrollIndicators(.hidden)
                .scrollBounceBehavior(.basedOnSize)
                .onScrollPhaseChange { _, phase, context in
                    if phase == .idle {
                        let scroll = context.geometry
                        if scroll.containerSize.height > 0 {
                            let offset = scroll.contentOffset.y + scroll.contentInsets.top
                            let nearestIndex = Int((offset / scroll.containerSize.height).rounded())
                            let index = min(max(nearestIndex, 0), clips.count - 1)
                            if clips.indices.contains(index) { activate(clips[index].id) }
                        }
                        isScrolling = false
                        skipUnavailableClip()
                    } else if phase != .tracking {
                        isScrolling = true
                        isFastForwarding = false
                    }
                }

                footer(bottomInset: geometry.safeAreaInsets.bottom)
            }
            .background(.black)
            .ignoresSafeArea()
        }
        .task(id: window) {
            cache.update(window)
            posters.request(window)
            if let index = clips.firstIndex(where: { $0.id == activeID }), index >= clips.count - 3 { nearEnd() }
        }
        .onChange(of: currentPlayback?.player) { _, player in
            if player != nil, let clip = activeClip {
                lastPlayedClipID = clip.file
                ClipViews.record(clip.file)
            }
            applyPlayback()
        }
        // Calls, Siri, alarms and headphone changes pause the player behind the feed's back.
        .onReceive(NotificationCenter.default.publisher(for: AVAudioSession.interruptionNotification).receive(on: RunLoop.main)) { note in
            let type = (note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt).flatMap(AVAudioSession.InterruptionType.init)
            if type == .ended { resumeAudio() }
        }
        .onReceive(NotificationCenter.default.publisher(for: AVAudioSession.routeChangeNotification).receive(on: RunLoop.main)) { _ in
            resumeAudio()
        }
        .onReceive(NotificationCenter.default.publisher(for: AVAudioSession.mediaServicesWereResetNotification).receive(on: RunLoop.main)) { _ in
            try? AVAudioSession.sharedInstance().setCategory(.playback)
            cache.clear()
            cache.update(window)
        }
        .onChange(of: shouldPlay) { _, playing in
            if !playing { isFastForwarding = false }
            applyPlayback()
            if playing { skipUnavailableClip() }
        }
        .onChange(of: isMuted) { _, _ in applyPlayback() }
        .onChange(of: isFastForwarding) { _, _ in applyPlayback() }
        .onChange(of: unavailableClip) { _, _ in skipUnavailableClip() }
        .onChange(of: clips) { _, new in
            cache.retainFailures(for: new)
            if let first = clips.first, activeClip == nil { jump(to: first.id) }
        }
        .onDisappear { cache.clear() }
        .confirmationDialog(
            "Delete this clip?",
            isPresented: Binding(get: { deletionCandidate != nil }, set: { if !$0 { deletionCandidate = nil } }),
            titleVisibility: .hidden,
            presenting: deletionCandidate
        ) { clip in
            Button("Delete Clip", role: .destructive) { delete(clip) }
                .accessibilityIdentifier("feed-delete-confirm")
        } message: { _ in
            Text("Moves it to Recently Deleted.")
        }
    }

    private var activeClip: VideoClip? {
        clips.first { $0.id == activeID }
    }

    private var currentPlayback: LoopingPlayback? {
        activeClip.flatMap { cache.entries[$0] }
    }

    private var unavailableClip: VideoClip? {
        activeClip.flatMap { cache.unavailable.contains($0) ? $0 : nil }
    }

    private var shouldPlay: Bool {
        !suspended && !userPaused
    }

    private var canFastForward: Bool {
        shouldPlay && !isScrolling
    }

    private func page(for clip: VideoClip) -> some View {
        let isCurrent = clip.id == activeID
        return ZStack {
            Color.black
            if let poster = posters.images[clip.file], cache.unavailable.contains(clip) == false {
                Image(uiImage: poster)
                    .resizable()
                    .aspectRatio(contentMode: VideoAspect.fillsScreen(poster.size) ? .fill : .fit)
                    .clipped()
                    .accessibilityHidden(true)
            }
            if let playback = cache.entries[clip], let player = playback.player {
                VideoSurface(
                    player: player,
                    fills: playback.fillsScreen,
                    allowsFastForward: isCurrent && canFastForward,
                    onTap: { userPaused.toggle() },
                    onHold: { isFastForwarding = $0 && canFastForward }
                )
                .accessibilityElement(children: .ignore)
                .accessibilityAddTraits(.isButton)
                .accessibilityLabel(userPaused ? "Play video" : "Pause video")
                .accessibilityValue(clips.firstIndex(of: clip).map { "\($0 + 1) of \(clips.count)" } ?? "")
                .accessibilityIdentifier(isCurrent ? "clip-playback" : "")
                .accessibilityAction { userPaused.toggle() }
                .accessibilityAdjustableAction { direction in
                    switch direction {
                    case .increment: move(1)
                    case .decrement: move(-1)
                    @unknown default: break
                    }
                }
                .accessibilityHidden(!isCurrent)
                .allowsHitTesting(isCurrent)
                if isCurrent && userPaused {
                    Image(systemName: "pause.fill")
                        .font(.title2.weight(.semibold))
                        .foregroundStyle(.white)
                        .frame(width: 60, height: 60)
                        .background(.black.opacity(0.6), in: Circle())
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                    control(
                        isMuted ? "Unmute" : "Mute",
                        symbol: isMuted ? "speaker.slash" : "speaker.wave.2",
                        compact: true
                    ) { isMuted.toggle() }
                    .accessibilityIdentifier("feed-mute")
                    .offset(y: -62)
                    control("Settings", symbol: "gearshape", compact: true, action: openSettings)
                        .accessibilityIdentifier("feed-settings")
                        .offset(y: 62)
                    shareControl(for: clip)
                        .offset(y: 124)
                    deleteControl(for: clip)
                        .offset(y: 186)
                }
            } else if isCurrent && cache.unavailable.contains(clip) {
                VStack(spacing: 16) {
                    Text("Video unavailable")
                        .font(.headline)
                    Button("Retry") {
                        cache.retry(clip)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(.stationAccent)
                    .foregroundStyle(.black)
                }
                .padding()
            } else if isCurrent && posters.images[clip.file] == nil {
                ProgressView()
                    .tint(.stationAccent)
                    .accessibilityLabel("Loading video")
            }
        }
    }

    private func footer(bottomInset: CGFloat) -> some View {
        VStack(spacing: 0) {
            ZStack(alignment: .trailing) {
                if isFastForwarding && shouldPlay {
                    Label("2×", systemImage: "forward.fill")
                        .font(.footnote.weight(.semibold).monospacedDigit())
                        .foregroundStyle(.white)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 7)
                        .background(.black.opacity(0.6), in: Capsule())
                        .frame(maxWidth: .infinity)
                        .allowsHitTesting(false)
                }
            }
            .frame(maxWidth: .infinity, minHeight: 44)

            if let playback = currentPlayback, let player = playback.player {
                TimelineView(.periodic(from: .now, by: 0.15)) { _ in
                    let progress = playback.seekFraction ?? player.currentTime().seconds / playback.duration
                    timeline(progress.isFinite ? min(max(progress, 0), 1) : 0, canSeek: true)
                }
            } else {
                timeline(0, canSeek: false)
            }
        }
        .padding(.horizontal, 18)
        .padding(.bottom, bottomInset + 3)
        .background {
            LinearGradient(colors: [.clear, .black.opacity(0.62)], startPoint: .top, endPoint: .bottom)
                .allowsHitTesting(false)
        }
    }

    private func control(_ label: String, symbol: String, compact: Bool = false, action: @escaping () -> Void) -> some View {
        let circleSize: CGFloat = compact ? 34 : 44
        return Button(action: action) {
            Image(systemName: symbol)
                .font((compact ? Font.footnote : .body).weight(.medium))
                .foregroundStyle(.white)
                .frame(width: circleSize, height: circleSize)
                .background(.black.opacity(compact ? 0.6 : 0.32), in: Circle())
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }

    @ViewBuilder
    private func shareControl(for clip: VideoClip) -> some View {
        if sharingClip == clip {
            ProgressView()
                .tint(.white)
                .frame(width: 34, height: 34)
                .background(.black.opacity(0.6), in: Circle())
                .frame(width: 44, height: 44)
                .accessibilityLabel("Preparing video")
        } else {
            control("Share", symbol: "square.and.arrow.up", compact: true) { share(clip) }
                .accessibilityIdentifier("feed-share")
        }
    }

    @ViewBuilder
    private func deleteControl(for clip: VideoClip) -> some View {
        if deletingClip == clip {
            ProgressView()
                .tint(.white)
                .frame(width: 34, height: 34)
                .background(.black.opacity(0.6), in: Circle())
                .frame(width: 44, height: 44)
                .accessibilityLabel("Deleting video")
        } else {
            control("Delete", symbol: "trash", compact: true) { deletionCandidate = clip }
                .accessibilityIdentifier("feed-delete")
        }
    }

    private func delete(_ clip: VideoClip) {
        guard deletingClip == nil else { return }
        deletingClip = clip
        Task {
            defer { deletingClip = nil }
            do {
                try await VideoLibrary.delete(clip)
            } catch {
                return
            }
            let next = clips.drop { $0.id != clip.id }.first { $0.file != clip.file }
                ?? clips.last { $0.file != clip.file }
            removed(clip.file)
            if let next { jump(to: next.id) }
        }
    }

    private func share(_ clip: VideoClip) {
        guard sharingClip == nil else { return }
        sharingClip = clip
        Task {
            do {
                let url = try await ClipSharing.file(for: clip)
                if activeID == clip.id { ClipSharing.present(url) }
            } catch {}
            sharingClip = nil
        }
    }

    private func timeline(_ progress: Double, canSeek: Bool) -> some View {
        GeometryReader { proxy in
            ZStack(alignment: .leading) {
                Capsule().fill(.white.opacity(0.4))
                Capsule().fill(.white).frame(width: proxy.size.width * progress)
            }
            .frame(height: 2)
            .frame(maxHeight: .infinity, alignment: .bottom)
            .contentShape(Rectangle())
            .gesture(
                // The strip sits where swipes start, so vertical drags page the feed; only taps and sideways drags scrub.
                DragGesture(minimumDistance: 0)
                    .onChanged { value in
                        let t = value.translation
                        if timelineDragPages == nil, hypot(t.width, t.height) >= 8 {
                            timelineDragPages = abs(t.height) > abs(t.width)
                        }
                        if timelineDragPages == false { seek(value.location.x, in: proxy.size.width) }
                    }
                    .onEnded { value in
                        if timelineDragPages == true {
                            let dy = value.predictedEndTranslation.height
                            if abs(dy) > 40 { withAnimation(.easeOut(duration: 0.25)) { move(dy < 0 ? 1 : -1) } }
                        } else {
                            seek(value.location.x, in: proxy.size.width)
                        }
                        timelineDragPages = nil
                    }
            )
        }
        .frame(height: 44)
        .allowsHitTesting(canSeek)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Video timeline")
        .accessibilityValue(progress.formatted(.percent.precision(.fractionLength(0))))
        .accessibilityIdentifier("feed-timeline")
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment: currentPlayback?.seek(to: progress + 0.05)
            case .decrement: currentPlayback?.seek(to: progress - 0.05)
            @unknown default: break
            }
        }
        .accessibilityHidden(!canSeek)
    }

    private func seek(_ x: CGFloat, in width: CGFloat) {
        guard width > 0 else { return }
        currentPlayback?.seek(to: x / width)
    }

    private func move(_ step: Int) {
        guard let index = clips.firstIndex(where: { $0.id == activeID }),
              clips.indices.contains(index + step) else { return }
        jump(to: clips[index + step].id)
    }

    private func jump(to id: String) {
        scrollID = id
        activate(id)
    }

    private func activate(_ id: String) {
        guard id != activeID else { return }
        if let from = clips.firstIndex(where: { $0.id == activeID }),
           let to = clips.firstIndex(where: { $0.id == id }) {
            movingBack = to < from
        }
        currentPlayback?.setPlaying(false, muted: true)
        activeID = id
        userPaused = false
        isFastForwarding = false
    }

    private func skipUnavailableClip() {
        guard let clip = unavailableClip, !isScrolling, !suspended else { return }
        // A clip that failed while it was only preloading gets one more try once it is actually on screen.
        if cache.retryOnce(clip) { return }
        // Skip the way the viewer is heading, so swiping back past a broken clip doesn't bounce them forward again.
        guard let candidate = FeedOrder.nextAvailable(
            in: clips, after: clip.id, skipping: Set(cache.unavailable.map(\.id)), backward: movingBack
        ) else { return }
        jump(to: candidate.id)
    }

    private func resumeAudio() {
        guard shouldPlay else { return }
        try? AVAudioSession.sharedInstance().setActive(true)
        applyPlayback()
    }

    private func applyPlayback() {
        currentPlayback?.setPlaying(shouldPlay, muted: isMuted, rate: isFastForwarding ? 2 : 1)
    }
}
