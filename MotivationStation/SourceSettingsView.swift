import SwiftUI

/// Picks where the feed's videos come from: a Photos album or a Files folder.
struct SourceSettingsView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var showsFolderPicker = false
    @State private var albumName: String?
    @State private var folderName: String?
    @State private var active = VideoLibrary.source

    /// Called after the source or its album or folder changes.
    let onChange: () -> Void

    var body: some View {
        NavigationStack {
            List {
                Section("Source") {
                    sourceRow(.album, title: "Photos album", symbol: "photo.on.rectangle", detail: albumName)
                    sourceRow(.folder, title: "Files folder", symbol: "folder", detail: folderName)
                }
                Section {
                    NavigationLink("Choose album") {
                        AlbumPickerView { album in
                            AlbumLibrary.choose(album)
                            select(.album)
                        }
                    }
                    .accessibilityIdentifier("choose-album")
                    Button("Choose folder") { showsFolderPicker = true }
                        .accessibilityIdentifier("choose-folder")
                }
                Section {
                    AppIconRow()
                }
            }
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
        .tint(.stationAccent)
        .onAppear(perform: loadNames)
        .fileImporter(isPresented: $showsFolderPicker, allowedContentTypes: [.folder]) { result in
            if case .success(let url) = result, (try? FolderLibrary.choose(url)) != nil {
                select(.folder)
            }
        }
    }

    private func sourceRow(_ source: VideoSource, title: String, symbol: String, detail: String?) -> some View {
        Button {
            if VideoLibrary.isConfigured(source) {
                select(source)
            } else if source == .folder {
                showsFolderPicker = true
            }
        } label: {
            HStack(spacing: 14) {
                Image(systemName: symbol)
                    .frame(width: 24)
                    .foregroundStyle(Color.stationAccent)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).foregroundStyle(.primary)
                    Text(detail ?? "Not chosen")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                if active == source {
                    Image(systemName: "checkmark")
                        .fontWeight(.semibold)
                        .foregroundStyle(Color.stationAccent)
                }
            }
        }
        .disabled(source == .album && albumName == nil)
        .accessibilityIdentifier("source-\(source.rawValue)")
        .accessibilityAddTraits(active == source ? .isSelected : [])
    }

    private func select(_ source: VideoSource) {
        VideoLibrary.source = source
        active = source
        onChange()
        dismiss()
    }

    private func loadNames() {
        albumName = AlbumLibrary.album()?.name
        folderName = FolderLibrary.hasFolder ? (FolderLibrary.folder()?.name ?? "Unavailable") : nil
    }
}

private struct AlbumPickerView: View {
    @State private var albums: [PhotoAlbum]?
    @State private var denied = false

    let onPick: (PhotoAlbum) -> Void

    var body: some View {
        List {
            if denied {
                Text("Allow Photos access in Settings to pick an album.")
                    .foregroundStyle(.secondary)
            } else if let albums, albums.isEmpty {
                Text("No albums with videos.")
                    .foregroundStyle(.secondary)
            } else if let albums {
                ForEach(albums) { album in
                    Button {
                        onPick(album)
                    } label: {
                        HStack {
                            Text(album.name).foregroundStyle(.primary)
                            Spacer()
                            Text("\(album.videoCount)")
                                .monospacedDigit()
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            } else {
                ProgressView()
            }
        }
        .navigationTitle("Albums")
        .task {
            guard await AlbumLibrary.requestAccess() else {
                denied = true
                return
            }
            albums = AlbumLibrary.albums()
        }
    }
}
