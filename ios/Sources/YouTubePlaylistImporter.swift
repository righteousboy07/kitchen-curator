import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// YouTube Data API v3 playlist metadata importer.
/// Requires an API key configured by the app owner; never bundle a private key
/// in a public repository or expose a server-side credential in the iOS app.
struct YouTubePlaylistImporter {
    typealias Loader = (URLRequest) async throws -> (Data, URLResponse)

    private let apiKey: String
    private let load: Loader

    init(apiKey: String) {
        let session = URLSession(configuration: .ephemeral)
        self.init(apiKey: apiKey, load: { request in
            try await session.data(for: request)
        })
    }

    init(apiKey: String, load: @escaping Loader) {
        self.apiKey = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        self.load = load
    }

    func videos(playlistID: String, maxPages: Int = 10) async throws -> [PlaylistVideo] {
        guard !apiKey.isEmpty else { throw ImportError.missingCredentials }
        guard !playlistID.isEmpty else { throw ImportError.invalidPlaylist }
        var pageToken: String?
        var videos: [PlaylistVideo] = []
        var seen = Set<String>()

        for _ in 0..<max(1, min(maxPages, 50)) {
            try Task.checkCancellation()
            var components = URLComponents(string: "https://www.googleapis.com/youtube/v3/playlistItems")!
            components.queryItems = [
                URLQueryItem(name: "part", value: "snippet"),
                URLQueryItem(name: "playlistId", value: playlistID),
                URLQueryItem(name: "maxResults", value: "50")
            ]
            if let pageToken {
                components.queryItems?.append(URLQueryItem(name: "pageToken", value: pageToken))
            }
            guard let url = components.url else { throw ImportError.invalidPlaylist }
            var request = URLRequest(url: url)
            request.timeoutInterval = 30
            request.setValue(apiKey, forHTTPHeaderField: "X-Goog-Api-Key")
            let (data, response) = try await load(request)
            guard let http = response as? HTTPURLResponse else { throw ImportError.invalidResponse }
            guard (200...299).contains(http.statusCode) else { throw ImportError.httpStatus(http.statusCode) }
            let page = try JSONDecoder().decode(PlaylistItemsPage.self, from: data)
            for item in page.items {
                guard let id = item.snippet.resourceId?.videoId,
                      id.utf8.count == 11,
                      id.utf8.allSatisfy({ (48...57).contains($0) || (65...90).contains($0)
                          || (97...122).contains($0) || $0 == 45 || $0 == 95 }),
                      seen.insert(id).inserted else { continue }
                var watchURL = URLComponents()
                watchURL.scheme = "https"
                watchURL.host = "www.youtube.com"
                watchURL.path = "/watch"
                watchURL.queryItems = [URLQueryItem(name: "v", value: id)]
                guard let sourceURL = watchURL.url else { continue }
                videos.append(PlaylistVideo(id: id, title: item.snippet.title,
                                            description: item.snippet.description ?? "", sourceURL: sourceURL))
            }
            guard let next = page.nextPageToken, !next.isEmpty, next != pageToken else { break }
            pageToken = next
        }
        return videos
    }

    enum ImportError: LocalizedError {
        case missingCredentials, invalidPlaylist, invalidResponse, httpStatus(Int)
        var errorDescription: String? {
            switch self {
            case .missingCredentials: "YouTube API access has not been configured."
            case .invalidPlaylist: "Playlist ID is missing."
            case .invalidResponse: "YouTube returned an invalid response."
            case .httpStatus(let status): "YouTube request failed (HTTP \(status))."
            }
        }
    }
}

struct PlaylistVideo: Identifiable, Hashable {
    let id: String
    let title: String
    let description: String
    let sourceURL: URL
}

private struct PlaylistItemsPage: Decodable {
    let nextPageToken: String?
    let items: [Item]

    struct Item: Decodable {
        let snippet: Snippet
    }
    struct Snippet: Decodable {
        let title: String
        let description: String?
        let resourceId: ResourceID?
    }
    struct ResourceID: Decodable {
        let videoId: String?
    }
}
