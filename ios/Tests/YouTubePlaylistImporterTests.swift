import XCTest
@testable import KitchenCurator

final class YouTubePlaylistImporterTests: XCTestCase {
    func testPublicPlaylistRequestsPageTokensAndKeepsUniqueVideoLinks() async throws {
        var observedTokens: [String?] = []
        let importer = YouTubePlaylistImporter(apiKey: "  test-key  ") { request in
            let url = try XCTUnwrap(request.url)
            let query = try XCTUnwrap(URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems)
            XCTAssertEqual(url.scheme, "https")
            XCTAssertEqual(url.host, "www.googleapis.com")
            XCTAssertEqual(url.path, "/youtube/v3/playlistItems")
            XCTAssertEqual(query.first(where: { $0.name == "playlistId" })?.value, "PLFixture")
            XCTAssertFalse(query.contains(where: { $0.name == "key" }))
            XCTAssertEqual(request.value(forHTTPHeaderField: "X-Goog-Api-Key"), "test-key")
            let token = query.first(where: { $0.name == "pageToken" })?.value
            observedTokens.append(token)

            let response = try XCTUnwrap(HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil))
            let payload = token == nil
                ? """
                {"nextPageToken":"next123","items":[
                  {"snippet":{"title":"Irish Christmas Ham","description":"First source","resourceId":{"videoId":"aaaaabbbbc1"}}},
                  {"snippet":{"title":"Missing Video","resourceId":{}}}
                ]}
                """
                : """
                {"items":[
                  {"snippet":{"title":"Duplicate title","resourceId":{"videoId":"aaaaabbbbc1"}}},
                  {"snippet":{"title":"Welsh Cakes","resourceId":{"videoId":"dddddeeeef2"}}},
                  {"snippet":{"title":"Invalid video ID","resourceId":{"videoId":"abc&bad=1!?"}}}
                ]}
                """

            return (Data(payload.utf8), response)
        }

        let videos = try await importer.videos(playlistID: "PLFixture")
        XCTAssertEqual(observedTokens, [nil, "next123"])
        XCTAssertEqual(videos.map(\.id), ["aaaaabbbbc1", "dddddeeeef2"])
        XCTAssertEqual(videos.map(\.title), ["Irish Christmas Ham", "Welsh Cakes"])
        XCTAssertEqual(videos[0].description, "First source")
        XCTAssertEqual(videos.map(\.sourceURL.absoluteString), [
            "https://www.youtube.com/watch?v=aaaaabbbbc1",
            "https://www.youtube.com/watch?v=dddddeeeef2"
        ])
    }

    func testBlankAPIKeyFailsBeforeSendingARequest() async {
        let importer = YouTubePlaylistImporter(apiKey: " ") { _ in
            XCTFail("No request should be made without credentials")
            throw URLError(.badURL)
        }

        do {
            _ = try await importer.videos(playlistID: "PLFixture")
            XCTFail("Expected missing credentials")
        } catch YouTubePlaylistImporter.ImportError.missingCredentials {
            // Expected.
        } catch {
            XCTFail("Unexpected error: \(error)")
        }
    }

    func testHTTPFailureDoesNotExposeCredentialsOrResponseBody() async {
        let importer = YouTubePlaylistImporter(apiKey: "fixture-secret") { request in
            let url = try XCTUnwrap(request.url)
            let response = try XCTUnwrap(HTTPURLResponse(url: url, statusCode: 403, httpVersion: nil, headerFields: nil))
            return (Data("sensitive response body".utf8), response)
        }

        do {
            _ = try await importer.videos(playlistID: "PLFixture")
            XCTFail("Expected an HTTP error")
        } catch {
            XCTAssertEqual(error.localizedDescription, "YouTube request failed (HTTP 403).")
        }
    }
}
