import SwiftUI

@MainActor
struct PlaylistPreviewView: View {
    let source: PlaylistSource
    @EnvironmentObject private var recipeStore: RecipeStore
    @State private var importResult = ""

    @StateObject private var coordinator = PlaylistImportCoordinator()
    @State private var apiKey = ""
    @State private var selectedIDs: Set<String> = []

    private var selectedLinks: String {
        coordinator.videos
            .filter { selectedIDs.contains($0.id) }
            .map(\.sourceURL.absoluteString)
            .joined(separator: "\n")
    }

    var body: some View {
        Form {
            Section {
                SecureField("YouTube Data API key", text: $apiKey)
#if os(iOS)
                    .textInputAutocapitalization(.never)
#endif
                    .autocorrectionDisabled()
                    .disabled(coordinator.isImporting)

                if coordinator.isImporting {
                    ProgressView("Fetching playlist videos…")
                    Button("Cancel", role: .cancel) { coordinator.cancel() }
                } else {
                    Button("Preview Videos", systemImage: "play.rectangle") {
                        selectedIDs.removeAll()
                        importResult = ""
                        coordinator.start(playlistID: source.playlistID, apiKey: apiKey)
                        apiKey = ""
                    }
                    .disabled(apiKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            } header: {
                Text("Playlist access")
            } footer: {
                Text("YouTube needs a key to list public playlist videos. Your key is not saved. The preview reads up to 500 playlist items without downloading videos.")
            }

            if !coordinator.isImporting {
                Section("Preview") {
                    Text(coordinator.errorMessage ?? coordinator.status)
                        .foregroundStyle(.secondary)

                    if !coordinator.videos.isEmpty {
                        Button("Select All") { selectedIDs = Set(coordinator.videos.map(\.id)) }
                        Button("Clear Selection") { selectedIDs.removeAll() }
                    }
                    if !importResult.isEmpty {
                        Text(importResult).foregroundStyle(.secondary)
                    }
                    if !selectedIDs.isEmpty {
                        Button("Save Recipe Drafts (\(selectedIDs.count))", systemImage: "books.vertical") {
                            let count = recipeStore.importVideos(coordinator.videos.filter { selectedIDs.contains($0.id) })
                            importResult = recipeStore.errorMessage ?? "Saved \(count) new drafts. Existing recipes were preserved."
                            if recipeStore.errorMessage == nil { selectedIDs.removeAll() }
                        }
                        ShareLink(item: selectedLinks) {
                            Label("Share selected links (\(selectedIDs.count))", systemImage: "square.and.arrow.up")
                        }
                    }

                    ForEach(coordinator.videos) { video in
                        VStack(alignment: .leading, spacing: 8) {
                            Toggle(video.title, isOn: selection(for: video.id))
                            if !video.description.isEmpty {
                                Text(video.description)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(3)
                            }
                            Link("Open on YouTube", destination: video.sourceURL)
                                .accessibilityLabel("Open \(video.title) on YouTube")
                        }
                    }
                }
            }
        }
        .navigationTitle("Playlist Preview")
        .onDisappear {
            apiKey = ""
            coordinator.cancel()
        }
    }

    private func selection(for id: String) -> Binding<Bool> {
        Binding(
            get: { selectedIDs.contains(id) },
            set: { value in
                if value { selectedIDs.insert(id) } else { selectedIDs.remove(id) }
            }
        )
    }
}
