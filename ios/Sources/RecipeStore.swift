import Foundation
import Combine

@MainActor
final class RecipeStore: ObservableObject {
    @Published private(set) var recipes: [KitchenRecipe] = []
    @Published private(set) var errorMessage: String?

    private let fileURL: URL
    private let encoder: JSONEncoder
    private let decoder: JSONDecoder

    init(fileURL: URL? = nil) {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        self.fileURL = fileURL ?? support.appendingPathComponent("KitchenCurator/recipes.json")
        encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        load()
    }

    func load() {
        do {
            guard FileManager.default.fileExists(atPath: fileURL.path) else {
                recipes = []
                errorMessage = nil
                return
            }
            let loaded = try decoder.decode([KitchenRecipe].self, from: Data(contentsOf: fileURL))
            guard loaded.allSatisfy({ $0.schemaVersion == 1 }) else {
                throw StoreError.unsupportedVersion
            }
            recipes = loaded
            errorMessage = nil
        } catch {
            errorMessage = "Unable to read saved recipes: \(error.localizedDescription)"
        }
    }

    func upsert(_ recipe: KitchenRecipe) {
        guard errorMessage == nil else { return }
        let previous = recipes
        if let index = recipes.firstIndex(where: { $0.id == recipe.id }) {
            recipes[index] = recipe
        } else {
            recipes.append(recipe)
        }
        if !save() { recipes = previous }
    }

    /// Save selected video references in one atomic transaction without overwriting edits.
    @discardableResult
    func importVideos(_ videos: [PlaylistVideo]) -> Int {
        guard errorMessage == nil else { return 0 }
        let previous = recipes
        var known = Set(recipes.compactMap { $0.sourceURL?.absoluteString })
        for video in videos {
            guard known.insert(video.sourceURL.absoluteString).inserted else { continue }
            recipes.append(KitchenRecipe(id: UUID(), title: video.title,
                sourceURL: video.sourceURL, servings: nil, ingredients: [],
                steps: [], tags: ["Needs review"], updatedAt: Date()))
        }
        let count = recipes.count - previous.count
        guard count > 0 else { return 0 }
        guard save() else { recipes = previous; return 0 }
        return count
    }

    func delete(id: UUID) {
        guard errorMessage == nil else { return }
        let previous = recipes
        recipes.removeAll { $0.id == id }
        if !save() { recipes = previous }
    }

    @discardableResult
    private func save() -> Bool {
        do {
            try FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            try encoder.encode(recipes).write(to: fileURL, options: .atomic)
            errorMessage = nil
            return true
        } catch {
            errorMessage = "Unable to save recipes: \(error.localizedDescription)"
            return false
        }
    }

    private enum StoreError: LocalizedError {
        case unsupportedVersion
        var errorDescription: String? { "Unsupported recipe schema version." }
    }
}
