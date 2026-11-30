import SwiftUI
import SwiftData
import EventKit
import Security
import UIKit
import PhotosUI

enum DefaultDinnerTimePreference {
    static let key = "defaultDinnerTimeMinutes"
    static let fallbackMinutes = 18 * 60

    static var minutes: Int {
        let defaults = UserDefaults.standard
        guard defaults.object(forKey: key) != nil else { return fallbackMinutes }
        return min(max(defaults.integer(forKey: key), 0), 23 * 60 + 59)
    }

    static func date(on day: Date, minutes: Int = minutes) -> Date {
        let boundedMinutes = min(max(minutes, 0), 23 * 60 + 59)
        return Calendar.current.date(
            bySettingHour: boundedMinutes / 60,
            minute: boundedMinutes % 60,
            second: 0,
            of: day
        ) ?? day
    }
}

struct SettingsView: View {
    @Binding var incomingPaprikaURL: URL?
    @AppStorage("reminderListID") private var reminderListID = ""
    @AppStorage("aiProvider") private var aiProvider = "openai"
    @AppStorage("openAIModel") private var openAIModel = "gpt-6-astra"
    @AppStorage(DefaultDinnerTimePreference.key) private var defaultDinnerTimeMinutes = DefaultDinnerTimePreference.fallbackMinutes
    @State private var reminderListName = "Not selected"
    @State private var reminderLists: [ReminderListChoice] = []
    @State private var status: String?
    @State private var exportURL: URL?
    @State private var markdownRecipeExportURL: URL?
    @State private var htmlRecipeExportURL: URL?
    @State private var exportingRecipeDocuments = false
    @State private var paprikaExportURL: URL?
    @State private var paprikaExportCount = 0
    @State private var exportingPaprika = false
    @State private var showingPaprikaExportSelector = false
    @State private var markdownURL: URL?
    @State private var showingPaprikaImporter = false
    @State private var importReview: PaprikaImportReviewSession?
    @State private var webCapture: PaprikaShareInbox.WebCapture?
    @State private var showingMagazineCamera = false
    @State private var showingMagazineReview = false
    @State private var magazineImageData: Data?
    @State private var magazineCaptureDate: Date?
    @State private var pickedMagazinePhoto: PhotosPickerItem?
    @State private var webCapturePendingURL: URL?
    @State private var processingShareURL: URL?
    @Query(sort: \RecipeNote.updatedAt, order: .reverse) private var notes: [RecipeNote]
    @Query private var importedRecords: [ImportedPaprikaRecipe]
    @Query(sort: \ImportedWebRecipe.capturedAt, order: .reverse) private var importedWebRecords: [ImportedWebRecipe]
    @Query(sort: \ImportedMagazineRecipe.capturedAt, order: .reverse) private var importedMagazineRecords: [ImportedMagazineRecipe]
    @Query private var deletedRecipes: [DeletedRecipe]
    @Query private var titleOverrides: [RecipeTitleOverride]
    @Query(sort: \PaprikaImportRun.createdAt, order: .reverse) private var paprikaImportRuns: [PaprikaImportRun]
    @Query private var recipePhotos: [RecipePhoto]
    private let reminderStore = EKEventStore()

    private var activeRecipeCount: Int {
        let bundledCount = CookbookCatalog.bundled.recipes.count - deletedRecipes.count
        let paprikaCount = importedRecords.filter { $0.deletedAt == nil }.compactMap(\.recipe).count
        let webCaptureCount = importedWebRecords.filter { $0.deletedAt == nil }.compactMap(\.recipe).count
        let magazineCount = importedMagazineRecords.filter { $0.deletedAt == nil }.compactMap(\.recipe).count
        return bundledCount + paprikaCount + webCaptureCount + magazineCount
    }

    private var deletedRecipeCount: Int {
        importedRecords.filter { $0.deletedAt != nil }.count
            + importedWebRecords.filter { $0.deletedAt != nil }.count
            + importedMagazineRecords.filter { $0.deletedAt != nil }.count
            + deletedRecipes.count
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Library") {
                    SettingsGroupLabel(title: "Categories")
                    NavigationLink {
                        RecipeCategoryManagerView()
                    } label: {
                        Label("Manage categories", systemImage: "folder")
                    }
                    Text("Choose the Recipes list sections and the default category for unmatched imports.").font(.footnote).foregroundStyle(.secondary)
                    NavigationLink {
                        RecipeBrowserView(showingDeletedRecipes: true, managesNavigationStack: false, screenTitle: "Deleted recipes")
                    } label: {
                        Label("Deleted recipes (\(deletedRecipeCount))", systemImage: "trash")
                    }
                    Text("Recipes you delete can be restored from this list.").font(.footnote).foregroundStyle(.secondary)
                    SettingsGroupLabel(title: "Recipe notes")
                    Text("\(notes.filter { $0.deletedAt == nil }.count) saved notes")
                    Button("Export notes with timestamps") { exportNotes() }
                    if let exportURL { ShareLink(item: exportURL) { Label("Share JSON export", systemImage: "square.and.arrow.up") } }
                    if let markdownURL { ShareLink(item: markdownURL) { Label("Share Markdown companion", systemImage: "doc.text") } }
                    Text("Exports preserve each note's original text, recipe ID, optional step ID, and creation/update timestamps.").font(.footnote).foregroundStyle(.secondary)
                    SettingsGroupLabel(title: "Recipe activity")
                    NavigationLink {
                        RecipeUsageStatsView()
                    } label: {
                        Label("Recipe popularity counts", systemImage: "chart.bar")
                    }
                    Text("Counts are stored on this device only. They are a local usage signal, not cross-user popularity data.").font(.footnote).foregroundStyle(.secondary)
                }
                Section("Cooking") {
                    DatePicker("Default dinner time", selection: defaultDinnerTimeBinding, displayedComponents: [.hourAndMinute])
                    Text("New recipes added to Dinner will start at this time.").font(.footnote).foregroundStyle(.secondary)
                    SettingsGroupLabel(title: "Grocery list")
                    if reminderLists.isEmpty { LabeledContent("Reminders list", value: reminderListName) }
                    else { Picker("Reminders list", selection: $reminderListID) {
                        Text("Select a list").tag("")
                        ForEach(reminderLists) { Text($0.title).tag($0.id) }
                    }.onChange(of: reminderListID) { _, id in
                        if let choice = reminderLists.first(where: { $0.id == id }) { reminderListName = choice.title; UserDefaults.standard.set(choice.title, forKey: "reminderListName") }
                    } }
                    Button("Load Reminders lists") { Task { await loadReminderLists() } }
                    Text("Cookbook checks the selected list for duplicate incomplete items before adding quantity-free ingredients.").font(.footnote).foregroundStyle(.secondary)
                }
                Section("Family") {
                    NavigationLink {
                        FamilyMembersSettingsView()
                    } label: {
                        Label("Manage family members", systemImage: "person.2")
                    }
                    Text("Add people who can rate recipes. Names must be unique.").font(.footnote).foregroundStyle(.secondary)
                }
                Section("Import") {
                    SettingsGroupLabel(title: "Capture from Safari")
                    Label("Capture a recipe in Safari", systemImage: "safari")
                    Text("In Safari, tap Share and choose Cookbook. The page is captured automatically. iOS returns you to Safari after the share extension finishes; open Cookbook to review and save it.").font(.footnote).foregroundStyle(.secondary)
                    Text("Page text is extracted with your configured OpenAI model. Cookbook also tries the photo URL supplied by Safari, using a normal image request.").font(.footnote).foregroundStyle(.secondary)
                    ForEach(importedWebRecords.filter { $0.deletedAt == nil }.prefix(3), id: \.id) { record in
                        if let recipe = record.recipe {
                            NavigationLink { RecipeDetailView(recipe: recipe) } label: {
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(recipe.title)
                                    Text("\(recipe.provenance?.tagLabel ?? "Safari") · \(record.capturedAt.formatted(date: .abbreviated, time: .shortened))")
                                        .font(.caption).foregroundStyle(.secondary)
                                }
                            }
                        }
                    }
                    if importedWebRecords.contains(where: { $0.deletedAt == nil }) {
                        NavigationLink("All Safari captures (\(importedWebRecords.filter { $0.deletedAt == nil }.count))") {
                            SafariRecipeImportHistoryView(records: importedWebRecords.filter { $0.deletedAt == nil })
                        }
                    }
                    SettingsGroupLabel(title: "Magazine recipe photos")
                    PhotosPicker(selection: $pickedMagazinePhoto, matching: .images) {
                        Label("Choose recipe photo…", systemImage: "photo")
                    }
                    Button { showingMagazineCamera = true } label: {
                        Label("Take recipe photo…", systemImage: "camera")
                    }.disabled(!UIImagePickerController.isSourceTypeAvailable(.camera))
                    Text("Choose one clear recipe page. Cookbook extracts the text with your configured OpenAI model; review and edit it before saving. The photo is sent for extraction and is not kept with the recipe.")
                        .font(.footnote).foregroundStyle(.secondary)
                    ForEach(importedMagazineRecords.filter { $0.deletedAt == nil }.prefix(3), id: \.id) { record in
                        if let recipe = record.recipe {
                            NavigationLink { RecipeDetailView(recipe: recipe) } label: {
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(recipe.title)
                                    Text("Magazine photo · \(record.capturedAt.formatted(date: .abbreviated, time: .shortened))")
                                        .font(.caption).foregroundStyle(.secondary)
                                }
                            }
                        }
                    }
                    if importedMagazineRecords.contains(where: { $0.deletedAt == nil }) {
                        NavigationLink("All magazine photo imports (\(importedMagazineRecords.filter { $0.deletedAt == nil }.count))") {
                            MagazineRecipeImportHistoryView()
                        }
                    }
                    SettingsGroupLabel(title: "Paprika files")
                    Button { showingPaprikaImporter = true } label: { Label("Import Paprika recipes…", systemImage: "square.and.arrow.down") }
                    Text("Review recipes before adding them. Paprika imports stay on this device and are marked internally.").font(.footnote).foregroundStyle(.secondary)
                    ForEach(paprikaImportRuns.prefix(3), id: \.id) { run in PaprikaImportRunRow(run: run) }
                    if paprikaImportRuns.count > 3 {
                        NavigationLink("All Paprika import runs (\(paprikaImportRuns.count))") { PaprikaImportHistoryView() }
                    }
                }
                Section("Export") {
                    SettingsGroupLabel(title: "Paprika collection")
                    Button {
                        paprikaExportURL = nil
                        paprikaExportCount = 0
                        showingPaprikaExportSelector = true
                    } label: {
                        Label(exportingPaprika ? "Preparing export…" : "Choose recipes to export…", systemImage: "square.and.arrow.up")
                    }.disabled(exportingPaprika)
                    if let paprikaExportURL {
                        ShareLink(item: paprikaExportURL) { Label("Share last Paprika export…", systemImage: "square.and.arrow.up") }
                    }
                    Text("Paprika export offers Search, Source / Collection, and Individual modes. Markdown and HTML exports include the full active library.").font(.footnote).foregroundStyle(.secondary)
                    Button {
                        Task { await exportRecipeCollection(format: .markdown) }
                    } label: {
                        Label(exportingRecipeDocuments ? "Preparing export…" : "Export all recipes as Markdown…", systemImage: "doc.zipper")
                    }.disabled(exportingRecipeDocuments)
                    if let markdownRecipeExportURL {
                        ShareLink(item: markdownRecipeExportURL) { Label("Share Markdown archive", systemImage: "square.and.arrow.up") }
                    }
                    Button {
                        Task { await exportRecipeCollection(format: .html) }
                    } label: {
                        Label(exportingRecipeDocuments ? "Preparing export…" : "Export all recipes as HTML…", systemImage: "chevron.left.forwardslash.chevron.right")
                    }.disabled(exportingRecipeDocuments)
                    if let htmlRecipeExportURL {
                        ShareLink(item: htmlRecipeExportURL) { Label("Share HTML cookbook", systemImage: "square.and.arrow.up") }
                    }
                    Text("Exports every active bundled and imported recipe, regardless of browse filters. Markdown is a ZIP archive with one recipe per file; HTML is a standalone cookbook.").font(.footnote).foregroundStyle(.secondary)
                }
                Section("AI & images") {
                    OpenAIKeySettingsSection()
                    SettingsGroupLabel(title: "Recipe images")
                    NavigationLink {
                        ImageGenerationSettingsView()
                    } label: {
                        Label("Generate missing recipe covers", systemImage: "sparkles")
                    }
                    Text("Choose an image provider and review or undo previous batch runs.").font(.footnote).foregroundStyle(.secondary)
                    SettingsGroupLabel(title: "Dinner planning")
                    Picker("AI provider", selection: $aiProvider) { Text("OpenAI (cloud)").tag("openai"); Text("On-device").tag("on-device") }
                    if aiProvider == "openai" {
                        TextField("Model", text: $openAIModel).textInputAutocapitalization(.never).autocorrectionDisabled()
                    } else {
                        Text("Requires iOS 26 or later, an Apple Intelligence-capable iPhone, Apple Intelligence enabled, a supported language and region, and the on-device model ready. The plan is generated on this iPhone; there is no cloud fallback.").font(.footnote).foregroundStyle(.secondary)
                    }
                    Text("Provider choice is explicit. The on-device option never falls back to the cloud.").font(.footnote).foregroundStyle(.secondary)
                }
#if DEBUG
                Section("Developer") {
                    NavigationLink {
                        RecipeElapsedTimeBackfillView()
                    } label: {
                        Label("Backfill recipe total times", systemImage: "clock.arrow.circlepath")
                    }
                    Text("Runs on demand, one recipe per tap. Progress is saved after each estimate.").font(.footnote).foregroundStyle(.secondary)
                }
#endif
                Section("About") { LabeledContent("Recipe catalog", value: "\(activeRecipeCount) recipes · offline") }
            }
            .navigationTitle("Settings")
            .onAppear {
                reminderListName = UserDefaults.standard.string(forKey: "reminderListName") ?? "Not selected"
                if let incomingPaprikaURL {
                    processIncomingShare(incomingPaprikaURL)
                } else if let pendingURL = PaprikaShareInbox.nextPendingURL() {
                    processIncomingShare(pendingURL)
                }
            }
            .fileImporter(isPresented: $showingPaprikaImporter, allowedContentTypes: PaprikaFileType.supported, allowsMultipleSelection: false, onCompletion: handlePaprikaSelection)
            .sheet(item: $importReview, onDismiss: openNextPendingPaprikaShare) { session in PaprikaImportReviewView(session: session) }
            .sheet(isPresented: $showingMagazineCamera, onDismiss: {
                if magazineImageData != nil { showingMagazineReview = true }
            }) {
                CameraCaptureView { image in
                    magazineImageData = MagazineRecipeImage.prepare(image)
                    magazineCaptureDate = .now
                }
            }
            .sheet(isPresented: $showingMagazineReview, onDismiss: { magazineImageData = nil; magazineCaptureDate = nil }) {
                if let magazineImageData, let magazineCaptureDate {
                    MagazineRecipeImportReviewView(imageData: magazineImageData, capturedAt: magazineCaptureDate, model: openAIModel)
                }
            }
            .sheet(isPresented: Binding(get: { webCapture != nil }, set: { if !$0 { webCapture = nil } }), onDismiss: {
                if let webCapturePendingURL { PaprikaShareInbox.removeIfPending(webCapturePendingURL) }
                webCapturePendingURL = nil
                processingShareURL = nil
                openNextPendingPaprikaShare()
            }) {
                if let webCapture { WebRecipeImportReviewView(capture: webCapture, model: openAIModel) }
            }
            .sheet(isPresented: $showingPaprikaExportSelector) {
                NavigationStack {
                    if let paprikaExportURL {
                        PaprikaExportReadyView(url: paprikaExportURL, recipeCount: paprikaExportCount) {
                            showingPaprikaExportSelector = false
                        }
                    } else {
                        PaprikaExportSelectorView(
                            recipes: activePaprikaRecipes,
                            sourceChoices: paprikaExportSources,
                            collectionChoices: paprikaExportCollections,
                            exportDates: paprikaExportDates,
                            isExporting: $exportingPaprika
                        ) { selectedRecipeIDs in
                            Task {
                                let didExport = await exportPaprikaRecipes(selectedRecipeIDs: selectedRecipeIDs)
                                if !didExport { showingPaprikaExportSelector = false }
                            }
                        }
                    }
                }
            }
            .onChange(of: incomingPaprikaURL) { _, url in
                guard let url else { return }
                processIncomingShare(url)
            }
            .onChange(of: pickedMagazinePhoto) { _, item in
                guard let item else { return }
                Task {
                    defer { pickedMagazinePhoto = nil }
                    guard let data = try? await item.loadTransferable(type: Data.self),
                          let image = UIImage(data: data),
                          let prepared = MagazineRecipeImage.prepare(image) else {
                        status = "That photo could not be opened. Choose a JPEG, PNG, or HEIC image and try again."
                        return
                    }
                    magazineImageData = prepared
                    magazineCaptureDate = .now
                    showingMagazineReview = true
                }
            }
            .alert("Cookbook", isPresented: Binding(get: { status != nil }, set: { if !$0 { status = nil } })) { Button("OK") { status = nil } } message: { Text(status ?? "") }
        }
    }

    private var defaultDinnerTimeBinding: Binding<Date> {
        Binding(
            get: { DefaultDinnerTimePreference.date(on: .now, minutes: defaultDinnerTimeMinutes) },
            set: { date in
                let components = Calendar.current.dateComponents([.hour, .minute], from: date)
                defaultDinnerTimeMinutes = (components.hour ?? 18) * 60 + (components.minute ?? 0)
            }
        )
    }

    private func handlePaprikaSelection(_ result: Result<[URL], Error>) {
        do {
            let urls: [URL]
            do { urls = try result.get() } catch is CancellationError { return }
            guard let url = urls.first else { return }
            importPaprikaFile(url)
        } catch { status = "Could not open the selected file: \(error.localizedDescription)" }
    }

    private func importPaprikaFile(_ url: URL) {
        if url.pathExtension == "webrecipecapture" {
            do {
                webCapture = try PaprikaShareInbox.readWebCapture(at: url)
                webCapturePendingURL = url
            } catch {
                PaprikaShareInbox.removeIfPending(url)
                processingShareURL = nil
                status = error.localizedDescription
            }
            return
        }
        let hasAccess = url.startAccessingSecurityScopedResource()
        defer { if hasAccess { url.stopAccessingSecurityScopedResource() } }
        do {
            let data = try Data(contentsOf: url, options: [.mappedIfSafe])
            Task {
                do {
                    let drafts = try await Task.detached(priority: .userInitiated) { try PaprikaImportReader.parse(data: data) }.value
                    PaprikaShareInbox.removeIfPending(url)
                    processingShareURL = nil
                    guard !drafts.isEmpty else { status = "This Paprika file contains no importable recipes."; return }
                    importReview = PaprikaImportReviewSession(drafts: drafts)
                } catch is CancellationError { processingShareURL = nil; return }
                catch {
                    PaprikaShareInbox.removeIfPending(url)
                    processingShareURL = nil
                    status = error.localizedDescription
                }
            }
        } catch {
            processingShareURL = nil
            status = "Could not open the selected file: \(error.localizedDescription)"
        }
    }

    private func processIncomingShare(_ url: URL) {
        incomingPaprikaURL = nil
        guard processingShareURL != url else { return }
        processingShareURL = url
        importPaprikaFile(url)
    }

    private func openNextPendingPaprikaShare() {
        guard incomingPaprikaURL == nil, processingShareURL == nil,
              let nextURL = PaprikaShareInbox.nextPendingURL() else { return }
        incomingPaprikaURL = nextURL
    }

    @MainActor private func loadReminderLists() async {
        do {
            if #available(iOS 17.0, *) { try await reminderStore.requestFullAccessToReminders() } else { try await reminderStore.requestAccess(to: .reminder) }
            reminderLists = reminderStore.calendars(for: .reminder).filter(\.allowsContentModifications).map { ReminderListChoice(id: $0.calendarIdentifier, title: $0.title) }
            guard !reminderLists.isEmpty else { status = "No writable Reminders lists are available."; return }
            if !reminderLists.contains(where: { $0.id == reminderListID }) {
                reminderListName = reminderListID.isEmpty ? "Choose a list" : "Unavailable — choose another"
                if !reminderListID.isEmpty { status = "The previously selected Reminders list is unavailable. Choose a replacement explicitly." }
            }
        } catch { status = "Reminders access is unavailable. You can allow it in iPhone Settings." }
    }

    private func exportNotes() {
        struct NoteExport: Codable { let id: UUID; let recipeID: String; let stepID: String?; let text: String; let createdAt: String; let updatedAt: String; let catalogHash: String }
        let formatter = ISO8601DateFormatter()
        let records = notes.filter { $0.deletedAt == nil }.map { NoteExport(id: $0.id, recipeID: $0.recipeID, stepID: $0.stepID, text: $0.text, createdAt: formatter.string(from: $0.createdAt), updatedAt: formatter.string(from: $0.updatedAt), catalogHash: $0.catalogHash) }
        let stamp = Int(Date().timeIntervalSince1970)
        let path = UserFiles.directory.appendingPathComponent("recipe-notes-\(stamp).json")
        let markdownPath = UserFiles.directory.appendingPathComponent("recipe-notes-\(stamp).md")
        let json = (try? JSONEncoder.pretty.encode(records)) ?? Data("[]".utf8)
        let allRecipes = (CookbookCatalog.bundled.recipes + importedRecords.compactMap(\.recipe) + importedWebRecords.compactMap(\.recipe) + importedMagazineRecords.compactMap(\.recipe)).map { RecipeTitleOverrideStore.applying($0, overrides: titleOverrides) }
        let titles = Dictionary(uniqueKeysWithValues: allRecipes.map { ($0.id, $0.title) })
        let body = records.map { record in
            "## \(titles[record.recipeID] ?? record.recipeID)\n\n- Note ID: `\(record.id.uuidString)`\n- Recipe ID: `\(record.recipeID)`\n- Step ID: \(record.stepID ?? "whole recipe")\n- Created: \(record.createdAt)\n- Updated: \(record.updatedAt)\n\n\(record.text)"
        }.joined(separator: "\n\n---\n\n")
        do { try json.write(to: path, options: .atomic); try Data(("# Cookbook notes\n\n" + body + "\n").utf8).write(to: markdownPath, options: .atomic); exportURL = path; self.markdownURL = markdownPath } catch { status = "Could not export notes: \(error.localizedDescription)" }
    }

    private var activePaprikaRecipes: [Recipe] {
        let deletedIDs = Set(deletedRecipes.map(\.recipeID))
        return (CookbookCatalog.bundled.recipes.filter { !deletedIDs.contains($0.id) }
            + importedRecords.filter { $0.deletedAt == nil }.compactMap(\.recipe)
            + importedWebRecords.filter { $0.deletedAt == nil }.compactMap(\.recipe)
            + importedMagazineRecords.filter { $0.deletedAt == nil }.compactMap(\.recipe)).map { RecipeTitleOverrideStore.applying($0, overrides: titleOverrides) }
    }

    private var paprikaExportDates: [String: RecipeExportDates] {
        var dates: [String: RecipeExportDates] = [:]
        for record in importedRecords where record.deletedAt == nil && record.recipe != nil {
            dates[record.id] = RecipeExportDates(createdAt: record.importedAt, modifiedAt: nil)
        }
        for record in importedWebRecords where record.deletedAt == nil && record.recipe != nil {
            dates[record.id] = RecipeExportDates(createdAt: record.capturedAt, modifiedAt: record.editedAt)
        }
        for record in importedMagazineRecords where record.deletedAt == nil && record.recipe != nil {
            dates[record.id] = RecipeExportDates(createdAt: record.capturedAt, modifiedAt: nil)
        }
        return dates
    }

    private var paprikaExportSources: [PaprikaExportFilterChoice] {
        let importedIDs = Set(importedRecords.filter { $0.deletedAt == nil && $0.recipe != nil }.map(\.id))
        var choices: [String: PaprikaExportFilterChoice] = [:]
        func add(_ id: String, title: String, recipeID: String) {
            var choice = choices[id] ?? PaprikaExportFilterChoice(id: id, title: title, recipeIDs: [])
            choice.recipeIDs.insert(recipeID)
            choices[id] = choice
        }

        for recipe in activePaprikaRecipes {
            if importedIDs.contains(recipe.id) { add("paprika-imports", title: "Paprika imports", recipeID: recipe.id) }
            guard let provenance = recipe.provenance else { continue }
            switch provenance.type {
            case .personalCookbook, .cookbookRepository:
                add("personal-cookbook", title: "Personal cookbook", recipeID: recipe.id)
            case .paprikaImport:
                add("paprika-imports", title: "Paprika imports", recipeID: recipe.id)
                if let source = provenanceSourceName(provenance) {
                    add("source:\(RecipeLabel.normalize(source))", title: source, recipeID: recipe.id)
                }
            case .magazinePhoto:
                add("magazine-photos", title: "Magazine photos", recipeID: recipe.id)
            case .website, .manual, .other:
                if let source = provenanceSourceName(provenance) {
                    add("source:\(RecipeLabel.normalize(source))", title: source, recipeID: recipe.id)
                }
            }
        }

        let priority = ["personal-cookbook": 0, "paprika-imports": 1]
        return choices.values.sorted {
            let left = priority[$0.id] ?? 2
            let right = priority[$1.id] ?? 2
            if left != right { return left < right }
            return $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending
        }
    }

    private func provenanceSourceName(_ provenance: RecipeProvenance) -> String? {
        let source = provenance.tagLabel.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !source.isEmpty,
              RecipeLabel.normalize(source) != RecipeLabel.normalize("Paprika"),
              RecipeLabel.normalize(source) != RecipeLabel.normalize("Personal cookbook"),
              RecipeLabel.normalize(source) != RecipeLabel.normalize("Paprika imports") else { return nil }
        return source
    }

    private var paprikaExportCollections: [PaprikaExportFilterChoice] {
        var recipeIDsByCollection: [String: Set<String>] = [:]
        var titleByCollection: [String: String] = [:]
        for recipe in activePaprikaRecipes {
            guard let title = recipe.collectionTitle?.trimmingCharacters(in: .whitespacesAndNewlines), !title.isEmpty else { continue }
            let id = RecipeLabel.normalize(title)
            titleByCollection[id] = title
            recipeIDsByCollection[id, default: []].insert(recipe.id)
        }
        return recipeIDsByCollection.map { id, recipeIDs in
            PaprikaExportFilterChoice(id: "collection:\(id)", title: titleByCollection[id] ?? id, recipeIDs: recipeIDs)
        }.sorted { $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending }
    }

    @MainActor private func exportPaprikaRecipes(selectedRecipeIDs: Set<String>) async -> Bool {
        guard !exportingPaprika else { return false }
        exportingPaprika = true
        defer { exportingPaprika = false }
        do {
            let recipes = activePaprikaRecipes.filter { selectedRecipeIDs.contains($0.id) }
            guard !recipes.isEmpty else { throw PaprikaExportError.noRecipes }
            let items = try recipes.map { try PaprikaExporter.item(for: $0, importedRecords: importedRecords, photos: recipePhotos) }
            let url = PaprikaExporter.temporaryURL(extension: "paprikarecipes")
            try await Task.detached(priority: .userInitiated) { try PaprikaExporter.writeCollection(items, to: url) }.value
            paprikaExportURL = url
            paprikaExportCount = items.count
            return true
        } catch {
            status = "Could not export Paprika recipes: \(error.localizedDescription)"
            return false
        }
    }

    private enum RecipeCollectionFormat: Equatable, Sendable {
        case markdown
        case html
    }

    @MainActor private func exportRecipeCollection(format: RecipeCollectionFormat) async {
        exportingRecipeDocuments = true
        defer { exportingRecipeDocuments = false }
        switch format {
        case .markdown: markdownRecipeExportURL = nil
        case .html: htmlRecipeExportURL = nil
        }
        do {
            let recipes = activePaprikaRecipes
            guard !recipes.isEmpty else { throw RecipeDocumentExportError.noRecipes }
            let fileExtension = format == .markdown ? "zip" : "html"
            let url = RecipeDocumentExporter.temporaryURL(extension: fileExtension)
            try await Task.detached(priority: .userInitiated) {
                switch format {
                case .markdown: try RecipeDocumentExporter.writeMarkdownArchive(recipes, to: url)
                case .html: try RecipeDocumentExporter.writeHTMLCookbook(recipes, to: url)
                }
            }.value
            switch format {
            case .markdown:
                markdownRecipeExportURL = url
                status = "Prepared a Markdown archive with \(recipes.count) recipes."
            case .html:
                htmlRecipeExportURL = url
                status = "Prepared an HTML cookbook with \(recipes.count) recipes."
            }
        } catch { status = "Could not export recipes: \(error.localizedDescription)" }
    }
}

private struct FamilyMembersSettingsView: View {
    @Environment(\.modelContext) private var context
    @Query(sort: \FamilyMember.createdAt) private var members: [FamilyMember]
    @FocusState private var isAddNameFocused: Bool
    @State private var newName = ""
    @State private var errorMessage: String?

    private var activeMembers: [FamilyMember] { members.filter(\.isActive) }
    private var inactiveMembers: [FamilyMember] { members.filter { !$0.isActive } }

    var body: some View {
        Form {
            Section("Add a person") {
                TextField("Name", text: $newName)
                    .textInputAutocapitalization(.words)
                    .focused($isAddNameFocused)
                    .submitLabel(.done)
                    .onSubmit(addMember)
                Button { addMember() } label: { Label("Add member", systemImage: "plus") }
                    .disabled(newName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
            Section("Active members (\(activeMembers.count))") {
                if activeMembers.isEmpty {
                    Text("No active members yet.").foregroundStyle(.secondary)
                }
                ForEach(activeMembers) { member in
                    NavigationLink {
                        FamilyMemberRenameView(member: member)
                    } label: {
                        Text(member.name)
                    }
                    .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                        Button("Remove", systemImage: "person.badge.minus", role: .destructive) {
                            do { try FamilyDinnerStore.removeMember(member, in: context); errorMessage = nil }
                            catch { errorMessage = error.localizedDescription }
                        }
                    }
                }
            }
            if !inactiveMembers.isEmpty {
                Section {
                    ForEach(inactiveMembers) { member in
                        HStack {
                            Text(member.name).foregroundStyle(.secondary)
                            Spacer()
                            Button("Restore", systemImage: "arrow.uturn.backward") {
                                do { try FamilyDinnerStore.restoreMember(member, in: context); errorMessage = nil }
                                catch { errorMessage = error.localizedDescription }
                            }
                        }
                    }
                } header: {
                    Text("Removed members")
                } footer: {
                    Text("Their past ratings are kept. Restore makes a person active again.")
                }
            }
            if let errorMessage {
                Section { Text(errorMessage).font(.footnote).foregroundStyle(.red) }
            }
        }
        .navigationTitle("Family members")
        .toolbar {
            ToolbarItemGroup(placement: .keyboard) {
                Spacer()
                Button("Done") { isAddNameFocused = false }
            }
        }
    }

    private func addMember() {
        do {
            try FamilyDinnerStore.addMember(name: newName, in: context)
            newName = ""
            errorMessage = nil
            isAddNameFocused = true
        } catch { errorMessage = error.localizedDescription }
    }

}

private struct FamilyMemberRenameView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    let member: FamilyMember
    @State private var name: String
    @State private var errorMessage: String?
    @FocusState private var isNameFocused: Bool

    init(member: FamilyMember) {
        self.member = member
        _name = State(initialValue: member.name)
    }

    var body: some View {
        Form {
            TextField("Name", text: $name)
                .textInputAutocapitalization(.words)
                .focused($isNameFocused)
                .submitLabel(.done)
                .onSubmit { isNameFocused = false }
            if let errorMessage { Text(errorMessage).font(.footnote).foregroundStyle(.red) }
        }
        .navigationTitle("Edit family member")
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
            ToolbarItem(placement: .confirmationAction) { Button("Save") { save() } }
            ToolbarItemGroup(placement: .keyboard) {
                Spacer()
                Button("Done") { isNameFocused = false }
            }
        }
    }

    private func save() {
        do { try FamilyDinnerStore.renameMember(member, to: name, in: context); dismiss() }
        catch { errorMessage = error.localizedDescription }
    }
}

private struct SafariRecipeImportHistoryView: View {
    let records: [ImportedWebRecipe]

    var body: some View {
        List(records.sorted { $0.capturedAt > $1.capturedAt }, id: \.id) { record in
            if let recipe = record.recipe {
                NavigationLink { RecipeDetailView(recipe: recipe) } label: {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(recipe.title).font(.headline)
                        Text("\(recipe.provenance?.tagLabel ?? "Safari") · \(record.capturedAt.formatted(date: .abbreviated, time: .shortened))")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
            }
        }
        .navigationTitle("Safari Captures")
        .navigationBarTitleDisplayMode(.inline)
    }
}

private struct PaprikaExportSelectorView: View {
    let recipes: [Recipe]
    let sourceChoices: [PaprikaExportFilterChoice]
    let collectionChoices: [PaprikaExportFilterChoice]
    let exportDates: [String: RecipeExportDates]
    @Binding var isExporting: Bool
    let onExport: (Set<String>) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var exportMode: ExportMode = .search
    @State private var searchText = ""
    @State private var searchSelectedRecipeIDs: Set<String> = []
    @State private var selectedSourceIDs: Set<String> = []
    @State private var selectedCollectionIDs: Set<String> = []
    @State private var selectedRecipeIDs: Set<String> = []
    @State private var sortOrder: RecipeSortOrder = .mostRecent
    @Query private var usageStats: [RecipeUsageStats]

    private enum ExportMode: String, CaseIterable, Identifiable {
        case search = "Search"
        case sourceCollection = "Source / Collection"
        case individual = "Individual"
        var id: String { rawValue }
    }

    private enum RecipeSortOrder: String, CaseIterable, Identifiable {
        case mostRecent = "Most recently opened"
        case dateAdded = "Date added"
        case dateModified = "Date modified"
        case alphabetical = "A–Z"
        var id: String { rawValue }
    }

    private var recipesToExport: [Recipe] {
        switch exportMode {
        case .search:
            return searchResults.filter { searchSelectedRecipeIDs.contains($0.id) }
        case .sourceCollection:
            return sourceCollectionResults
        case .individual:
            return individualRecipes.filter { selectedRecipeIDs.contains($0.id) }
        }
    }

    private var searchResults: [Recipe] {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return [] }
        return recipes.filter { recipe in
            let searchableText = [recipe.title, recipe.category, recipe.provenance?.tagLabel ?? "", recipe.collectionTitle ?? ""]
                .joined(separator: " ")
            return searchableText.localizedCaseInsensitiveContains(query)
        }.sorted(by: titleComesFirst)
    }

    private var selectedSearchResults: [Recipe] {
        searchResults.filter { searchSelectedRecipeIDs.contains($0.id) }
    }

    private var sourceCollectionResults: [Recipe] {
        guard !selectedSourceIDs.isEmpty || !selectedCollectionIDs.isEmpty else { return [] }
        return recipes.filter { recipe in
            let matchesSource = selectedSourceIDs.isEmpty || sourceChoices.contains { selectedSourceIDs.contains($0.id) && $0.recipeIDs.contains(recipe.id) }
            let matchesCollection = selectedCollectionIDs.isEmpty || collectionChoices.contains { selectedCollectionIDs.contains($0.id) && $0.recipeIDs.contains(recipe.id) }
            return matchesSource && matchesCollection
        }.sorted(by: titleComesFirst)
    }

    private var individualRecipes: [Recipe] {
        let statsByID = Dictionary(uniqueKeysWithValues: usageStats.map { ($0.recipeID, $0) })
        switch sortOrder {
        case .alphabetical:
            return recipes.sorted(by: titleComesFirst)
        case .mostRecent:
            return sortedByDate(recipes) { statsByID[$0.id]?.lastOpenedAt }
        case .dateAdded:
            return sortedByDate(recipes) { exportDates[$0.id]?.createdAt }
        case .dateModified:
            return sortedByDate(recipes) { exportDates[$0.id]?.modifiedAt }
        }
    }

    private func sortedByDate(_ values: [Recipe], dateFor: (Recipe) -> Date?) -> [Recipe] {
        values.sorted { lhs, rhs in
            switch (dateFor(lhs), dateFor(rhs)) {
            case let (left?, right?) where left != right: return left > right
            case (_?, nil): return true
            case (nil, _?): return false
            default: return titleComesFirst(lhs, rhs)
            }
        }
    }

    private var exportRecipeIDs: Set<String> {
        Set(recipesToExport.map(\.id))
    }

    var body: some View {
        List {
            Section("Mode") {
                Picker("Export mode", selection: $exportMode) {
                    ForEach(ExportMode.allCases) { mode in Text(mode.rawValue).tag(mode) }
                }
                .pickerStyle(.segmented)
                Text("Each mode exports its own results. Only the active mode is used.")
                    .font(.footnote).foregroundStyle(.secondary)
            }
            switch exportMode {
            case .search:
                Section("Search recipes") {
                    TextField("Search title, source, or collection", text: $searchText)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    LabeledContent("Checked recipes", value: "\(searchSelectedRecipeIDs.count)")
                    LabeledContent("Checked in results", value: "\(selectedSearchResults.count)")
                    HStack {
                        Button("Select all results") { searchSelectedRecipeIDs.formUnion(searchResults.map(\.id)) }
                            .disabled(searchResults.isEmpty || selectedSearchResults.count == searchResults.count)
                        Spacer()
                        Button("Clear checked", role: .destructive) { searchSelectedRecipeIDs.removeAll() }
                            .disabled(searchSelectedRecipeIDs.isEmpty)
                    }
                    if searchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        Text("Search, then check the recipes you want to include.").foregroundStyle(.secondary)
                    } else if searchResults.isEmpty {
                        Text("No active recipes match this search.").foregroundStyle(.secondary)
                    } else {
                        ForEach(searchResults) { recipe in
                            recipeSelectionRow(recipe, isSelected: searchSelectedRecipeIDs.contains(recipe.id)) {
                                toggleSearchRecipe(recipe.id)
                            }
                        }
                    }
                }
            case .sourceCollection:
                Section("Sources") {
                    if sourceChoices.isEmpty {
                        Text("No source choices are available.").foregroundStyle(.secondary)
                    } else {
                        ForEach(sourceChoices) { choice in
                            selectionRow(title: choice.title, isSelected: selectedSourceIDs.contains(choice.id)) {
                                toggleSource(choice.id)
                            }
                        }
                    }
                }
                Section {
                    if collectionChoices.isEmpty {
                        Text("No collection choices are available.").foregroundStyle(.secondary)
                    } else {
                        ForEach(collectionChoices) { choice in
                            selectionRow(title: choice.title, isSelected: selectedCollectionIDs.contains(choice.id)) {
                                toggleCollection(choice.id)
                            }
                        }
                    }
                    Button("Clear source and collection filters") { clearSourceCollectionFilters() }
                        .disabled(selectedSourceIDs.isEmpty && selectedCollectionIDs.isEmpty)
                } header: {
                    Text("Collections")
                } footer: {
                    Text("Multiple sources or collections include any selected choice. When both are set, recipes must match a selected source and a selected collection.")
                }
                Section("Matching recipes") {
                    if selectedSourceIDs.isEmpty && selectedCollectionIDs.isEmpty {
                        Text("Choose a source or collection to see matching recipes.").foregroundStyle(.secondary)
                    }
                    LabeledContent("Recipes to export", value: "\(sourceCollectionResults.count)")
                    ForEach(sourceCollectionResults) { recipe in recipeSummaryRow(recipe) }
                }
            case .individual:
                Section {
                    Picker("Sort by", selection: $sortOrder) {
                        ForEach(RecipeSortOrder.allCases) { order in Text(order.rawValue).tag(order) }
                    }
                    LabeledContent("Selected recipes", value: "\(selectedRecipeIDs.count)")
                    HStack {
                        Button("Select all recipes") { selectedRecipeIDs = Set(recipes.map(\.id)) }
                            .disabled(selectedRecipeIDs.count == recipes.count)
                        Spacer()
                        Button("Clear selected", role: .destructive) { selectedRecipeIDs.removeAll() }
                            .disabled(selectedRecipeIDs.isEmpty)
                    }
                    ForEach(individualRecipes) { recipe in
                        Button { toggleRecipe(recipe.id) } label: {
                            HStack(spacing: 12) {
                                Image(systemName: selectedRecipeIDs.contains(recipe.id) ? "checkmark.circle.fill" : "circle")
                                    .foregroundStyle(selectedRecipeIDs.contains(recipe.id) ? Color.accentColor : Color.secondary)
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(recipe.title).foregroundStyle(.primary)
                                    Text(recipeSubtitle(recipe)).font(.caption).foregroundStyle(.secondary)
                                }
                                Spacer(minLength: 0)
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(recipe.title)
                        .accessibilityValue(selectedRecipeIDs.contains(recipe.id) ? "Selected" : "Not selected")
                        .accessibilityAddTraits(selectedRecipeIDs.contains(recipe.id) ? .isSelected : [])
                    }
                } header: {
                    Text("Recipes")
                } footer: {
                    Text("Most recently opened is based on openings in Cookbook. Date added uses import and capture dates; Date modified is tracked only for website imports. Recipes without the selected date appear last, sorted A–Z.")
                }
            }
            Section { LabeledContent("Recipes to export", value: "\(recipesToExport.count)") }
        }
        .navigationTitle("Paprika export")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
            ToolbarItem(placement: .confirmationAction) {
                Button(isExporting ? "Preparing…" : "Export \(recipesToExport.count)") {
                    onExport(exportRecipeIDs)
                }
                .disabled(isExporting || recipesToExport.isEmpty)
            }
        }
    }

    private func titleComesFirst(_ lhs: Recipe, _ rhs: Recipe) -> Bool {
        let comparison = lhs.title.localizedCaseInsensitiveCompare(rhs.title)
        return comparison == .orderedSame ? lhs.id < rhs.id : comparison == .orderedAscending
    }

    private func recipeSubtitle(_ recipe: Recipe) -> String {
        let source = sourceChoices.first(where: { $0.recipeIDs.contains(recipe.id) })?.title ?? recipe.provenance?.tagLabel ?? recipe.category
        if let collection = recipe.collectionTitle?.trimmingCharacters(in: .whitespacesAndNewlines), !collection.isEmpty {
            return "\(source) · \(collection)"
        }
        return source
    }

    private func recipeSummaryRow(_ recipe: Recipe) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(recipe.title)
            Text(recipeSubtitle(recipe)).font(.caption).foregroundStyle(.secondary)
        }
    }

    private func recipeSelectionRow(_ recipe: Recipe, isSelected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 12) {
                Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                    .foregroundStyle(isSelected ? Color.accentColor : Color.secondary)
                VStack(alignment: .leading, spacing: 3) {
                    Text(recipe.title).foregroundStyle(.primary)
                    Text(recipeSubtitle(recipe)).font(.caption).foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(recipe.title)
        .accessibilityValue(isSelected ? "Selected" : "Not selected")
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private func toggleSearchRecipe(_ id: String) {
        if searchSelectedRecipeIDs.contains(id) { searchSelectedRecipeIDs.remove(id) }
        else { searchSelectedRecipeIDs.insert(id) }
    }

    private func toggleRecipe(_ id: String) {
        if selectedRecipeIDs.contains(id) { selectedRecipeIDs.remove(id) }
        else { selectedRecipeIDs.insert(id) }
    }

    private func toggleSource(_ id: String) {
        if selectedSourceIDs.contains(id) { selectedSourceIDs.remove(id) }
        else { selectedSourceIDs.insert(id) }
    }

    private func toggleCollection(_ id: String) {
        if selectedCollectionIDs.contains(id) { selectedCollectionIDs.remove(id) }
        else { selectedCollectionIDs.insert(id) }
    }

    private func clearSourceCollectionFilters() {
        selectedSourceIDs.removeAll()
        selectedCollectionIDs.removeAll()
    }

    private func selectionRow(title: String, isSelected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack {
                Text(title)
                Spacer()
                if isSelected { Image(systemName: "checkmark").foregroundStyle(.tint) }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

private struct PaprikaExportFilterChoice: Identifiable, Hashable {
    let id: String
    let title: String
    var recipeIDs: Set<String>
}

private struct RecipeExportDates {
    let createdAt: Date?
    let modifiedAt: Date?
}

private struct PaprikaExportReadyView: View {
    let url: URL
    let recipeCount: Int
    let onDone: () -> Void

    var body: some View {
        VStack(spacing: 20) {
            Spacer()
            Image(systemName: "checkmark.circle.fill")
                .font(.system(size: 54))
                .foregroundStyle(.green)
            Text("Export ready")
                .font(.title2.weight(.semibold))
            Text("Prepared a Paprika collection with \(recipeCount) recipes. It has not been saved to Files yet.")
                .multilineTextAlignment(.center)
                .foregroundStyle(.secondary)
            ShareLink(item: url) {
                Label("Share or Save to Files…", systemImage: "square.and.arrow.up")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            Text("In the share sheet, choose Save to Files and pick a folder to keep a copy. Or choose an app or contact to send the collection.")
                .font(.footnote)
                .multilineTextAlignment(.center)
                .foregroundStyle(.secondary)
            Spacer()
        }
        .padding(24)
        .navigationTitle("Export ready")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) { Button("Done", action: onDone) }
        }
    }
}

private struct RecipeCategoryManagerView: View {
    @Environment(\.modelContext) private var modelContext
    @Query(sort: \RecipeCategory.order) private var categories: [RecipeCategory]
    @Query private var settings: [RecipeCategorySettings]
    @Query private var assignments: [RecipeCategoryAssignment]
    @Query private var importedRecords: [ImportedPaprikaRecipe]
    @Query private var importedWebRecords: [ImportedWebRecipe]
    @Query private var importedMagazineRecords: [ImportedMagazineRecipe]
    @State private var newCategoryName = ""
    @State private var pendingDeleteID: String?
    @State private var status: String?

    private var defaultCategoryID: String { settings.first?.defaultCategoryID ?? categories.first?.id ?? "" }
    private var allRecipes: [Recipe] { CookbookCatalog.bundled.recipes + importedRecords.compactMap(\.recipe) + importedWebRecords.compactMap(\.recipe) + importedMagazineRecords.compactMap(\.recipe) }

    var body: some View {
        List {
            Section("Default for unmatched imports") {
                if categories.isEmpty {
                    Text("Categories are still loading.").foregroundStyle(.secondary)
                } else {
                    Picker("Default category", selection: Binding(get: { defaultCategoryID }, set: setDefaultCategory)) {
                        ForEach(categories.sorted { $0.order < $1.order }) { Text($0.name).tag($0.id) }
                    }
                }
                Text("An imported recipe uses a matching existing category. Recipes with no unique match go to this category.").font(.footnote).foregroundStyle(.secondary)
            }
            Section("Categories") {
                ForEach(categories.sorted { $0.order < $1.order }) { category in
                    NavigationLink {
                        RecipeCategoryRenameView(category: category)
                    } label: {
                        HStack {
                            Text(category.name)
                            Spacer()
                            if category.id == defaultCategoryID { Text("Default").font(.caption).foregroundStyle(.secondary) }
                            let count = recipeCount(in: category.id)
                            Text("\(count)").font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                        }
                    }
                    .swipeActions {
                        Button("Delete", role: .destructive) { pendingDeleteID = category.id }
                    }
                }
                .onMove(perform: moveCategories)
                HStack {
                    TextField("New category", text: $newCategoryName)
                        .submitLabel(.done)
                        .onSubmit(addCategory)
                    Button("Add", systemImage: "plus", action: addCategory)
                        .labelStyle(.iconOnly)
                        .disabled(newCategoryName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
        }
        .navigationTitle("Categories")
        .toolbar { EditButton() }
        .task {
            do { try RecipeCategoryStore.seedIfNeeded(in: modelContext) }
            catch { status = "Could not load categories: \(error.localizedDescription)" }
        }
        .confirmationDialog(deletePrompt, isPresented: Binding(get: { pendingDeleteID != nil }, set: { if !$0 { pendingDeleteID = nil } }), titleVisibility: .visible) {
            if let category = categories.first(where: { $0.id == pendingDeleteID }) {
                let hasRecipes = recipeCount(in: category.id) > 0
                let needsReplacement = hasRecipes || category.id == defaultCategoryID
                if needsReplacement {
                    ForEach(categories.filter { $0.id != category.id }.sorted { $0.order < $1.order }) { replacement in
                        Button("Move to \(replacement.name) and delete", role: .destructive) { delete(category, replacingWith: replacement.id) }
                    }
                } else {
                    Button("Delete Category", role: .destructive) { delete(category, replacingWith: categories.first(where: { $0.id != category.id })?.id) }
                }
            }
            Button("Cancel", role: .cancel) { pendingDeleteID = nil }
        } message: {
            if let category = categories.first(where: { $0.id == pendingDeleteID }), recipeCount(in: category.id) > 0 {
                Text("Recipes in \(category.name) will move to the selected category.")
            } else {
                Text("This category will be removed from your Recipes list.")
            }
        }
        .alert("Categories", isPresented: Binding(get: { status != nil }, set: { if !$0 { status = nil } })) {
            Button("OK") { status = nil }
        } message: { Text(status ?? "") }
    }

    private var deletePrompt: String {
        guard let category = categories.first(where: { $0.id == pendingDeleteID }) else { return "Delete category?" }
        return "Delete \(category.name)?"
    }

    private func resolvedCategoryID(for recipe: Recipe) -> String {
        if let assignment = assignments.first(where: { assignment in assignment.recipeID == recipe.id && categories.contains(where: { $0.id == assignment.categoryID }) }) { return assignment.categoryID }
        return RecipeCategoryStore.match(sourceNames: [recipe.category], categories: categories)?.id ?? defaultCategoryID
    }

    private func recipeCount(in categoryID: String) -> Int { allRecipes.filter { resolvedCategoryID(for: $0) == categoryID }.count }

    private func setDefaultCategory(_ id: String) {
        do {
            if let record = settings.first { record.defaultCategoryID = id }
            else { modelContext.insert(RecipeCategorySettings(defaultCategoryID: id)) }
            try modelContext.save()
        } catch { status = "Could not update the default category: \(error.localizedDescription)" }
    }

    private func addCategory() {
        let name = newCategoryName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return }
        guard !categories.contains(where: { RecipeCategoryStore.normalized($0.name) == RecipeCategoryStore.normalized(name) }) else { status = "A category with that name already exists."; return }
        modelContext.insert(RecipeCategory(id: "user:\(UUID().uuidString)", name: name, order: (categories.map(\.order).max() ?? -1) + 1))
        do { try modelContext.save(); newCategoryName = "" }
        catch { status = "Could not add the category: \(error.localizedDescription)" }
    }

    private func moveCategories(from source: IndexSet, to destination: Int) {
        var ordered = categories.sorted { $0.order < $1.order }
        ordered.move(fromOffsets: source, toOffset: destination)
        for (index, category) in ordered.enumerated() { category.order = index }
        do { try modelContext.save() }
        catch { status = "Could not reorder categories: \(error.localizedDescription)" }
    }

    private func delete(_ category: RecipeCategory, replacingWith replacementID: String?) {
        do { try RecipeCategoryStore.deleteCategory(category.id, replacingWith: replacementID, in: modelContext); pendingDeleteID = nil }
        catch { status = "Could not delete the category: \(error.localizedDescription)" }
    }
}

private struct RecipeCategoryRenameView: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss
    let category: RecipeCategory
    @State private var name: String
    @State private var status: String?

    init(category: RecipeCategory) {
        self.category = category
        _name = State(initialValue: category.name)
    }

    var body: some View {
        Form {
            Section("Category name") {
                TextField("Name", text: $name)
                    .textInputAutocapitalization(.words)
                    .submitLabel(.done)
                    .onSubmit(save)
                Text("Recipes assigned to this category keep their assignment when it is renamed.").font(.footnote).foregroundStyle(.secondary)
            }
        }
        .navigationTitle("Edit Category")
        .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Save", action: save) } }
        .alert("Category", isPresented: Binding(get: { status != nil }, set: { if !$0 { status = nil } })) {
            Button("OK") { status = nil }
        } message: { Text(status ?? "") }
    }

    private func save() {
        do { try RecipeCategoryStore.renameCategory(category.id, to: name, in: modelContext); dismiss() }
        catch { status = error.localizedDescription }
    }
}

private struct RecipeUsageStatsView: View {
    @Query private var stats: [RecipeUsageStats]
    @Query private var importedRecords: [ImportedPaprikaRecipe]
    @Query private var importedWebRecords: [ImportedWebRecipe]
    @Query private var importedMagazineRecords: [ImportedMagazineRecipe]
    @Query private var deletedRecipes: [DeletedRecipe]
    @Query private var titleOverrides: [RecipeTitleOverride]
    @State private var exportURL: URL?

    private var rows: [(recipe: Recipe?, stats: RecipeUsageStats?)] {
        let deletedIDs = Set(deletedRecipes.map(\.recipeID))
        let catalog = (CookbookCatalog.bundled.recipes.filter { !deletedIDs.contains($0.id) } + importedRecords.filter { $0.deletedAt == nil }.compactMap(\.recipe) + importedWebRecords.filter { $0.deletedAt == nil }.compactMap(\.recipe) + importedMagazineRecords.filter { $0.deletedAt == nil }.compactMap(\.recipe)).map { RecipeTitleOverrideStore.applying($0, overrides: titleOverrides) }
        var byID = Dictionary(uniqueKeysWithValues: stats.map { ($0.recipeID, $0) })
        let catalogRows: [(recipe: Recipe?, stats: RecipeUsageStats?)] = catalog.map { (Optional($0), byID.removeValue(forKey: $0.id)) }
        let unmatched = stats.filter { record in !catalog.contains { $0.id == record.recipeID } }
        return (catalogRows + unmatched.map { (Optional<Recipe>.none, Optional($0)) }).sorted { left, right in
            let leftOpens = left.stats?.recipeOpenCount ?? 0
            let rightOpens = right.stats?.recipeOpenCount ?? 0
            if leftOpens != rightOpens { return leftOpens > rightOpens }
            let leftGroceries = left.stats?.groceryAddFlowCount ?? 0
            let rightGroceries = right.stats?.groceryAddFlowCount ?? 0
            if leftGroceries != rightGroceries { return leftGroceries > rightGroceries }
            return (left.recipe?.title ?? left.stats?.recipeID ?? "") < (right.recipe?.title ?? right.stats?.recipeID ?? "")
        }
    }

    var body: some View {
        List {
            Section {
                ForEach(Array(rows.enumerated()), id: \.offset) { item in
                    let row = item.element
                    VStack(alignment: .leading, spacing: 4) {
                        Text(row.recipe?.title ?? "Unknown recipe (\(row.stats?.recipeID ?? ""))").font(.headline)
                        Text("\(row.stats?.recipeOpenCount ?? 0) opens · \(row.stats?.groceryAddFlowCount ?? 0) grocery adds")
                            .font(.subheadline).foregroundStyle(.secondary)
                        if let updatedAt = row.stats?.updatedAt {
                            Text("Updated \(updatedAt.formatted(date: .abbreviated, time: .shortened))").font(.caption).foregroundStyle(.tertiary)
                        }
                    }
                }
                if let exportURL { ShareLink(item: exportURL) { Label("Share CSV export", systemImage: "square.and.arrow.up") } }
                Button("Export counts as CSV") { exportCSV() }
            } footer: {
                Text("Usage counts are local to this device. The export includes every catalog recipe, including zero-count recipes, and preserves IDs no longer present in the catalog.")
            }
        }
        .navigationTitle("Recipe popularity")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func exportCSV() {
        let formatter = ISO8601DateFormatter()
        let timestamp = Int(Date().timeIntervalSince1970)
        let url = UserFiles.directory.appendingPathComponent("recipe-usage-\(timestamp).csv")
        let lines = ["recipe_id,title,recipe_opens,grocery_add_flows,updated_at"] + rows.map { row in
            let recipeID = row.recipe?.id ?? row.stats?.recipeID ?? ""
            let title = row.recipe?.title ?? "Unknown recipe"
            let updatedAt = row.stats.map { formatter.string(from: $0.updatedAt) } ?? ""
            return [recipeID, title, String(row.stats?.recipeOpenCount ?? 0), String(row.stats?.groceryAddFlowCount ?? 0), updatedAt]
                .map(Self.csvField).joined(separator: ",")
        }
        do { try Data((lines.joined(separator: "\n") + "\n").utf8).write(to: url, options: .atomic); exportURL = url }
        catch { exportURL = nil }
    }

    private static func csvField(_ value: String) -> String { "\"\(value.replacingOccurrences(of: "\"", with: "\"\""))\"" }
}

private struct PaprikaImportHistoryView: View {
    @Query(sort: \PaprikaImportRun.createdAt, order: .reverse) private var runs: [PaprikaImportRun]

    var body: some View {
        List {
            if runs.isEmpty {
                ContentUnavailableView("No Paprika imports yet", systemImage: "square.and.arrow.down", description: Text("Completed imports will appear here."))
            } else {
                ForEach(runs) { run in PaprikaImportRunRow(run: run) }
            }
        }
        .navigationTitle("Paprika imports")
        .navigationBarTitleDisplayMode(.inline)
    }
}

private struct PaprikaImportRunRow: View {
    let run: PaprikaImportRun

    var body: some View {
        NavigationLink {
            PaprikaImportRunDetailView(run: run)
        } label: {
            VStack(alignment: .leading, spacing: 5) {
                Text("Paprika file · \(run.createdAt.formatted(date: .abbreviated, time: .shortened)) · run \(run.runNumber)")
                    .font(.subheadline.weight(.semibold))
                Text("\(run.importedCount) imported · \(run.skippedCount) skipped\(run.undoneAt == nil ? "" : " · undone")")
                    .font(.caption).foregroundStyle(.secondary)
            }
            .padding(.vertical, 4)
        }
        .buttonStyle(.plain)
    }
}

private struct PaprikaImportRunDetailView: View {
    let run: PaprikaImportRun
    @Query private var importedRecords: [ImportedPaprikaRecipe]

    private var summary: PaprikaImportSummary {
        let recipesByID = Dictionary(uniqueKeysWithValues: importedRecords.compactMap { record in
            record.recipe.map { (record.id, $0.title) }
        })
        let titles = run.importedRecipeIDs.compactMap { recipesByID[$0] }
        return PaprikaImportSummary(runID: run.id, labelID: run.labelID, displayName: run.displayName, importedTitles: titles, skippedRecipes: run.skippedRecipes, wasUndone: run.undoneAt != nil)
    }

    var body: some View {
        PaprikaImportSummaryContent(summary: summary)
            .navigationTitle("Import Summary")
            .navigationBarTitleDisplayMode(.inline)
    }
}

private struct ReminderListChoice: Identifiable { let id: String; let title: String }

private struct SettingsGroupLabel: View {
    let title: String

    var body: some View {
        Text(title)
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(.secondary)
            .padding(.top, 10)
            .listRowSeparator(.hidden)
    }
}

private extension JSONEncoder {
    static var pretty: JSONEncoder { let encoder = JSONEncoder(); encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]; return encoder }
}

struct OpenAIKeySettingsSection: View {
    @State private var credential = ""
    @State private var hasSavedKey = false
    @State private var message = ""

    var body: some View {
        Group {
            SettingsGroupLabel(title: "OpenAI API key")
            Text(hasSavedKey ? "An API key is saved in this device’s Keychain." : "No API key is saved on this device.")
                .font(.footnote).foregroundStyle(.secondary)
            SecureField("Paste personal API key", text: $credential)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .onSubmit(saveKey)
            Button("Save API key", action: saveKey)
                .disabled(credential.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            Button("Remove API key", role: .destructive, action: removeKey)
                .disabled(!hasSavedKey)
            Link("Create or manage an OpenAI API key", destination: URL(string: "https://platform.openai.com/api-keys")!)
            Text("This shared credential is used by recipe image generation and dinner planning. It is stored in Keychain.")
                .font(.footnote).foregroundStyle(.secondary)
            if !message.isEmpty { Text(message).font(.footnote).foregroundStyle(.secondary) }
        }
        .onAppear(perform: refreshStatus)
    }

    private func saveKey() {
        let key = credential.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty else { return }
        KeychainKey.store(key)
        credential = ""
        hasSavedKey = true
        message = "Saved in Keychain."
    }

    private func removeKey() {
        KeychainKey.delete()
        credential = ""
        hasSavedKey = false
        message = "Removed from Keychain."
    }

    private func refreshStatus() {
        hasSavedKey = !KeychainKey.read().isEmpty
    }
}

enum KeychainKey {
    private static let service = "com.cseibert.Cookbook.OpenAI"
    static func store(_ value: String) {
        delete(); guard !value.isEmpty else { return }
        let query: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service, kSecAttrAccount as String: "api-key", kSecValueData as String: Data(value.utf8), kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly]
        SecItemAdd(query as CFDictionary, nil)
    }
    static func read() -> String {
        let query: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service, kSecAttrAccount as String: "api-key", kSecReturnData as String: true, kSecMatchLimit as String: kSecMatchLimitOne]
        var result: CFTypeRef?; guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess, let data = result as? Data else { return "" }; return String(decoding: data, as: UTF8.self)
    }
    static func delete() {
        SecItemDelete([kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service, kSecAttrAccount as String: "api-key"] as CFDictionary)
    }
}

private struct DinnerDateGroup: Identifiable {
    let date: Date
    let entries: [PlannedDinnerRecipe]
    let usages: [RecipeDinnerUsage]
    let savedTimelines: [DinnerTimeline]
    var id: Date { date }
}

struct DinnerRecipeRatingItem: Identifiable, Hashable {
    let usageID: UUID
    let recipeID: String
    let title: String
    let occurrence: Int
    let occurrenceCount: Int
    var id: UUID { usageID }
    var displayTitle: String {
        occurrenceCount > 1 ? "\(title) · Serving \(occurrence) of \(occurrenceCount)" : title
    }
}

private struct GroceryReviewSession: Identifiable {
    let id = UUID()
    let recipes: [Recipe]
}

private enum DinnerNavigationRoute: Hashable {
    case recommendations(Date)
    case recipe(String)
    case ratings(Date)
}

struct DinnerPlannerView: View {
    @Environment(\.modelContext) private var context
    @Query(sort: \PlannedDinnerRecipe.dinnerDate) private var scheduled: [PlannedDinnerRecipe]
    @Query(sort: \DinnerTimeline.updatedAt, order: .reverse) private var saved: [DinnerTimeline]
    @Query private var dinnerUsages: [RecipeDinnerUsage]
    @Query private var importedRecords: [ImportedPaprikaRecipe]
    @Query private var importedWebRecords: [ImportedWebRecipe]
    @Query private var importedMagazineRecords: [ImportedMagazineRecipe]
    @Query private var deletedRecipes: [DeletedRecipe]
    @Query private var titleOverrides: [RecipeTitleOverride]
    @State private var selectedIDs = Set<String>()
    @State private var dinnerTime = Date.now
    @State private var plan: [TimelineActivity] = []
    @State private var planName = "Dinner"
    @State private var showingPlan = false
    @State private var editingTimelineID: UUID?
    @State private var status: String?
    @State private var showingChecklistOverflow = false
    @State private var showingCookingRun = false
    @State private var generatingDinnerDate: Date?
    @State private var groceryReviewSession: GroceryReviewSession?
    @State private var checklistShareFile: TimelineShareFile?
    @State private var checklistError: String?
    @State private var navigationPath: [DinnerNavigationRoute] = []
    @AppStorage("aiProvider") private var aiProvider = "openai"
    @AppStorage("openAIModel") private var openAIModel = "gpt-6-astra"
    private var recipes: [Recipe] {
        let deletedIDs = Set(deletedRecipes.map(\.recipeID))
        return (CookbookCatalog.bundled.recipes.filter { !deletedIDs.contains($0.id) } + importedRecords.filter { $0.deletedAt == nil }.compactMap(\.recipe) + importedWebRecords.filter { $0.deletedAt == nil }.compactMap(\.recipe) + importedMagazineRecords.filter { $0.deletedAt == nil }.compactMap(\.recipe)).map { RecipeTitleOverrideStore.applying($0, overrides: titleOverrides) }
    }

    private var recipeTitles: [String: String] { Dictionary(uniqueKeysWithValues: recipes.map { ($0.id, $0.title) }) }
    private var today: Date { Calendar.current.startOfDay(for: .now) }
    private var planningDate: Date {
        let hasDinnerToday = dinnerGroups.contains { Calendar.current.isDate($0.date, inSameDayAs: today) }
        return hasDinnerToday ? (Calendar.current.date(byAdding: .day, value: 1, to: today) ?? today) : today
    }
    private var planningSection: some View {
        let targetDate = planningDate
        let title = Calendar.current.isDate(targetDate, inSameDayAs: today)
            ? "Today · \(targetDate.formatted(date: .complete, time: .omitted))"
            : "Tomorrow · \(targetDate.formatted(date: .complete, time: .omitted))"
        return Section(title) {
            Button {
                navigationPath.append(.recommendations(targetDate))
            } label: {
                HStack(spacing: 12) {
                    Image(systemName: "sparkles")
                        .font(.headline)
                    Text("Plan dinner")
                        .font(.headline)
                    Spacer(minLength: 12)
                    Image(systemName: "arrow.right")
                        .font(.subheadline.weight(.semibold))
                        .accessibilityHidden(true)
                }
                .foregroundStyle(.white)
                .padding(.horizontal, 16)
                .frame(maxWidth: .infinity, minHeight: 54)
                .background(Color.accentColor, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            }
            .buttonStyle(.plain)
            .listRowInsets(EdgeInsets(top: 8, leading: 16, bottom: 8, trailing: 16))
            .listRowBackground(Color.clear)
        }
    }
    private var dinnerGroups: [DinnerDateGroup] {
        let calendar = Calendar.current
        let dates = Set(scheduled.map { calendar.startOfDay(for: $0.dinnerDate) })
            .union(dinnerUsages.map { calendar.startOfDay(for: $0.dinnerDate) })
            .union(saved.map { calendar.startOfDay(for: $0.targetDate) })
        return dates.map { date in
            DinnerDateGroup(
                date: date,
                entries: scheduled.filter { calendar.isDate($0.dinnerDate, inSameDayAs: date) }.sorted { $0.dinnerDate < $1.dinnerDate },
                usages: dinnerUsages.filter { calendar.isDate($0.dinnerDate, inSameDayAs: date) }.sorted { $0.addedAt < $1.addedAt },
                savedTimelines: saved.filter { calendar.isDate($0.targetDate, inSameDayAs: date) }.sorted { $0.updatedAt > $1.updatedAt }
            )
        }.sorted { $0.date > $1.date }
    }

    private func ratingItems(for day: Date) -> [DinnerRecipeRatingItem] {
        let calendar = Calendar.current
        var sources: [(id: UUID, recipeID: String)] = dinnerUsages
            .filter { calendar.isDate($0.dinnerDate, inSameDayAs: day) }
            .map { ($0.id, $0.recipeID) }
        var seenIDs = Set(sources.map { $0.id })
        for entry in scheduled where calendar.isDate(entry.dinnerDate, inSameDayAs: day) && seenIDs.insert(entry.id).inserted {
            sources.append((entry.id, entry.recipeID))
        }
        sources.sort { lhs, rhs in
            let lhsTime = dinnerUsages.first(where: { $0.id == lhs.id })?.addedAt ?? scheduled.first(where: { $0.id == lhs.id })?.addedAt ?? .distantPast
            let rhsTime = dinnerUsages.first(where: { $0.id == rhs.id })?.addedAt ?? scheduled.first(where: { $0.id == rhs.id })?.addedAt ?? .distantPast
            return lhsTime < rhsTime
        }
        let counts = Dictionary(grouping: sources, by: { $0.recipeID }).mapValues(\.count)
        var occurrenceByRecipe: [String: Int] = [:]
        return sources.map { source in
            let occurrence = (occurrenceByRecipe[source.recipeID] ?? 0) + 1
            occurrenceByRecipe[source.recipeID] = occurrence
            return DinnerRecipeRatingItem(
                usageID: source.id,
                recipeID: source.recipeID,
                title: recipeTitles[source.recipeID] ?? source.recipeID,
                occurrence: occurrence,
                occurrenceCount: counts[source.recipeID] ?? 1
            )
        }
    }
    private var timelineDayGroups: [TimelineDayGroup] {
        let grouped = Dictionary(grouping: plan.indices) { dayOffset(for: plan[$0].start) }
        return grouped.keys.sorted(by: >).map { TimelineDayGroup(offset: $0, activityIndices: grouped[$0] ?? []) }
    }

    var body: some View {
        NavigationStack(path: $navigationPath) {
            List {
                planningSection
                if dinnerGroups.isEmpty {
                    Section("Dinner dates") {
                        ContentUnavailableView("No dinners planned", systemImage: "calendar.badge.plus", description: Text("Open a recipe, tap the ellipsis, and choose Add to Dinner."))
                    }
                }
                ForEach(dinnerGroups) { group in
                    Section(dinnerSectionTitle(for: group)) {
                        ForEach(group.entries) { entry in
                            Group {
                                if let recipe = recipes.first(where: { $0.id == entry.recipeID }) {
                                    NavigationLink(destination: RecipeDetailView(recipe: recipe)) {
                                        dinnerRecipeLabel(title: recipe.title, totalTimeMinutes: recipe.totalTimeMinutes, servingDate: entry.dinnerDate)
                                    }
                                } else {
                                    dinnerRecipeLabel(title: recipeTitles[entry.recipeID] ?? entry.recipeID, totalTimeMinutes: nil, servingDate: entry.dinnerDate)
                                }
                            }
                            .contextMenu { Button("Remove from dinner", systemImage: "trash", role: .destructive) { context.delete(entry) } }
                        }
                        let scheduledIDs = Set(group.entries.map(\.id))
                        ForEach(group.usages.filter { !scheduledIDs.contains($0.id) }) { usage in
                            if let recipe = recipes.first(where: { $0.id == usage.recipeID }) {
                                NavigationLink(destination: RecipeDetailView(recipe: recipe)) {
                                    dinnerRecipeLabel(title: recipe.title, totalTimeMinutes: recipe.totalTimeMinutes, servingDate: usage.dinnerDate)
                                }
                            } else {
                                dinnerRecipeLabel(title: recipeTitles[usage.recipeID] ?? usage.recipeID, totalTimeMinutes: nil, servingDate: usage.dinnerDate)
                            }
                        }
                        if group.date <= today && !ratingItems(for: group.date).isEmpty {
                            Button { navigationPath.append(.ratings(group.date)) } label: {
                                Label("Add Ratings", systemImage: "star.leadinghalf.filled")
                            }
                        }
                        if !group.entries.isEmpty && group.savedTimelines.isEmpty {
                            Button { Task { await generateWithAI(for: group.entries) } } label: {
                                if generatingDinnerDate == Calendar.current.startOfDay(for: group.date) { ProgressView("Planning…") } else { Label("Generate work-back plan", systemImage: "sparkles") }
                            }.disabled(generatingDinnerDate != nil)
                        }
                        if !group.entries.isEmpty || !group.savedTimelines.isEmpty {
                            Button {
                                let activities = group.savedTimelines.flatMap(\.activities)
                                let ids = group.entries.map(\.recipeID) + group.savedTimelines.flatMap(savedRecipeIDs)
                                let titles = group.entries.compactMap { recipeTitles[$0.recipeID] } + activities.map(\.recipeTitle)
                                openGroceries(for: ids, titles: titles, activities: activities)
                            } label: { Label("Add to Groceries", systemImage: "cart") }
                        }
                        ForEach(group.savedTimelines) { timeline in
                            HStack {
                                Button { openTimeline(timeline); showingPlan = true } label: {
                                    VStack(alignment: .leading) {
                                        Text(timeline.name)
                                        Text(savedDinnerSummary(timeline)).font(.caption).foregroundStyle(.secondary)
                                    }.frame(maxWidth: .infinity, alignment: .leading)
                                }.buttonStyle(.plain)
                                Button { openTimeline(timeline); showingCookingRun = true } label: {
                                    Label("Play", systemImage: "play.fill").labelStyle(.iconOnly).frame(minWidth: 44, minHeight: 44)
                                }.buttonStyle(.bordered).accessibilityLabel("Play \(timeline.name)")
                            }
                            .contextMenu {
                                Button("Print dinner", systemImage: "printer") { openTimeline(timeline); showingPlan = true }
                                Button("Duplicate for next year", systemImage: "doc.on.doc") { duplicate(timeline) }
                                Button("Delete saved dinner", systemImage: "trash", role: .destructive) { context.delete(timeline) }
                            }
                        }
                    }
                }
                Section { Text("Choose recipes from Recipes and assign them to a dinner date. Generate a work-back plan from that date; saved plans appear with their dinner date.").font(.footnote).foregroundStyle(.secondary) }
            }
            .navigationTitle("Dinner")
            .navigationDestination(for: DinnerNavigationRoute.self) { route in
                switch route {
                case .recommendations(let targetDate):
                    DinnerRecommendationPromptView(recipes: recipes, dinnerDate: targetDate) { recipe in
                        navigationPath = [.recipe(recipe.id)]
                    }
                case .recipe(let recipeID):
                    if let recipe = recipes.first(where: { $0.id == recipeID }) {
                        RecipeDetailView(recipe: recipe)
                    } else {
                        ContentUnavailableView("Recipe unavailable", systemImage: "book.closed", description: Text("This recipe is no longer in your active cookbook."))
                    }
                case .ratings(let dinnerDate):
                    DinnerDayRatingsView(dinnerDate: dinnerDate, items: ratingItems(for: dinnerDate))
                }
            }
            .sheet(isPresented: $showingPlan) { timelineSheet }
            .sheet(item: $groceryReviewSession) { session in GroceryReviewView(recipes: session.recipes) }
            .fullScreenCover(isPresented: $showingCookingRun) { DinnerTimelineCookingView(activities: $plan, dinnerTime: dinnerTime, recipes: recipes) }
            .onChange(of: plan.map(\.isComplete)) { _, _ in persistCompletionIfNeeded() }
            .alert("Dinner plan", isPresented: Binding(get: { status != nil }, set: { if !$0 { status = nil } })) { Button("OK") { status = nil } } message: { Text(status ?? "") }
        }
    }

    private func dinnerSectionTitle(for group: DinnerDateGroup) -> String {
        let date = group.date
        let day = Calendar.current.isDate(date, inSameDayAs: today)
            ? "Today · \(date.formatted(date: .complete, time: .omitted))"
            : date.formatted(date: .complete, time: .omitted)
        let servingDates = group.entries.map(\.dinnerDate) + group.usages.map(\.dinnerDate) + group.savedTimelines.map(\.targetDate)
        let times = Array(Set(servingDates.map { $0.formatted(date: .omitted, time: .shortened) })).sorted()
        guard !times.isEmpty else { return day }
        let serving = times.count == 1 ? "Serving \(times[0])" : "Serving \(times.joined(separator: ", "))"
        return "\(day) · \(serving)"
    }

    private var timelineSheet: some View {
        NavigationStack {
            List {
                Section {
                    TextField("Dinner name", text: $planName)
                    Button { showingCookingRun = true } label: { Label("Play dinner steps", systemImage: "play.fill") }
                        .disabled(plan.isEmpty)
                }
                ForEach(timelineDayGroups) { group in
                    Section(group.title) {
                        ForEach(group.activityIndices, id: \.self) { index in
                            TimelineActivityRow(activity: $plan[index])
                        }
                    }
                }
            }
            .navigationTitle(planName)
            .toolbar {
                ToolbarItem(placement: .primaryAction) { Button { makeChecklist() } label: { Label("Print", systemImage: "printer") } }
                ToolbarItem(placement: .confirmationAction) { Button("Done") { saveTimeline() } }
            }
            .sheet(item: $checklistShareFile) { file in ActivityView(items: [file.url]) }
            .alert("Print dinner", isPresented: Binding(get: { checklistError != nil }, set: { if !$0 { checklistError = nil } })) { Button("OK") { checklistError = nil } } message: { Text(checklistError ?? "") }
            .alert("Could not print dinner", isPresented: $showingChecklistOverflow) { Button("OK") { } } message: { Text("The checklist PDF could not be created as a readable one-page document. Shorten instructions or remove activities, then try again. The saved timeline remains unchanged until you choose Done.") }
        }
    }

    @MainActor private func generateWithAI(for entries: [PlannedDinnerRecipe]) async {
        prepare(entries)
        let chosen = recipes.filter { selectedIDs.contains($0.id) }
        let groupDate = Calendar.current.startOfDay(for: entries.first?.dinnerDate ?? .now)
        generatingDinnerDate = groupDate
        defer { generatingDinnerDate = nil }
        do {
            let estimates: [AIActivityEstimate]
            if aiProvider == "on-device" {
                estimates = try await OnDeviceDinnerPlanner.estimateActivities(recipes: chosen)
            } else {
                estimates = try await AIDinnerPlanner.estimateActivities(recipes: chosen, model: openAIModel, key: KeychainKey.read())
            }
            let estimateByID = Dictionary(uniqueKeysWithValues: estimates.map { ("\($0.recipeID):\($0.stepID)", $0) })
            buildTimeline(recipes: chosen, duration: { recipe, step in estimateByID["\(recipe.id):\(step.id)"]!.durationMinutes }, active: { recipe, step in estimateByID["\(recipe.id):\(step.id)"]!.active }, overlapEligible: { recipe, step in estimateByID["\(recipe.id):\(step.id)"]!.overlapEligible }, label: { _, _ in "AI estimate" })
        } catch { status = error.localizedDescription }
    }

    private func prepare(_ entries: [PlannedDinnerRecipe]) {
        selectedIDs = Set(entries.map(\.recipeID))
        dinnerTime = entries.first?.dinnerDate ?? .now
        let chosen = recipes.filter { selectedIDs.contains($0.id) }
        planName = generatedPlanName(for: chosen, dinnerTime: dinnerTime)
        editingTimelineID = nil
    }

    private func buildTimeline(recipes chosen: [Recipe], duration: (Recipe, RecipeStep) -> Int, active: (Recipe, RecipeStep) -> Bool, overlapEligible: (Recipe, RecipeStep) -> Bool, label: (Recipe, RecipeStep) -> String) {
        let allSteps = chosen.flatMap { recipe in recipe.steps.map { (recipe, $0) } }
        guard !allSteps.isEmpty else { status = "These recipes do not have any parsed instructions yet."; return }
        let estimates = allSteps.map { recipe, step in
            PlannedStep(recipe: recipe, step: step, duration: duration(recipe, step), active: active(recipe, step), overlapEligible: overlapEligible(recipe, step), label: label(recipe, step))
        }
        let result = DinnerTimelineScheduler.schedule(estimates, dinnerTime: dinnerTime)
        plan = result.activities
        status = result.startsInPast ? "This draft starts in the past. Use an earlier preparation day or change dinner time." : nil
        persistTimeline()
        showingPlan = true
    }

    private func saveTimeline() {
        persistTimeline()
        showingPlan = false
    }

    private func persistTimeline() {
        if let editingTimelineID, let existing = saved.first(where: { $0.id == editingTimelineID }) {
            existing.name = planName
            existing.targetDate = dinnerTime
            existing.recipeIDsData = (try? JSONEncoder().encode(Array(selectedIDs))) ?? existing.recipeIDsData
            existing.activitiesData = (try? JSONEncoder().encode(plan)) ?? existing.activitiesData
            existing.updatedAt = .now
        } else {
            let timeline = DinnerTimeline(name: planName, targetDate: dinnerTime, recipeIDs: Array(selectedIDs), activities: plan)
            context.insert(timeline)
            editingTimelineID = timeline.id
        }
    }

    private func openTimeline(_ timeline: DinnerTimeline) {
        plan = timeline.activities
        planName = timeline.name
        dinnerTime = timeline.targetDate
        editingTimelineID = timeline.id
        selectedIDs = Set((try? JSONDecoder().decode([String].self, from: timeline.recipeIDsData)) ?? [])
    }

    private func persistCompletionIfNeeded() {
        guard let editingTimelineID, let timeline = saved.first(where: { $0.id == editingTimelineID }) else { return }
        timeline.activitiesData = (try? JSONEncoder().encode(plan)) ?? timeline.activitiesData
        timeline.updatedAt = .now
    }

    private func dayOffset(for activityDate: Date) -> Int {
        Calendar.current.dateComponents([.day], from: Calendar.current.startOfDay(for: activityDate), to: Calendar.current.startOfDay(for: dinnerTime)).day ?? 0
    }

    private func duplicate(_ timeline: DinnerTimeline) {
        let calendar = Calendar.current
        guard let nextDinner = calendar.date(byAdding: .year, value: 1, to: timeline.targetDate) else { status = "Could not calculate next year's dinner date."; return }
        let shifted = timeline.activities.map { activity in
            let startOffset = calendar.dateComponents([.day, .hour, .minute], from: timeline.targetDate, to: activity.start)
            let endOffset = calendar.dateComponents([.day, .hour, .minute], from: timeline.targetDate, to: activity.end)
            return TimelineActivity(id: activity.id, recipeTitle: activity.recipeTitle, instruction: activity.instruction, start: calendar.date(byAdding: startOffset, to: nextDinner) ?? activity.start, end: calendar.date(byAdding: endOffset, to: nextDinner) ?? activity.end, active: activity.active, estimateLabel: activity.estimateLabel)
        }
        let recipeIDs = (try? JSONDecoder().decode([String].self, from: timeline.recipeIDsData)) ?? []
        context.insert(DinnerTimeline(name: "\(timeline.name) \(calendar.component(.year, from: nextDinner))", targetDate: nextDinner, recipeIDs: recipeIDs, activities: shifted))
    }

    private func makeChecklist() {
        guard !plan.isEmpty else { checklistError = "This dinner has no saved steps to print."; return }
        guard let url = TimelineChecklistPDF.render(name: planName, dinnerTime: dinnerTime, activities: plan) else { showingChecklistOverflow = true; return }
        checklistShareFile = TimelineShareFile(url: url)
    }

    private func openGroceries(for recipeIDs: [String], titles: [String] = [], activities: [TimelineActivity] = []) {
        let matchingRecipes = resolvedRecipes(
            ids: recipeIDs,
            activityIDs: activities.map(\.id),
            titles: titles + activities.map(\.recipeTitle)
        )
        groceryReviewSession = GroceryReviewSession(recipes: matchingRecipes)
    }

    private func resolvedRecipes(ids: [String], activityIDs: [String] = [], titles: [String] = []) -> [Recipe] {
        var resolved: [Recipe] = []
        var seen = Set<String>()
        let idsFromActivities = activityIDs.compactMap { $0.split(separator: ":", maxSplits: 1).first.map(String.init) }
        for id in ids + idsFromActivities {
            if let recipe = recipes.first(where: { $0.id == id }), seen.insert(recipe.id).inserted { resolved.append(recipe) }
        }
        let titleKeys = Set(titles.map(normalizedRecipeTitle))
        for recipe in recipes where titleKeys.contains(normalizedRecipeTitle(recipe.title)) {
            if seen.insert(recipe.id).inserted { resolved.append(recipe) }
        }
        return resolved
    }

    private func normalizedRecipeTitle(_ value: String) -> String {
        value.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: .current)
            .split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }

    private func dinnerRecipeLabel(title: String, totalTimeMinutes: Int?, servingDate: Date) -> some View {
        HStack {
            Text(title)
            Spacer()
            let startDate = totalTimeMinutes.flatMap { Calendar.current.date(byAdding: .minute, value: -$0, to: servingDate) }
            Text(startDate?.formatted(date: .omitted, time: .shortened) ?? "Start time unknown").font(.caption).foregroundStyle(.secondary)
        }
    }

    private func savedRecipeIDs(_ timeline: DinnerTimeline) -> [String] {
        (try? JSONDecoder().decode([String].self, from: timeline.recipeIDsData)) ?? []
    }

    private func generatedPlanName(for chosen: [Recipe], dinnerTime: Date) -> String {
        let base = chosen.map(\.title).joined(separator: " + ")
        let title = base.isEmpty ? "Dinner" : base
        let matching = saved.filter { Calendar.current.isDate($0.targetDate, inSameDayAs: dinnerTime) }.compactMap { timeline -> Int? in
            if timeline.name == title { return 1 }
            let prefix = title + " number "
            guard timeline.name.hasPrefix(prefix), let number = Int(timeline.name.dropFirst(prefix.count)) else { return nil }
            return number
        }
        guard let highest = matching.max() else { return title }
        return "\(title) number \(highest + 1)"
    }

    private func savedDinnerSummary(_ timeline: DinnerTimeline) -> String {
        let dinner = timeline.targetDate.formatted(date: .abbreviated, time: .shortened)
        guard let start = timeline.activities.map(\.start).min() else { return "Dinner \(dinner) · no steps" }
        let minutes = max(0, Int(timeline.targetDate.timeIntervalSince(start) / 60))
        let duration = minutes >= 60 ? "\(minutes / 60)h \(minutes % 60)m" : "\(minutes)m"
        return "Dinner \(dinner) · starts \(start.formatted(date: .abbreviated, time: .shortened)) · \(duration)"
    }
}

private struct RecipeVoteKey: Hashable {
    let usageID: UUID
    let memberID: UUID
}

struct DinnerDayRatingsView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @Query private var familyMembers: [FamilyMember]
    @Query private var allVotes: [RecipeDinnerVote]
    let dinnerDate: Date
    let items: [DinnerRecipeRatingItem]
    @State private var ratings: [RecipeVoteKey: Double] = [:]
    @State private var errorMessage: String?

    private var dinnerMembers: [FamilyMember] {
        let usageIDs = Set(items.map(\.usageID))
        let existingVoters = Set(allVotes.filter { usageIDs.contains($0.recipeDinnerUsageID) }.map(\.memberID))
        return familyMembers.filter { $0.isActive || existingVoters.contains($0.id) }
            .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    var body: some View {
        List {
            Section("Dinner") { Text(dinnerDate.formatted(date: .complete, time: .omitted)) }
            if dinnerMembers.isEmpty {
                Section("Family ratings") {
                    Text("Add family members in Settings before rating these recipes.")
                        .font(.footnote).foregroundStyle(.secondary)
                }
            } else {
                ForEach(items) { item in
                    Section(item.displayTitle) {
                        ForEach(dinnerMembers) { member in
                            let key = RecipeVoteKey(usageID: item.usageID, memberID: member.id)
                            VStack(alignment: .leading, spacing: 6) {
                                HStack {
                                    Text(member.name)
                                    if !member.isActive { Text("Former member").font(.caption).foregroundStyle(.secondary) }
                                    Spacer()
                                    Text(ratings[key].map { $0.formatted(.number.precision(.fractionLength(0...1))) + " / 5" } ?? "Not rated")
                                        .font(.caption).foregroundStyle(.secondary)
                                }
                                HStack(spacing: 8) {
                                    HalfStarRatingControl(rating: ratings[key]) { ratings[key] = $0 }
                                    if ratings[key] != nil {
                                        Button { ratings[key] = nil } label: { Image(systemName: "xmark.circle") }
                                            .buttonStyle(.plain)
                                            .foregroundStyle(.secondary)
                                            .accessibilityLabel("Clear \(member.name)'s rating for \(item.title)")
                                    }
                                }
                            }
                            .padding(.vertical, 3)
                        }
                    }
                }
            }
            if let errorMessage { Section { Text(errorMessage).font(.footnote).foregroundStyle(.red) } }
        }
        .navigationTitle("Add Ratings")
        .toolbar {
            ToolbarItem(placement: .confirmationAction) { Button("Save") { save() }.disabled(dinnerMembers.isEmpty || items.isEmpty) }
        }
        .onAppear {
            ratings = Dictionary(uniqueKeysWithValues: allVotes
                .filter { vote in items.contains(where: { $0.usageID == vote.recipeDinnerUsageID }) }
                .map { (RecipeVoteKey(usageID: $0.recipeDinnerUsageID, memberID: $0.memberID), $0.stars) })
        }
    }

    private func save() {
        do {
            for item in items {
                for member in dinnerMembers {
                    let key = RecipeVoteKey(usageID: item.usageID, memberID: member.id)
                    if let stars = ratings[key] {
                        try FamilyDinnerStore.saveRecipeVote(usageID: item.usageID, memberID: member.id, stars: stars, in: context)
                    } else {
                        try FamilyDinnerStore.deleteRecipeVote(usageID: item.usageID, memberID: member.id, in: context)
                    }
                }
            }
            try context.save()
            dismiss()
        } catch { errorMessage = error.localizedDescription }
    }
}

private struct HalfStarRatingControl: View {
    let rating: Double?
    let onChange: (Double?) -> Void
    private let starWidth: CGFloat = 26

    var body: some View {
        GeometryReader { geometry in
            HStack(spacing: 2) {
                ForEach(1...5, id: \.self) { index in
                    let fill = min(max((rating ?? 0) - Double(index - 1), 0), 1)
                    ZStack(alignment: .leading) {
                        Image(systemName: "star")
                            .foregroundStyle(.secondary)
                        Image(systemName: "star.fill")
                            .foregroundStyle(.yellow)
                            .mask(alignment: .leading) { Rectangle().frame(width: starWidth * fill) }
                    }
                    .frame(width: starWidth, height: 32)
                }
            }
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0).onChanged { gesture in
                let portion = min(max(gesture.location.x / max(geometry.size.width, 1), 0), 1)
                onChange(min(max((portion * 5 * 2).rounded() / 2, 0.5), 5))
            })
            .accessibilityElement()
            .accessibilityLabel("Family rating")
            .accessibilityValue(rating.map { "\($0.formatted()) out of 5" } ?? "Not rated")
            .accessibilityAdjustableAction { direction in
                let next = (rating ?? 0) + (direction == .increment ? 0.5 : -0.5)
                onChange(next < 0.5 ? nil : min(next, 5))
            }
        }
        .frame(width: starWidth * 5 + 8, height: 34)
    }
}

private struct DinnerRecommendationPromptView: View {
    let recipes: [Recipe]
    let dinnerDate: Date
    let onRecipeAdded: (Recipe) -> Void
    @AppStorage("aiProvider") private var aiProvider = "openai"
    @AppStorage("openAIModel") private var openAIModel = "gpt-6-astra"
    @State private var prompt = ""
    @State private var recommendations: [DinnerRecipeRecommendation]?
    @State private var recommendationMessage: String?
    @State private var loadingRecommendations = false
    @State private var recipeToAdd: Recipe?
    @State private var addedRecipe: Recipe?

    private var resultRecipes: [(DinnerRecipeRecommendation, Recipe)] {
        (recommendations ?? []).compactMap { recommendation in
            recipes.first(where: { $0.id == recommendation.recipeID }).map { (recommendation, $0) }
        }
    }

    var body: some View {
        List {
            Section("What would you like for dinner?") {
                TextField("Describe what you’re craving or what you have", text: $prompt, axis: .vertical)
                    .lineLimit(3...6)
                    .textInputAutocapitalization(.sentences)
                Text("Try: “I have a loaf of bread. What could I use it for or pair with dinner?” or “We have a lot of frozen beef. What could we make?”")
                    .font(.footnote).foregroundStyle(.secondary)
                if aiProvider == "openai" {
                    Text("Uses your configured OpenAI model. Your request and relevant recipe details are sent to OpenAI.")
                        .font(.footnote).foregroundStyle(.secondary)
                } else {
                    Text("Uses the on-device model on this iPhone. The request stays on this device; there is no cloud fallback.")
                        .font(.footnote).foregroundStyle(.secondary)
                }
                Button {
                    Task { await findRecommendations() }
                } label: {
                    if loadingRecommendations {
                        HStack { ProgressView(); Text("Finding dinner ideas…") }
                    } else {
                        Label("Find dinner ideas", systemImage: "sparkles")
                    }
                }
                .disabled(loadingRecommendations || prompt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                if let recommendationMessage {
                    Text(recommendationMessage).font(.footnote).foregroundStyle(.red)
                }
            }
            if let recommendations {
                if recommendations.isEmpty || resultRecipes.isEmpty {
                    ContentUnavailableView("No strong matches found", systemImage: "text.magnifyingglass", description: Text("Try naming an ingredient, a dish you’re craving, or how much time you have. You can also return to Dinner and browse your recipes."))
                } else {
                    Section("Suggestions") {
                        ForEach(resultRecipes, id: \.1.id) { recommendation, recipe in
                            VStack(alignment: .leading, spacing: 10) {
                                NavigationLink {
                                    RecipeDetailView(recipe: recipe)
                                } label: {
                                    VStack(alignment: .leading, spacing: 5) {
                                        Text(recipe.title).font(.headline)
                                        Text(recommendation.reason).font(.subheadline).foregroundStyle(.secondary)
                                    }.frame(maxWidth: .infinity, alignment: .leading)
                                }
                                Button {
                                    recipeToAdd = recipe
                                } label: {
                                    Label("Add to Dinner…", systemImage: "calendar.badge.plus")
                                        .font(.subheadline)
                                }
                                .buttonStyle(.borderless)
                            }
                            .padding(.vertical, 5)
                        }
                    }
                }
            }
        }
        .navigationTitle("Plan dinner")
        .scrollDismissesKeyboard(.interactively)
        .sheet(item: $recipeToAdd, onDismiss: {
            if let addedRecipe { onRecipeAdded(addedRecipe) }
        }) { recipe in
            AddRecipeToDinnerView(recipe: recipe, initialDinnerDate: dinnerDate) { addedRecipe = recipe }
        }
    }

    @MainActor private func findRecommendations() async {
        let request = prompt.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !request.isEmpty else { return }
        loadingRecommendations = true
        recommendationMessage = nil
        recommendations = nil
        defer { loadingRecommendations = false }
        do {
            if aiProvider == "on-device" {
                recommendations = try await DinnerRecommendationPlanner.recommendOnDevice(prompt: request, recipes: recipes)
            } else {
                recommendations = try await DinnerRecommendationPlanner.recommend(prompt: request, recipes: recipes, model: openAIModel, key: KeychainKey.read())
            }
        } catch {
            recommendationMessage = error.localizedDescription
        }
    }
}

private struct PlannedStep {
    let recipe: Recipe
    let step: RecipeStep
    let duration: Int
    let active: Bool
    let overlapEligible: Bool
    let label: String
}

private enum DinnerTimelineScheduler {
    static func schedule(_ steps: [PlannedStep], dinnerTime: Date) -> (activities: [TimelineActivity], startsInPast: Bool) {
        var activeCursor = dinnerTime
        var nextStepStartByRecipe: [String: Date] = [:]
        var activities: [TimelineActivity] = []
        for item in steps.reversed() {
            let recipeID = item.recipe.id
            let downstreamStart = nextStepStartByRecipe[recipeID] ?? dinnerTime
            let safeToOverlap = item.overlapEligible && !item.active && !containsSafetyCriticalWait(item.step.originalInstruction)
            let end = safeToOverlap ? downstreamStart : min(activeCursor, downstreamStart)
            let start = end.addingTimeInterval(TimeInterval(-max(1, item.duration) * 60))
            if !safeToOverlap { activeCursor = start }
            nextStepStartByRecipe[recipeID] = start
            activities.append(TimelineActivity(
                id: "\(recipeID):\(item.step.id)", recipeTitle: item.recipe.title,
                instruction: item.step.originalInstruction, start: start, end: end,
                active: item.active, estimateLabel: item.label
            ))
        }
        let ordered = activities.sorted { $0.start < $1.start }
        return (ordered, (ordered.first?.start ?? dinnerTime) < Date())
    }

    private static func containsSafetyCriticalWait(_ instruction: String) -> Bool {
        let text = instruction.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: .current)
        let terms = ["rest", "cool", "chill", "refrigerat", "marinat", "overnight", "proof", "rise", "thermometer", "internal temperature", "until", "at least"]
        return terms.contains { text.contains($0) }
    }
}

private struct TimelineShareFile: Identifiable {
    let id = UUID()
    let url: URL
}

private struct TimelineDayGroup: Identifiable {
    let offset: Int
    let activityIndices: [Int]
    var id: Int { offset }
    var title: String {
        switch offset {
        case 0: "Today"
        case 1: "Yesterday"
        case 2: "2 days before"
        case let days where days > 2: "\(days) days before"
        default: "After dinner"
        }
    }
}

private struct TimelineActivityRow: View {
    @Binding var activity: TimelineActivity

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Button { activity.isComplete.toggle() } label: {
                Image(systemName: activity.isComplete ? "checkmark.square.fill" : "square")
                    .font(.title3).foregroundStyle(activity.isComplete ? Color.accentColor : Color.secondary)
                    .frame(width: 44, height: 44).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(activity.isComplete ? "Mark step incomplete" : "Mark step complete")
            VStack(alignment: .leading, spacing: 5) {
                Text(activity.start.formatted(date: .omitted, time: .shortened)).font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                Text(activity.recipeTitle).font(.headline)
                TextField("Checklist instruction", text: $activity.instruction, axis: .vertical).font(.subheadline).lineLimit(2...6)
                Text(activity.estimateLabel + (activity.active ? " · active" : " · passive")).font(.caption).foregroundStyle(.secondary)
            }.padding(.vertical, 8)
        }
        .listRowInsets(EdgeInsets(top: 4, leading: 16, bottom: 4, trailing: 16))
        .opacity(activity.isComplete ? 0.62 : 1)
    }
}

private struct DinnerTimelineCookingView: View {
    @Binding var activities: [TimelineActivity]
    let dinnerTime: Date
    let recipes: [Recipe]
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    @State private var currentIndex = 0

    private var current: TimelineActivity? { activities.indices.contains(currentIndex) ? activities[currentIndex] : nil }
    private var completedCount: Int { activities.filter(\.isComplete).count }
    private var currentIngredients: [RecipeIngredient] {
        guard let current,
              let separator = current.id.firstIndex(of: ":") else { return [] }
        let recipeID = String(current.id[..<separator])
        let stepID = String(current.id[current.id.index(after: separator)...])
        guard !recipeID.isEmpty, !stepID.isEmpty,
              let recipe = recipes.first(where: { $0.id == recipeID }),
              let step = recipe.steps.first(where: { $0.id == stepID }) else { return [] }
        let ingredientIDs = Set(step.ingredientIDs)
        return recipe.ingredients.filter { ingredientIDs.contains($0.id) }
    }

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 22) {
                if let current {
                    Text("STEP \(currentIndex + 1) OF \(activities.count)").font(.caption.weight(.bold)).tracking(1.4).foregroundStyle(.secondary)
                    ProgressView(value: Double(completedCount), total: Double(max(activities.count, 1)))
                    ScrollView {
                        VStack(alignment: .leading, spacing: 16) {
                            Text(dayTitle(for: current.start)).font(.subheadline.weight(.semibold)).foregroundStyle(.secondary)
                            Text(current.start.formatted(date: .omitted, time: .shortened)).font(.title3.weight(.medium))
                            Text(current.recipeTitle).font(.system(.title2, design: .serif).weight(.semibold))
                            if !currentIngredients.isEmpty {
                                VStack(alignment: .leading, spacing: 5) {
                                    ForEach(currentIngredients) { ingredient in
                                        HStack(alignment: .firstTextBaseline, spacing: 4) {
                                            Text(ingredient.quantity).foregroundStyle(.secondary).frame(width: 60, alignment: .trailing)
                                            Text(ingredient.name).font(.system(.title2, design: .rounded, weight: .medium)).frame(maxWidth: .infinity, alignment: .leading)
                                        }.fixedSize(horizontal: false, vertical: true)
                                    }
                                }
                            }
                            Text(current.instruction).font(.system(.title, design: .serif)).fixedSize(horizontal: false, vertical: true).lineSpacing(5)
                            Text(current.estimateLabel + (current.active ? " · active" : " · passive")).font(.footnote).foregroundStyle(.secondary)
                        }.frame(maxWidth: .infinity, alignment: .leading).padding(.vertical, 8)
                    }
                    Button { activities[currentIndex].isComplete.toggle() } label: {
                        Label(activities[currentIndex].isComplete ? "Mark incomplete" : "Mark complete", systemImage: activities[currentIndex].isComplete ? "checkmark.square.fill" : "square")
                            .frame(maxWidth: .infinity, minHeight: 50)
                    }.buttonStyle(.bordered)
                    HStack(spacing: 14) {
                        Button { currentIndex = max(0, currentIndex - 1) } label: { Label("Previous", systemImage: "chevron.left").frame(maxWidth: .infinity, minHeight: 52) }.buttonStyle(.bordered).disabled(currentIndex == 0)
                        Button { if currentIndex + 1 < activities.count { currentIndex += 1 } else { dismiss() } } label: { HStack { Text(currentIndex + 1 == activities.count ? "Finish" : "Next"); Image(systemName: "chevron.right") }.frame(maxWidth: .infinity, minHeight: 52) }.buttonStyle(.borderedProminent)
                    }
                } else {
                    ContentUnavailableView("No dinner steps", systemImage: "checklist")
                }
            }
            .padding(22)
            .navigationTitle("Dinner mode")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
            .onAppear {
                currentIndex = activities.firstIndex(where: { !$0.isComplete }) ?? max(activities.count - 1, 0)
                setAwake(scenePhase == .active)
            }
            .onChange(of: scenePhase) { _, phase in setAwake(phase == .active) }
            .onDisappear { setAwake(false) }
        }
    }

    private func dayTitle(for date: Date) -> String {
        let days = Calendar.current.dateComponents([.day], from: Calendar.current.startOfDay(for: date), to: Calendar.current.startOfDay(for: dinnerTime)).day ?? 0
        return switch days {
        case 0: "Today"
        case 1: "Yesterday"
        case let value where value > 1: "\(value) days before"
        default: "After dinner"
        }
    }

    private func setAwake(_ awake: Bool) { UIApplication.shared.isIdleTimerDisabled = awake }
}
