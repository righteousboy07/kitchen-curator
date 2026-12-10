import Foundation
import Combine

/// Tracks import state separately from saved playlist URLs.
/// An API key must be supplied securely at runtime.
@MainActor
final class PlaylistImportCoordinator: ObservableObject {
    @Published private(set) var isImporting = false
    @Published private(set) var videos: [PlaylistVideo] = []
    @Published private(set) var status = "Enter a key to preview the playlist."
    @Published private(set) var errorMessage: String?
    private var task: Task<Void, Never>?

    func start(playlistID: String, apiKey: String) {
        guard !isImporting else { return }
        isImporting = true
        errorMessage = nil
        videos = []
        status = "Fetching playlist videos…"
        task = Task {
            defer { isImporting = false; task = nil }
            do {
                let fetched = try await YouTubePlaylistImporter(apiKey: apiKey).videos(playlistID: playlistID)
                try Task.checkCancellation()
                videos = fetched
                status = fetched.isEmpty ? "No videos found." : "Found \(fetched.count) unique videos."
            } catch {
                if Task.isCancelled || error is CancellationError || (error as? URLError)?.code == .cancelled {
                    status = "Preview cancelled."
                } else {
                    let message = (error as? YouTubePlaylistImporter.ImportError)?.errorDescription
                    errorMessage = message ?? "Couldn’t load the playlist. Check your connection and try again."
                    status = "Preview failed."
                }
            }
        }
    }

    func cancel() {
        task?.cancel()
    }
}
