import SwiftUI

/// Picks the Files folder the feed plays from, and the app icon.
struct SourceSettingsView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var showsFolderPicker = false
    @State private var folderName: String?

    /// Called after a new folder is chosen.
    let onChange: () -> Void

    var body: some View {
        NavigationStack {
            List {
                Section("Videos") {
                    Button { showsFolderPicker = true } label: {
                        HStack(spacing: 14) {
                            Image(systemName: "folder")
                                .frame(width: 24)
                                .foregroundStyle(Color.stationAccent)
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Choose folder").foregroundStyle(.primary)
                                Text(folderName ?? "Not chosen")
                                    .font(.footnote)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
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
        .onAppear {
            folderName = FolderLibrary.main.hasFolder ? (FolderLibrary.main.folder()?.name ?? "Unavailable") : nil
        }
        .fileImporter(isPresented: $showsFolderPicker, allowedContentTypes: [.folder]) { result in
            if case .success(let url) = result, (try? FolderLibrary.main.choose(url)) != nil {
                onChange()
                dismiss()
            }
        }
    }
}
