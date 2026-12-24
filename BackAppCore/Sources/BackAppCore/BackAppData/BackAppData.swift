// SPDX-FileCopyrightText: 2024 Moritz Schaub <moritz@pfaender.net>
//
// SPDX-License-Identifier: AGPL-3.0-or-later
//
//  BackAppData.swift
//  
//
//  Created by Moritz Schaub on 21.12.20.
//

import GRDB
import Foundation
import BakingRecipeFoundation
import BakingRecipeStrings
import SwiftUI

public extension Database.ColumnType {
    static let real = Database.ColumnType.init(rawValue: "REAL")
}

// Sendable: the only stored property is `dbWriter`, and the `DatabaseWriter`
// protocol requires Sendable in GRDB 7 (connections manage their own
// synchronization). This allows the `@Sendable` closures of
// `ValueObservation.tracking` (see BackAppData+Recipe) to capture `self`.
public struct BackAppData: Sendable {
    
    
    /// Creates an `BackAppData`, and make sure the database schema is ready.
    init(_ dbWriter: DatabaseWriter) throws {
        self.dbWriter = dbWriter
        try Self.migrator.migrate(dbWriter)
    }
    
    /// Provides access to the database.
    ///
    /// Application can use a `DatabasePool`, while SwiftUI previews and tests
    /// can use a fast in-memory `DatabaseQueue`.
    ///
    /// See https://github.com/groue/GRDB.swift/blob/master/README.md#database-connections
    public let dbWriter: DatabaseWriter
    
    /// The DatabaseMigrator that defines the database schema.
    ///
    /// See https://github.com/groue/GRDB.swift/blob/master/Documentation/Migrations.md
    static var migrator: DatabaseMigrator {
        var migrator = DatabaseMigrator()
        
        ///define the schema
        migrator.registerMigration(DatabaseSchema.firstMigration) { db in
            try db.create(table: "Recipe") { t in
                t.autoIncrementedPrimaryKey(Recipe.Columns.id.name)
                t.column(Recipe.Columns.name.name, .text).notNull().defaults(to: "")
                t.column(Recipe.Columns.info.name, .text).notNull().defaults(to: "")
                t.column(Recipe.Columns.isFavorite.name, .boolean).notNull().defaults(to: false)
                t.column(Recipe.Columns.difficulty.name, .integer ).notNull().defaults(to: 0)
                t.column(Recipe.Columns.inverted.name, .boolean).notNull().defaults(to: false)
                t.column(Recipe.Columns.times.name, .real)
                t.column(Recipe.Columns.date.name, .datetime).notNull().defaults(to: Date())
                t.column(DatabaseSchema.legacyImageColumn, .blob)
                t.column(Recipe.Columns.number.name, .integer).notNull()
            }
            
            try db.create(table: "Step") { t in
                t.autoIncrementedPrimaryKey(Step.Columns.id.name)
                t.column(Step.Columns.name.name, .text).notNull().defaults(to: "")
                t.column(Step.Columns.duration.name, .double).notNull().defaults(to: 60)
                t.column(Step.Columns.temperature.name, .double)
                t.column(Step.Columns.notes.name, .text).notNull().defaults(to: "")
                t.column(Step.Columns.recipeId.name, .integer).references("Recipe", onDelete: .cascade)
                t.column(Step.Columns.superStepId.name, .integer).references("Step")
                t.column(Step.Columns.number.name, .integer).notNull()
            }
            
            try db.create(table: "Ingredient") { t in
                t.autoIncrementedPrimaryKey(Ingredient.Columns.id.name)
                t.column(Ingredient.Columns.name.name, .text).notNull().defaults(to: "")
                t.column(Ingredient.Columns.temperature.name, .double)
                t.column(Ingredient.Columns.mass.name, .double).notNull().defaults(to: 0)
                t.column(Ingredient.Columns.c.name, .double)
                t.column(Ingredient.Columns.stepId.name, .integer).references("Step", onDelete: .cascade)
                t.column(Ingredient.Columns.number.name, .integer).notNull()
            }
        }

        // second Migration
        migrator.registerMigration("v2") { db in
            try db.alter(table: "Step") { t in
                t.add(column: Step.Columns.isKneadingStep.name, .boolean).notNull().defaults(to: false)
            }
        }

        //third Migration
        migrator.registerMigration("v3") { db in
            try db.alter(table: "Step", body: { alteration in
                alteration.add(column: Step.Columns.endTemp.name, .double)
            })
        }

        // UUIDs as keys, so that devices can create records independently, and a table for the images
        migrator.registerMigration(DatabaseSchema.uuidMigration) { db in
            try Self.migrateToUUIDs(db)
        }

        return migrator
    }

    /// see `DatabaseSchema.UUIDMigration`; the migrator checks the foreign keys afterwards
    private static func migrateToUUIDs(_ db: Database) throws {
        typealias SQL = DatabaseSchema.UUIDMigration

        try db.execute(sql: SQL.createKeyMap)
        let insertKey = try db.makeStatement(sql: SQL.insertKey)
        for query in SQL.rowsToKeep {
            for row in try Row.fetchAll(db, sql: query) {
                try insertKey.execute(arguments: [row[0] as String, row[1] as Int64, RecordID()])
            }
        }
        try db.execute(sql: SQL.rebuildTables)
    }

    /// Migrates the database of the app. One with integer keys is copied to `folderURL` first, since the
    /// migration to UUIDs can't be undone.
    static func migrate(_ dbWriter: DatabaseWriter, backingUpIn folderURL: URL) throws {
        if let backupURL = backUpBeforeUUIDMigration(dbWriter, in: folderURL) {
            do {
                return try migrator.migrate(dbWriter)
            } catch {
                // The device may be full, so try again without the copy: the app can't start without the migration.
                // The copy isn't needed, a failed migration leaves the database as it was.
                print(error.localizedDescription)
                try? FileManager().removeItem(at: backupURL)
            }
        }
        try migrator.migrate(dbWriter)
    }

    /// - Returns: the copy if this call made one
    private static func backUpBeforeUUIDMigration(_ dbWriter: DatabaseWriter, in folderURL: URL) -> URL? {
        let fileManager = FileManager()
        let backupURL = folderURL.appendingPathComponent(DatabaseSchema.backupFileName)
        let unfinishedURL = folderURL.appendingPathComponent(DatabaseSchema.unfinishedBackupFileName)
        // left over if the app was terminated or the device was full while copying
        try? fileManager.removeItem(at: unfinishedURL)
        do {
            let applied = try dbWriter.read(migrator.appliedIdentifiers)
            guard applied.contains(DatabaseSchema.firstMigration), !applied.contains(DatabaseSchema.uuidMigration),
                  !fileManager.fileExists(atPath: backupURL.path) else { return nil }

            try dbWriter.writeWithoutTransaction { db in
                try db.execute(sql: DatabaseSchema.writeBackup, arguments: [unfinishedURL.path])
            }
            try fileManager.moveItem(at: unfinishedURL, to: backupURL)
            return backupURL
        } catch {
            print(error.localizedDescription)
            try? fileManager.removeItem(at: unfinishedURL)
            return nil
        }
    }
}

//TODO: Testing funcs

// MARK: - Database Access: Writes
public extension BackAppData {

    /// Saves (inserts or updates) a record.
    /// - Parameter completion: called synchronously on the caller's thread before the method returns
    /// - Returns: whether the record is in the database now; false e.g. for a step of a deleted recipe
    /// - Note: saving a recipe posts `.recipesChanged` on the main queue (synchronously when called on main)
    @discardableResult
    func insert<T:BakingRecipeRecord>(_ record: inout T, completion: ((Error?) -> Void)? = nil) -> Bool {
        do {
            try dbWriter.write { db in
                try record.save(db)
            }
            if let completion = completion {
                completion(nil)
            }
        } catch {
            print(error.localizedDescription)
            if let completion = completion {
                completion(error)
            }
            return false
        }
        
        if record is Recipe {
            BackAppData.postOnMain(.recipesChanged)
        }
        return true
    }
    
    /// updates a record
    /// - Parameter completion: called synchronously on the caller's thread before the method returns
    func update<T:BakingRecipeRecord>(_ record: T, completion: ((Error?) -> Void)? = nil) {
        do {
            try dbWriter.write { db in
                try record.update(db)
            }
            if let completion = completion {
                completion(nil)
            }
        } catch {
            print(error.localizedDescription)
            if let completion = completion {
                completion(error)
            }
        }
    }
    
    /// delete the specified record and returns wether the deletion was succesfull
    /// - Note: deleting a recipe posts `.homeShouldPopSplitVC` on the main queue after the transaction
    ///   (synchronously when called on main), never inside it: observers may read the database.
    func delete<T:BakingRecipeRecord>(_ record: T) {
        do {
            _ = try dbWriter.write { db in
                try record.delete(db)
            }
        } catch {
            print(error.localizedDescription)
            return
        }

        if let recipe = record as? Recipe {
            // dismiss splitVC if it shows the deleted recipe of this database
            BackAppData.postOnMain(.homeShouldPopSplitVC, object: database,
                                   userInfo: [DeletedRecipeUserInfoKey.id: recipe.id])
        }
    }

    internal func updateChanges<T:BakingRecipeRecord>(for record: inout T, modify: @escaping (inout T) -> Void) {
        do {
            try dbWriter.write { db in
                _ = try record.updateChanges(db, modify: modify)
            }
        } catch {
            print(error.localizedDescription)
        }
    }

    func toggleFavorite(for recipe: inout Recipe) {
        updateChanges(for: &recipe) {
            $0.isFavorite.toggle()
        }
    }
    
    internal func deleteAll<T:BakingRecipeRecord>(of type: T.Type) throws {
        _ = try dbWriter.write { db in
            try T.deleteAll(db)
        }
    }
    
    /// move Records (change their number) so their sorted order changes
    ///
    /// The new numbers are written synchronously in one transaction (a few UPDATEs), so the next move
    /// already sees this order and observations never see a half-renumbered list.
    internal func moveRecord<T: BakingRecipeRecord>(in array: [T] ,from source: Int, to destination: Int) {
        var recordIds = array.map { $0.id }
        guard recordIds.indices.contains(source), recordIds.indices.contains(destination) else { return }

        let removedRecord = recordIds.remove(at: source)
        recordIds.insert(removedRecord, at: destination)

        do {
            try dbWriter.write { db in
                var number = 0
                for id in recordIds {
                    // a record that was deleted in the meantime updates no row and gets no number
                    let changedRows = try T.filter(key: id).updateAll(db, Column("number").set(to: number))
                    if changedRows > 0 {
                        number += 1
                    }
                }
            }
        } catch {
            print(error.localizedDescription)
        }
    }

    /// record binding that is synced wtih the database
    func recordBinding<T: BakingRecipeRecord>(for record: T) throws -> Binding<T> {
        // the record as last read, still returned after it was deleted while a screen shows it
        var lastKnown = record
        return Binding {
            if let current = self.record(with: record.id, of: T.self) {
                lastKnown = current
            }
            return lastKnown
        } set: {
            // a deleted record isn't saved: update fails and only logs the error
            self.update($0)
        }
    }
}


// MARK: - Database Access: Reads

public extension BackAppData {
    /// Provides a read-only access to the database
    var databaseReader: DatabaseReader {
        dbWriter
    }
    
    /// fetch a record from a database
    func record<T:BakingRecipeRecord>(with id: RecordID, of type: T.Type = T.self) -> T? {
        return try? databaseReader.read { db in
            return try? T.all().filter(key: ["id":id]).fetchOne(db)
        }
    }
    
    /// all Records of a specified type in the database
    func allRecords<T:BakingRecipeRecord>(of type: T.Type = T.self) -> [T] {
        (try? databaseReader.read { try? T.fetchAll($0)}) ?? []
    }
}
