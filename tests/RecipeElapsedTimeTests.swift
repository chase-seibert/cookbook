import Foundation

@main
struct RecipeElapsedTimeTests {
    static func main() throws {
        let legacy = Data(#"{"id":"legacy","title":"Legacy","category":"General","sourceFile":"","sourceSection":"","introduction":"","ingredients":[],"steps":[],"tips":[],"healthierOptions":[]}"#.utf8)
        let original = try JSONDecoder().decode(Recipe.self, from: legacy)
        try require(original.totalTimeMinutes == nil, "older recipe JSON should decode with an unknown total")

        var updated = original
        updated.totalTimeMinutes = 95
        let roundTrip = try JSONDecoder().decode(Recipe.self, from: JSONEncoder().encode(updated))
        try require(roundTrip.totalTimeMinutes == 95, "encoding should preserve elapsed minutes")
        try require(roundTrip.replacingTitle("Renamed").totalTimeMinutes == 95, "copy paths should preserve elapsed minutes")

        let catalogData = try Data(contentsOf: URL(fileURLWithPath: "ios/Cookbook/Resources/recipes.json"))
        let catalog = try JSONDecoder().decode(CookbookCatalog.self, from: catalogData)
        try require(catalog.recipes.first(where: { $0.id == "lasagna" })?.totalTimeMinutes == 270, "generated bundled metadata should emit the expected total")
        try require(catalog.recipes.first(where: { $0.id == "caesar" })?.totalTimeMinutes == nil, "a recipe without reviewed metadata should remain unknown")
        print("Recipe elapsed-time Codable and catalog checks passed")
    }

    static func require(_ condition: @autoclosure () -> Bool, _ message: String) throws {
        if !condition() { throw TestFailure(message: message) }
    }
}

struct TestFailure: Error, CustomStringConvertible {
    let message: String
    var description: String { message }
}
