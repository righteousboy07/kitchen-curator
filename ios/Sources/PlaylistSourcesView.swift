import SwiftUI

struct PlaylistSourcesView: View {
    @EnvironmentObject private var sources: PlaylistSourceStore
    @State private var playlistURL = ""

    var body: some View {
        Form {
            Section {
                TextField("Paste YouTube playlist URL", text: $playlistURL)
#if os(iOS)
                    .textInputAutocapitalization(.never)
                    .keyboardType(.URL)
                    .textContentType(.URL)
#endif
                    .autocorrectionDisabled()
                    .accessibilityLabel("YouTube playlist URL")
                Button("Save Playlist", systemImage: "plus") {
                    sources.add(playlistURL)
                    if sources.errorMessage == nil { playlistURL = "" }
                }
                .disabled(playlistURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            } header: {
                Text("Recipe playlists")
            } footer: {
                Text("Save a playlist, then tap it to preview its videos. Saving the URL itself does not contact YouTube.")
            }

            Section("Saved Playlists") {
                if sources.sources.isEmpty {
                    Text("No playlists added yet.")
                        .foregroundStyle(.secondary)
                }
                ForEach(sources.sources) { source in
                    NavigationLink {
                        PlaylistPreviewView(source: source)
                    } label: {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(source.playlistID).font(.headline)
                            Text(source.url.absoluteString)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .lineLimit(2)
                        }
                    }
                }
                .onDelete(perform: sources.delete)
            }
        }
        .navigationTitle("Playlist Sources")
        .alert("Playlist Issue", isPresented: Binding(
            get: { sources.errorMessage != nil },
            set: { _ in sources.clearError() }
        )) {
            Button("OK", role: .cancel) { sources.clearError() }
        } message: {
            Text(sources.errorMessage ?? "")
        }
    }
}
