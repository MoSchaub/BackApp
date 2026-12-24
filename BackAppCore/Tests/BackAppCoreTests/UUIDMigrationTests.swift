// SPDX-FileCopyrightText: 2026 Moritz Schaub <moritz@pfaender.net>
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import BakingRecipeFoundation
import BakingRecipeStrings
import Foundation
import GRDB
import SQLiteData
import Testing
@testable import BackAppCore

/// The migration of databases from version 1.4 and earlier, which had integer keys.
@Suite("Migration to UUIDs")
struct UUIDMigrationTests {

    /// a new folder with a v3 database: an image, three levels of substeps, ingredients and a recipe without steps
    private func makeV3Database() throws -> (pool: DatabasePool, folder: URL) {
        // like the app's folder, with a space in the path
        let folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("\(UUID().uuidString)/Application Support", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let pool = try DatabasePool(path: folder.appendingPathComponent("db.sqlite").path)
        try BackAppData.migrator.migrate(pool, upTo: "v3")
        try pool.write { db in
            try db.execute(sql: """
                INSERT INTO Recipe (id, name, info, isFavorite, difficulty, inverted, times, date, imageData, number) VALUES
                    (3, 'Brot', 'knusprig', 1, 2, 1, 2.5, '2026-01-02 03:04:05.678', x'DEADBEEF', 0),
                    (7, 'Leer', '', 0, 0, 0, NULL, '2026-02-02 03:04:05.678', NULL, 1);
                INSERT INTO Step (id, name, duration, temperature, notes, recipeId, superStepId, number, isKneadingStep, endTemp) VALUES
                    (10, 'Hauptteig', 600, 26, 'Notiz', 3, NULL, 0, 1, 31.5),
                    (11, 'Sauerteig', 1200, NULL, '', 3, 10, 1, 0, NULL),
                    (12, 'Anstellgut', 1800, NULL, '', 3, 11, 2, 0, NULL),
                    (13, 'Quellstück', 300, NULL, '', 3, 10, 3, 0, NULL),
                    (15, 'Backen', 3000, NULL, '', 3, NULL, 4, 0, NULL);
                INSERT INTO Ingredient (id, name, temperature, mass, c, stepId, number) VALUES
                    (100, 'Mehl', NULL, 500, 1.465, 10, 0),
                    (101, 'Wasser', 20, 300, 4.187, 10, 1),
                    (102, 'Roggen', NULL, 50, 1.465, 12, 0);
                """)
        }
        return (pool, folder)
    }

    /// the content with names in place of keys, so that it can be compared across the migration
    private func content(_ db: Database, images: String) throws -> [String] {
        try Row.fetchAll(db, sql: """
            SELECT r.name, info, isFavorite, difficulty, inverted, times, date, \(images), number FROM Recipe r ORDER BY r.name
            """).map(\.description)
        + Row.fetchAll(db, sql: """
            SELECT s.name, s.duration, s.temperature, s.notes, r.name AS recipe, p.name AS super, s.number, s.isKneadingStep, s.endTemp
            FROM Step s LEFT JOIN Recipe r ON r.id = s.recipeId LEFT JOIN Step p ON p.id = s.superStepId ORDER BY s.name
            """).map(\.description)
        + Row.fetchAll(db, sql: """
            SELECT i.name, i.temperature, i.mass, i.c, s.name AS step, i.number
            FROM Ingredient i LEFT JOIN Step s ON s.id = i.stepId ORDER BY i.name
            """).map(\.description)
    }

    @Test("Recipes, steps, ingredients and images are the same afterwards")
    func contentSurvives() throws {
        let (pool, _) = try makeV3Database()
        let before = try pool.read { try content($0, images: "hex(imageData) AS image") }

        let appData = try BackAppData(pool)

        let after = try pool.read {
            try content($0, images: "hex((SELECT imageData FROM RecipeImage WHERE recipeId = r.id)) AS image")
        }
        #expect(before.count == 10)
        #expect(before == after)

        try pool.read { db in
            #expect(try Row.fetchAll(db, sql: "PRAGMA foreign_key_check").isEmpty)
            #expect(try String.fetchAll(db, sql: "PRAGMA integrity_check") == ["ok"])
            for table in ["Recipe", "Step", "Ingredient"] {
                let ids = try String.fetchAll(db, sql: "SELECT id FROM \(table)")
                #expect(ids.allSatisfy { RecordID(uuidString: $0)?.uuidString == $0 }, "lowercase UUIDs")
            }
            #expect(try Int.fetchOne(db, sql: "SELECT count(*) FROM RecipeImage") == 1, "none for the recipe without an image")
            #expect(try Int.fetchOne(db, sql: "SELECT count(*) FROM sqlite_temp_master") == 0)
        }

        // the app's own queries find the migrated records
        let bread = try #require(appData.allRecipes.first)
        #expect(bread.name == "Brot")
        #expect(appData.imageData(for: bread.id) == Data([0xDE, 0xAD, 0xBE, 0xEF]))
        #expect(appData.reorderedSteps(for: bread.id).map(\.name) == ["Anstellgut", "Sauerteig", "Quellstück", "Hauptteig", "Backen"])
        #expect(appData.numberOfAllIngredients(for: bread.id) == 3)

        appData.delete(bread)
        #expect(appData.allRecipes.map(\.name) == ["Leer"])
        #expect(appData.allSteps.isEmpty)
        #expect(appData.allIngredients.isEmpty)
        #expect(appData.imageData(for: bread.id) == nil)
    }

    @Test("Records with the same number keep their order")
    func orderSurvives() throws {
        let (pool, _) = try makeV3Database()
        let names = (0..<20).map { "Schritt \($0)" }
        try pool.write { db in
            for name in names {
                try db.execute(sql: "INSERT INTO Step (name, duration, recipeId, number) VALUES (?, 60, 7, 0)", arguments: [name])
            }
        }
        let appData = try BackAppData(pool)
        let recipe = try #require(appData.allRecipes.last)
        #expect(appData.steps(with: recipe.id).map(\.name) == names)
    }

    @Test("Rows without a parent don't stop the migration")
    func orphansAreRemoved() throws {
        let (pool, _) = try makeV3Database()
        try pool.write { db in
            try db.execute(sql: """
                INSERT INTO Step (id, name, recipeId, number) VALUES (90, 'ohne Rezept', NULL, 0);
                INSERT INTO Step (id, name, recipeId, superStepId, number) VALUES (91, 'mit Rezept', 7, 90, 0);
                INSERT INTO Ingredient (id, name, stepId, number) VALUES (190, 'ohne Schritt', NULL, 0), (191, 'ohne Rezept', 90, 0);
                """)
        }
        let appData = try BackAppData(pool)
        #expect(appData.allSteps.count == 6)
        #expect(appData.allSteps.first { $0.name == "mit Rezept" }?.superStepId == nil)
        #expect(Set(appData.allIngredients.map(\.name)) == ["Mehl", "Wasser", "Roggen"])
    }

    @Test("A stored quantity that isn't a number is removed, an ingredient without a type gets one")
    func invalidValues() throws {
        let (pool, _) = try makeV3Database()
        try pool.write { db in
            try db.execute(sql: "UPDATE Recipe SET times = 'NaN'; UPDATE Ingredient SET c = NULL")
        }
        let appData = try BackAppData(pool)
        #expect(try pool.read { try String.fetchAll($0, sql: "SELECT DISTINCT typeof(times) FROM Recipe") } == ["null"])
        #expect(appData.allIngredients.map(\.type) == [.other, .other, .other])
    }

    // MARK: Backup

    @Test("A database with integer keys is copied once before the migration")
    func backup() throws {
        let (pool, folder) = try makeV3Database()
        let backupURL = folder.appendingPathComponent(DatabaseSchema.backupFileName)
        // left over from an interrupted attempt
        try Data([1]).write(to: folder.appendingPathComponent(DatabaseSchema.unfinishedBackupFileName))

        let images = "hex(imageData) AS image"
        let before = try pool.read { try content($0, images: images) }

        try BackAppData.migrate(pool, backingUpIn: folder)

        let backup = try DatabaseQueue(path: backupURL.path)
        #expect(try backup.read { try content($0, images: images) } == before)
        #expect(try backup.read(BackAppData.migrator.appliedIdentifiers) == ["migration", "v2", "v3"])
        #expect(try pool.read(BackAppData.migrator.appliedIdentifiers).contains(DatabaseSchema.uuidMigration))
        #expect(!FileManager.default.fileExists(atPath: folder.appendingPathComponent(DatabaseSchema.unfinishedBackupFileName).path))

        // the migrated database doesn't replace it on the next launch
        let modified = try FileManager.default.attributesOfItem(atPath: backupURL.path)[.modificationDate] as? Date
        try BackAppData.migrate(pool, backingUpIn: folder)
        #expect(try FileManager.default.attributesOfItem(atPath: backupURL.path)[.modificationDate] as? Date == modified)
    }

    @Test("The migration runs even if the database can't be copied")
    func failingBackup() throws {
        let (pool, _) = try makeV3Database()
        let missingFolder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try BackAppData.migrate(pool, backingUpIn: missingFolder)
        #expect(try pool.read(BackAppData.migrator.appliedIdentifiers).contains(DatabaseSchema.uuidMigration))
    }

    @Test("If the migration fails, the database stays as it was and no copy takes up space")
    func failingMigration() throws {
        let (pool, folder) = try makeV3Database()
        let images = "hex(imageData) AS image"
        let before = try pool.read { try content($0, images: images) }
        // the migration can't create this table
        try pool.write { try $0.execute(sql: "CREATE TABLE new_Step (id)") }

        #expect(throws: DatabaseError.self) { try BackAppData.migrate(pool, backingUpIn: folder) }

        #expect(try pool.read { try content($0, images: images) } == before)
        #expect(!FileManager.default.fileExists(atPath: folder.appendingPathComponent(DatabaseSchema.backupFileName).path))
    }

    @Test("A new database isn't copied")
    func noBackupOfANewDatabase() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let pool = try DatabasePool(path: folder.appendingPathComponent("db.sqlite").path)
        try BackAppData.migrate(pool, backingUpIn: folder)
        try BackAppData.migrate(pool, backingUpIn: folder)
        #expect(!FileManager.default.fileExists(atPath: folder.appendingPathComponent(DatabaseSchema.backupFileName).path))
    }

    // MARK: iCloud sync

    /// The schema is fixed once it is released, so this checks now that sync can use it. Nothing is sent to iCloud.
    @Test("SQLiteData's SyncEngine accepts the tables")
    func syncEngineAcceptsTheSchema() throws {
        let (pool, _) = try makeV3Database()
        _ = try BackAppData(pool)
        _ = try SyncEngine(
            for: pool, tables: Recipe.self, RecipeImage.self, Step.self, Ingredient.self,
            containerIdentifier: "iCloud.test", startImmediately: false)
    }
}
