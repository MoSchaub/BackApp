// SPDX-FileCopyrightText: 2024 Moritz Schaub <moritz@pfaender.net>
//
// SPDX-License-Identifier: AGPL-3.0-or-later
//
//  BackAppData+Shared.swift
//  
//
//  Created by moritz on 04.06.21.
//

import GRDB
import Foundation
import BakingRecipeFoundation

extension BackAppData {
    public static let shared = makeShared()
    
    /// Creates a new `BackAppData` for tests and debugging.
    ///
    /// The returned value is a new `BackAppData` (it is not `shared` itself), but it is backed by the same
    /// single `DatabasePool` as `shared`, so writes and `ValueObservation`s are shared across all instances.
    ///
    /// - Warning: Resetting (or requesting the testing recipe) deletes the recipes every other instance sees,
    ///   including `shared`. Tests using it must therefore still run serialized.
    ///   It is not backed by an in-memory or temporary database because tests mix it with `BackAppData.shared`
    ///   and expect both to see the same data.
    public static func shared(includeTestingRecipe: Bool = false, resetDatabase: Bool = false) -> BackAppData {
        return makeShared(includeTestingRecipe: includeTestingRecipe, resetDatabase: resetDatabase)
    }

    /// The one `DatabasePool` on `db.sqlite` for the whole process.
    ///
    /// GRDB requires a single pool per database file per process, so every `BackAppData` created by
    /// `makeShared` uses this pool. Static lets are initialized lazily and exactly once (thread-safe),
    /// and both `DatabasePool` and `any Error` are `Sendable`, so the `Result` is `Sendable` too.
    private static let sharedDatabasePool: Result<DatabasePool, any Error> = Result {
        try makeSharedDatabasePool()
    }

    private static func makeSharedDatabasePool() throws -> DatabasePool {
        // Pick a folder for storing the SQLite database, as well as
        // the various temporary files created during normal database
        // operations (https://sqlite.org/tempfiles.html).
        let fileManager = FileManager()
        let folderURL = try fileManager
            .url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
            .appendingPathComponent("database", isDirectory: true)

        // Create the database folder if needed
        try fileManager.createDirectory(at: folderURL, withIntermediateDirectories: true)

        // Connect to a database on disk
        // See https://github.com/groue/GRDB.swift/blob/master/README.md#database-connections
        let dbURL = folderURL.appendingPathComponent("db.sqlite")
        // Wait instead of failing with SQLITE_BUSY when other processes
        // (e.g. the app and a UI test runner) access the same file.
        var configuration = Configuration()
        configuration.busyMode = .timeout(5)
        let dbPool = try DatabasePool(path: dbURL.path, configuration: configuration)
        try BackAppData.migrate(dbPool, backingUpIn: folderURL)
        return dbPool
    }

    private static func makeShared(includeTestingRecipe: Bool = false, resetDatabase: Bool = false) -> BackAppData {
        do {
            let dbPool = try sharedDatabasePool.get()

            // Create the AppDatabase (re-running the migrator on an already migrated pool is a no-op)
            let appData = try BackAppData(dbPool)
            
            // Support for tests: start with an empty database
            let startsEmpty = CommandLine.arguments.contains("-reset")

            // adds the bundled example recipes for new users in their language (falls back to english),
            // but not for the UI tests, which would delete them again right away
            if Standarts.newUser, !startsEmpty, appData.allRecipes.isEmpty {
                // only mark the user as known once examples are stored, so the next launch
                // tries again if nothing could be saved, e.g. because the device is full
                if importBundledExampleRecipes(into: appData) > 0 {
                    Standarts.newUser = false
                }
            }

            // Support for tests: delete the database if requested
            if startsEmpty || includeTestingRecipe || resetDatabase {
                try? appData.deleteAll(of: Recipe.self)
            }
            
            // Support for tests: add standart recipe to database if requested
            if CommandLine.arguments.contains("-includeTestingRecipe") || includeTestingRecipe {
                let recipeExample = Recipe.example
                var recipe = recipeExample.recipe
                
                appData.insert(&recipe)
                
                let id = recipe.id
                
                let stepIngredients = recipeExample.stepIngredients
                
                _ = stepIngredients.map {
                    var step = $0.step
                    step.recipeId = id
                    appData.insert(&step)
                    
                    let stepId = step.id
                    
                    for ingredient in $0.ingredients {
                        var ingredient = ingredient
                        ingredient.stepId = stepId
                        appData.insert(&ingredient)
                    }
                }
            }
            
            // Support for README screenshots: replace the database with the bundled example recipes
            if CommandLine.arguments.contains("-screenshotMode") {
                try? appData.deleteAll(of: Recipe.self)
                appData.importBundledExampleRecipes(favouriteFilePrefix: "2")
            }
            
            return appData
        } catch {
            // Replace this implementation with code to handle the error appropriately.
            // fatalError() causes the application to generate a crash log and terminate.
            //
            // Typical reasons for an error here include:
            // * The parent directory cannot be created, or disallows writing.
            // * The database is not accessible, due to permissions or data protection when the device is locked.
            // * The device is out of space.
            // * The database could not be migrated to its latest schema version.
            // Check the error message to determine what the actual problem was.
            fatalError("Unresolved error \(error)")
        }
    }
    
    /// The bundled example recipe files for a language.
    /// The files are named like `1en.bakingAppRecipe`, so the language code follows the leading digit.
    static func bundledExampleRecipeURLs(for language: String, in bundle: Bundle = .main) -> [URL] {
        let urls = bundle.urls(forResourcesWithExtension: "bakingAppRecipe", subdirectory: nil) ?? []
        return urls
            .filter { $0.lastPathComponent.dropFirst().hasPrefix(language) }
            .sorted { $0.lastPathComponent < $1.lastPathComponent }
    }

    /// Imports the bundled example recipes in the preferred language of the app,
    /// or in english if there are no examples for that language.
    ///
    /// Synchronous, so the examples are stored before setup continues (e.g. before `-screenshotMode` deletes all recipes),
    /// and without the alert `open(_:)` shows, because the user didn't ask for this import.
    /// - Returns: the number of imported recipes, 0 if none could be read or saved
    @discardableResult
    static func importBundledExampleRecipes(into appData: BackAppData, bundle: Bundle = .main) -> Int {
        let preferred = bundle.preferredLocalizations.first ?? "en"
        var urls = bundledExampleRecipeURLs(for: preferred, in: bundle)
        if urls.isEmpty {
            urls = bundledExampleRecipeURLs(for: "en", in: bundle)
        }
        var importedCount = 0
        for url in urls {
            guard let data = try? Data(contentsOf: url) else { continue }
            importedCount += appData.importData(data, ids: .fixed(for: url)) ?? 0
        }
        return importedCount
    }

    /// Creates an empty database for SwiftUI previews and other testing purposes
    static func empty() -> BackAppData {
        // Connect to an in-memory database
        // See https://github.com/groue/GRDB.swift/blob/master/README.md#database-connections
        let dbQueue = try! DatabaseQueue()
        return try! BackAppData(dbQueue)
    }
    
}

extension BackAppData {
    /// Synchronously imports the example recipes bundled with the app (e.g. `1en.bakingAppRecipe`)
    /// for the current language, so screenshots always show the same data.
    /// - Parameter favouriteFilePrefix: recipes from files starting with this prefix are marked as favourites
    fileprivate func importBundledExampleRecipes(favouriteFilePrefix: String) {
        let language = Bundle.main.preferredLocalizations.first ?? "en"
        guard let urls = Bundle.main.urls(forResourcesWithExtension: "bakingAppRecipe", subdirectory: nil) else { return }
        
        let exampleURLs = urls
            .filter { $0.lastPathComponent.dropFirst().hasPrefix(language) }
            .sorted { $0.lastPathComponent < $1.lastPathComponent }
        
        for url in exampleURLs {
            guard let data = try? Data(contentsOf: url) else { continue }
            let existingIds = Set(allRecipes.map(\.id))
            _ = importData(data)
            
            if url.lastPathComponent.hasPrefix(favouriteFilePrefix) {
                for var recipe in allRecipes where !existingIds.contains(recipe.id) {
                    toggleFavorite(for: &recipe)
                }
            }
        }
    }
}
