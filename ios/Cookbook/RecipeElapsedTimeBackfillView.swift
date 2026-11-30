import SwiftUI
import SwiftData

struct RecipeElapsedTimeBackfillView: View {
    @Environment(\.modelContext) private var context
    @AppStorage("openAIModel") private var model = "gpt-6-astra"
    @Query private var paprika: [ImportedPaprikaRecipe]
    @Query private var web: [ImportedWebRecipe]
    @Query private var magazine: [ImportedMagazineRecipe]
    @State private var isRunning = false
    @State private var shouldStop = false
    @State private var backfillTask: Task<Void, Never>?
    @State private var attemptedIDs = Set<String>()
    @State private var completedCount = 0
    @State private var skippedCount = 0
    @State private var status = ""
    @State private var unresolved: [String] = []

    private var recipeCount: Int { CookbookCatalog.bundled.recipes.count + paprika.count + web.count + magazine.count }
    private var missingCount: Int {
        CookbookCatalog.bundled.recipes.filter { $0.totalTimeMinutes == nil }.count
            + paprika.filter { $0.recipe?.totalTimeMinutes == nil }.count
            + web.filter { $0.recipe?.totalTimeMinutes == nil }.count
            + magazine.filter { $0.recipe?.totalTimeMinutes == nil }.count
    }

    var body: some View {
        List {
            Section {
                Text("Start estimates missing recipes using the configured OpenAI model. Deleted imports are included. Each successful estimate is saved immediately. Errors are skipped, and the run continues with the next recipe.")
                    .font(.footnote).foregroundStyle(.secondary)
                LabeledContent("Recipes", value: "\(recipeCount)")
                LabeledContent("Missing totals", value: "\(missingCount)")
                HStack {
                    Button("Start", systemImage: "play.fill") { startBackfill() }
                        .disabled(isRunning || missingCount == 0)
                    Spacer()
                    Button("Stop", systemImage: "stop.fill", role: .destructive) { stopBackfill() }
                        .disabled(!isRunning)
                }
                if !status.isEmpty { Text(status).font(.footnote).foregroundStyle(.secondary) }
            }
            if !unresolved.isEmpty {
                Section("Unresolved recipes") {
                    ForEach(unresolved, id: \.self) { Text($0).font(.footnote) }
                }
            }
        }
        .navigationTitle("Recipe total times")
    }

    @MainActor private func startBackfill() {
        guard !isRunning, missingCount > 0 else { return }
        isRunning = true
        shouldStop = false
        attemptedIDs.removeAll()
        completedCount = 0
        skippedCount = 0
        unresolved.removeAll()
        status = "Starting backfill…"
        backfillTask = Task { await runBackfill() }
    }

    @MainActor private func stopBackfill() {
        guard isRunning else { return }
        shouldStop = true
        status = "Stopping…"
        backfillTask?.cancel()
    }

    @MainActor private func runBackfill() async {
        defer {
            isRunning = false
            backfillTask = nil
        }
        let key = KeychainKey.read()
        guard !key.isEmpty else {
            status = "Add an OpenAI API key in Settings, then try again."
            return
        }

        while !Task.isCancelled && !shouldStop {
            let unreadableIDs = paprika.filter { $0.recipe == nil }.map(\.id)
                + web.filter { $0.recipe == nil }.map(\.id)
                + magazine.filter { $0.recipe == nil }.map(\.id)
            unresolved = Array(Set(unresolved + unreadableIDs)).sorted()
            guard let candidate = missingRecipeCandidates().randomElement() else {
                if !unreadableIDs.isEmpty {
                    status = "Finished: saved \(completedCount), skipped \(skippedCount). Some imported records could not be decoded."
                } else if skippedCount > 0 {
                    status = "Finished: saved \(completedCount), skipped \(skippedCount). Start again to retry skipped recipes."
                } else {
                    status = "Finished: estimated \(completedCount) recipe(s); all available recipes now have totals."
                }
                return
            }
            attemptedIDs.insert(candidate.attemptID)
            status = "Estimating \(candidate.recipe.title)… (\(completedCount) saved)"
            do {
                let estimate = try await RecipeElapsedTimeEstimator.estimate(
                    title: candidate.recipe.title,
                    introduction: candidate.recipe.introduction,
                    ingredients: candidate.recipe.ingredients.map { "\($0.quantity) \($0.name)" },
                    instructions: candidate.recipe.steps.map(\.instruction),
                    model: model,
                    key: key
                )
                try Task.checkCancellation()
                guard !shouldStop else { break }
                try candidate.save(estimate)
                completedCount += 1
                status = "Saved \(estimate) minutes for \(candidate.recipe.title). Continuing…"
            } catch {
                if Task.isCancelled || shouldStop { break }
                skippedCount += 1
                unresolved.append("\(candidate.recipe.title): \(error.localizedDescription)")
                status = "Skipped \(candidate.recipe.title) after an error; continuing with the next recipe."
            }
        }
        status = "Stopped after saving \(completedCount) recipe(s). Start again to resume."
    }

    @MainActor private func missingRecipeCandidates() -> [(recipe: Recipe, attemptID: String, save: (Int) throws -> Void)] {
        var candidates: [(recipe: Recipe, attemptID: String, save: (Int) throws -> Void)] = []
        for record in paprika where !attemptedIDs.contains("paprika:\(record.id)") {
            guard let recipe = record.recipe, recipe.totalTimeMinutes == nil else { continue }
            candidates.append((recipe, "paprika:\(record.id)", { minutes in
                var updated = recipe
                updated.totalTimeMinutes = minutes
                record.recipeData = try JSONEncoder().encode(updated)
                try context.save()
            }))
        }
        for record in web where !attemptedIDs.contains("web:\(record.id)") {
            guard let recipe = record.recipe, recipe.totalTimeMinutes == nil else { continue }
            candidates.append((recipe, "web:\(record.id)", { minutes in
                var updated = recipe
                updated.totalTimeMinutes = minutes
                record.recipeData = try JSONEncoder().encode(updated)
                try context.save()
            }))
        }
        for record in magazine where !attemptedIDs.contains("magazine:\(record.id)") {
            guard let recipe = record.recipe, recipe.totalTimeMinutes == nil else { continue }
            candidates.append((recipe, "magazine:\(record.id)", { minutes in
                var updated = recipe
                updated.totalTimeMinutes = minutes
                record.recipeData = try JSONEncoder().encode(updated)
                try context.save()
            }))
        }
        for recipe in CookbookCatalog.bundled.recipes where recipe.totalTimeMinutes == nil && !attemptedIDs.contains("bundled:\(recipe.id)") {
            candidates.append((recipe, "bundled:\(recipe.id)", { minutes in BundledRecipeElapsedTimeStore.save(minutes, recipeID: recipe.id) }))
        }
        return candidates
    }
}
