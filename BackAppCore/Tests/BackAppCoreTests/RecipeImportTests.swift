// SPDX-FileCopyrightText: 2026 Moritz Schaub <moritz@pfaender.net>
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import Foundation
import Testing
@testable import BackAppCore
@testable import BakingRecipeFoundation
import BakingRecipeStrings

/// Regression tests for importing recipe files (issue #35).
///
/// `open(_:)` reports its outcome through the `.alertShouldBePresented` notification,
/// with the alert's title and message in its `userInfo`, so the
/// user has to be told about every import, including ones that fail.
@Suite(.serialized)
struct RecipeImportTests {

    let appData = BackAppData.empty()

    @Test("Opening a valid recipe file imports it and reports success")
    func openingValidFileReportsSuccess() async throws {
        let url = try writeTemporaryFile(contents: """
        {"recipes": [{"name": "Imported Bread", "number": 0, "steps": [
            {"name": "Mix", "duration": 600, "number": 0,
             "ingredients": [{"name": "Flour", "mass": 500, "number": 0, "type": 0}]}
        ]}]}
        """)

        let alert = await openAndWaitForAlert(url)

        #expect(appData.allRecipes.map(\.name) == ["Imported Bread"])
        #expect(appData.allIngredients.map(\.name) == ["Flour"])
        #expect(alert.title == Strings.success)
        #expect(alert.message == Strings.recipesImported(1))
    }

    @Test("The difficulty is imported from its own key, not from the info text")
    func importingTheDifficulty() async throws {
        let url = try writeTemporaryFile(contents: """
        {"recipes": [
            {"name": "Hard Bread", "info": "A hearty rye bread", "difficulty": 2, "number": 0},
            {"name": "Easy Bread", "info": "1", "difficulty": 0, "number": 1}
        ]}
        """)

        _ = await openAndWaitForAlert(url)

        let difficulties = Dictionary(uniqueKeysWithValues: appData.allRecipes.map { ($0.name, $0.difficulty) })
        #expect(difficulties["Hard Bread"] == .hard)
        // the info text was read as the difficulty, so "1" made this recipe medium
        #expect(difficulties["Easy Bread"] == .easy)
    }

    @Test("Opening a file that cannot be read reports an error")
    func openingUnreadableFileReportsError() async {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("missing-\(UUID().uuidString).bakingAppRecipe")

        let alert = await openAndWaitForAlert(url)

        #expect(appData.allRecipes.isEmpty)
        #expect(alert.title == Strings.Alert_Error)
        #expect(alert.message.isEmpty == false, "The user should be told why nothing was imported")
    }

    @Test("Opening a file without recipes reports an error")
    func openingFileWithoutRecipesReportsError() async throws {
        let url = try writeTemporaryFile(contents: #"{"something": "else"}"#)

        let alert = await openAndWaitForAlert(url)

        #expect(appData.allRecipes.isEmpty)
        #expect(alert.title == Strings.Alert_Error)
        #expect(alert.message.isEmpty == false, "The user should be told why nothing was imported")
    }

    @Test("Numbers that are out of range don't crash the app", arguments: [
        #"{"name": "Bread", "times": 1e200}"#,
        #"{"name": "Bread", "times": 1e-200}"#,
        #"{"name": "Bread", "times": -3}"#,
        #"{"name": "Bread", "times": 1, "steps": [{"name": "Rest", "duration": 1e30, "temperature": 1e30}]}"#,
        #"{"name": "Bread", "times": 1, "steps": [{"name": "Rest", "duration": -600}]}"#,
    ])
    func importingOutOfRangeNumbers(recipeJSON: String) throws {
        #expect(appData.importData(Data(#"{"recipes": [\#(recipeJSON)]}"#.utf8)) == 1)

        let recipe = try #require(appData.allRecipes.first)
        #expect(recipe.times == 1)
        for step in appData.allSteps {
            #expect(step.duration == 0)
            #expect(step.temperature == nil)
        }
        // what the recipe's screen shows
        let recipeId = try #require(recipe.id)
        _ = try #require(try appData.dbWriter.read { try appData.recipeInfo(recipeId: recipeId, db: $0) })
    }

    @Test("A recipe without a quantity, or with 0 pieces, is imported as one piece",
          arguments: [#"{"name": "Bread"}"#, #"{"name": "Bread", "times": 0}"#])
    func importingWithoutQuantity(recipeJSON: String) throws {
        appData.importData(Data(#"{"recipes": [\#(recipeJSON)]}"#.utf8))
        #expect(appData.allRecipes.map(\.times) == [1])
    }

    @Test("Quantities, durations and temperatures in range are imported unchanged")
    func importingNumbersInRange() throws {
        appData.importData(Data("""
        {"recipes": [{"name": "Bread", "times": 1.5, "steps": [
            {"name": "Cold rest", "duration": 432000, "temperature": -18, "number": 0},
            {"name": "Bake", "duration": 90, "temperature": 450, "number": 1}
        ]}]}
        """.utf8))
        #expect(appData.allRecipes.map(\.times) == [1.5])
        #expect(appData.allSteps.map(\.duration) == [432000, 90])
        #expect(appData.allSteps.map(\.temperature) == [-18, 450])
    }

    @Test("A recipe an earlier version stored with an invalid quantity can be read again")
    func readingStoredInvalidQuantity() throws {
        appData.importData(Data(#"{"recipes": [{"name": "Bread", "steps": [{"name": "Rest"}]}]}"#.utf8))
        try appData.dbWriter.write { db in
            try db.execute(sql: "UPDATE Recipe SET times = 'NaN'")
            try db.execute(sql: "UPDATE Step SET duration = 1e30")
        }
        let recipe = try #require(appData.allRecipes.first)
        #expect(recipe.times == nil)
        #expect(recipe.timesForScaling == 1)
        let recipeId = try #require(recipe.id)
        _ = try #require(try appData.dbWriter.read { try appData.recipeInfo(recipeId: recipeId, db: $0) })
    }

    @Test("Kneading steps and end temperatures survive exporting and importing")
    func exportingKneadingAndEndTemperature() throws {
        var recipe = Recipe(name: "Bread", number: 0)
        appData.insert(&recipe)
        let recipeId = try #require(recipe.id)
        var knead = Step(name: "Knead", isKneadingStep: true, recipeId: recipeId, number: 0)
        knead.endTemp = 26.5
        appData.insert(&knead)
        var bake = Step(name: "Bake", recipeId: recipeId, number: 1)
        appData.insert(&bake)

        let url = try #require(appData.exportRecipesToFile(recipes: [recipe]))
        let imported = BackAppData.empty()
        #expect(imported.importData(try Data(contentsOf: url)) == 1)

        let steps = Dictionary(uniqueKeysWithValues: imported.allSteps.map { ($0.name, $0) })
        #expect(steps["Knead"]?.isKneadingStep == true)
        #expect(steps["Knead"]?.endTemp == 26.5)
        #expect(steps["Bake"]?.isKneadingStep == false)
        #expect(steps["Bake"]?.endTemp == nil)
    }

    @Test("Every ingredient type survives exporting and importing", arguments: Ingredient.Style.allCases)
    func exportingIngredientTypes(type: Ingredient.Style) throws {
        var recipe = Recipe(name: "Bread", number: 0)
        appData.insert(&recipe)
        var step = Step(name: "Mix", recipeId: try #require(recipe.id), number: 0)
        appData.insert(&step)
        // the initializer doesn't detect the type from the name
        var ingredient = Ingredient(stepId: try #require(step.id), amount: 10, type: type, number: 0)
        appData.insert(&ingredient)

        let url = try #require(appData.exportRecipesToFile(recipes: [recipe]))
        let imported = BackAppData.empty()
        imported.importData(try Data(contentsOf: url))

        #expect(imported.allIngredients.map(\.type) == [type])
    }

    @Test("The example recipes are stored when the import returns, without alerts")
    func importingExampleRecipes() async throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("examples-\(UUID().uuidString).bundle", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        for number in 1...2 {
            try Data(#"{"recipes": [{"name": "Example \#(number)", "number": \#(number)}]}"#.utf8)
                .write(to: directory.appendingPathComponent("\(number)en.bakingAppRecipe"))
        }
        let bundle = try #require(Bundle(url: directory))
        let alerts = AlertCounter(directoryName: directory.lastPathComponent)

        #expect(BackAppData.importBundledExampleRecipes(into: appData, bundle: bundle) == 2)

        // no waiting: launch arguments like -screenshotMode delete the recipes right after this
        #expect(appData.allRecipes.map(\.name).sorted() == ["Example 1", "Example 2"])

        // `open(_:)` would post its alerts from the import queue on the main queue
        await withCheckedContinuation { continuation in
            BackAppData.importQueue.async { DispatchQueue.main.async { continuation.resume() } }
        }
        #expect(alerts.count == 0)
    }

    // MARK: Helpers

    private func writeTemporaryFile(contents: String) throws -> URL {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("\(UUID().uuidString).bakingAppRecipe")
        try Data(contents.utf8).write(to: url)
        return url
    }

    /// Opens `url` and waits until the import posts `.alertShouldBePresented` for it,
    /// then returns the alert it asked the UI to show.
    private func openAndWaitForAlert(_ url: URL) async -> (title: String, message: String) {
        await withCheckedContinuation { continuation in
            let observation = SingleNotificationObservation()
            observation.start(forName: .alertShouldBePresented) { notification in
                // other suites may import concurrently, so ignore alerts for other files
                if let openedURL = notification.object as? URL, openedURL != url { return false }
                let title = notification.userInfo?[BackAppData.AlertUserInfoKey.title] as? String ?? ""
                let message = notification.userInfo?[BackAppData.AlertUserInfoKey.message] as? String ?? ""
                continuation.resume(returning: (title, message))
                return true
            }
            appData.open(url)
        }
    }
}

/// Counts the import alerts for files in one directory, other suites may import concurrently.
private final class AlertCounter: @unchecked Sendable {
    private let lock = NSLock()
    private var alerts = 0
    private var token: NSObjectProtocol?

    init(directoryName: String) {
        token = NotificationCenter.default.addObserver(forName: .alertShouldBePresented, object: nil, queue: nil) { [weak self] notification in
            guard let self, let url = notification.object as? URL, url.pathComponents.contains(directoryName) else { return }
            self.lock.lock()
            defer { self.lock.unlock() }
            self.alerts += 1
        }
    }

    deinit {
        if let token { NotificationCenter.default.removeObserver(token) }
    }

    var count: Int {
        lock.lock()
        defer { lock.unlock() }
        return alerts
    }
}

/// Observes a notification until `handler` returns true for one of them, then stops observing.
/// The handler runs on the posting thread, so the observer token is guarded by a lock,
/// and once one call has returned true it is never called again.
private final class SingleNotificationObservation: @unchecked Sendable {
    private let lock = NSLock()
    private var token: NSObjectProtocol?
    private var isFinished = false

    func start(forName name: Notification.Name, handler: @escaping @Sendable (Notification) -> Bool) {
        let token = NotificationCenter.default.addObserver(forName: name, object: nil, queue: nil) { [self] notification in
            lock.lock()
            defer { lock.unlock() }
            guard isFinished == false, handler(notification) else { return }
            isFinished = true
            stop()
        }
        lock.lock()
        defer { lock.unlock() }
        if isFinished {
            NotificationCenter.default.removeObserver(token)
        } else {
            self.token = token
        }
    }

    /// must be called with `lock` held
    private func stop() {
        if let token {
            NotificationCenter.default.removeObserver(token)
            self.token = nil
        }
    }
}
