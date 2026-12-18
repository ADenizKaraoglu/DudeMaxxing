import SwiftUI

/// Shown for about a second at launch: the chosen app icon over a darkened collage of clip stills,
/// reshuffled every launch.
struct LaunchSplash: View {
    static let duration: Duration = .milliseconds(1100)

    private let icon = AppIconChoice.current
    @State private var stills: [UIImage] = []
    @State private var appeared = false

    var body: some View {
        ZStack {
            Color.black
            if !stills.isEmpty {
                collage
                    .brightness(-0.12)
                    .saturation(0.8)
                    .overlay(Color.black.opacity(0.55))
            }
            AppIconChoice.thumbnail(icon)
                .resizable()
                .frame(width: 120, height: 120)
                .clipShape(.rect(cornerRadius: 27, style: .continuous))
                .shadow(color: .black.opacity(0.7), radius: 24, y: 8)
                .scaleEffect(appeared ? 1 : 0.92)
                .opacity(appeared ? 1 : 0)
        }
        .ignoresSafeArea()
        .onAppear {
            withAnimation(.easeOut(duration: 0.3)) { appeared = true }
        }
        .task {
            let loaded = await Task.detached(priority: .userInitiated) { PosterCache.storedStills(count: 12) }.value
            withAnimation(.easeOut(duration: 0.2)) { stills = loaded }
        }
        .accessibilityHidden(true)
    }

    private var collage: some View {
        GeometryReader { proxy in
            let columns = 3, rows = 4, gap: CGFloat = 2
            let width = (proxy.size.width - gap * CGFloat(columns - 1)) / CGFloat(columns)
            let height = (proxy.size.height - gap * CGFloat(rows - 1)) / CGFloat(rows)
            VStack(spacing: gap) {
                ForEach(0..<rows, id: \.self) { row in
                    HStack(spacing: gap) {
                        ForEach(0..<columns, id: \.self) { column in
                            let image = stills[(row * columns + column) % stills.count]
                            Image(uiImage: image)
                                .resizable()
                                .scaledToFill()
                                .frame(width: width, height: height)
                                .clipped()
                        }
                    }
                }
            }
        }
    }
}
