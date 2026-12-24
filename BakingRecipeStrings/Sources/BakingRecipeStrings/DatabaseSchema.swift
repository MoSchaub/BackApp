// SPDX-FileCopyrightText: 2026 Moritz Schaub <moritz@pfaender.net>
//
// SPDX-License-Identifier: AGPL-3.0-or-later

/// Names and SQL of the database, which are not user-facing and not localized.
///
/// Migrations already ran on users' devices, so what they use here must never change.
public enum DatabaseSchema {

    // MARK: Files

    public static let backupFileName = "db-backup-v3.sqlite"
    /// the backup while it is written, so an interrupted one isn't taken for a complete one
    public static let unfinishedBackupFileName = "db-backup-v3-unfinished.sqlite"

    /// writes a compact copy of the database to the file in the argument
    public static let writeBackup = "VACUUM INTO ?"

    // MARK: Migrations

    /// the first migration, which every existing database has
    public static let firstMigration = "migration"
    /// not just "v4": a development build with another "v4" would skip this migration
    public static let uuidMigration = "v4-uuid"

    /// the column of `Recipe` that held the image before the migration to UUIDs
    public static let legacyImageColumn = "imageData"

    /// The migration from integer keys to UUIDs, in the order the parts run.
    ///
    /// The tables are created again because SQLite can't change the type of a primary key.
    /// iCloud sync needs some properties of the new tables:
    /// - Foreign keys name the column they reference.
    /// - `superStepId` has no foreign key, since tables that reference themselves can't be synced.
    ///   The trigger does its work.
    /// - `NOT NULL` columns replace NULL with a default, for records written by another version of the app.
    /// - Images have a table of their own, so changing a recipe doesn't upload its image again.
    public enum UUIDMigration {

        /// maps the old keys to the new ones, only for rows that are kept
        public static let createKeyMap = """
            CREATE TEMPORARY TABLE "keyMap" (
                "kind" TEXT NOT NULL,
                "oldId" INTEGER NOT NULL,
                "id" TEXT NOT NULL,
                PRIMARY KEY ("kind", "oldId")
            )
            """

        /// One query per table for its kind in the key map and the old ids of the rows to keep.
        /// Steps without a recipe and ingredients without a step were never shown and are left out.
        public static let rowsToKeep = [
            """
            SELECT 'recipe', "id" FROM "Recipe"
            """,
            """
            SELECT 'step', "Step"."id" FROM "Step"
            JOIN "Recipe" ON "Recipe"."id" = "Step"."recipeId"
            """,
            """
            SELECT 'ingredient', "Ingredient"."id" FROM "Ingredient"
            JOIN "Step" ON "Step"."id" = "Ingredient"."stepId"
            JOIN "Recipe" ON "Recipe"."id" = "Step"."recipeId"
            """
        ]

        public static let insertKey = """
            INSERT INTO "keyMap" ("kind", "oldId", "id") VALUES (?, ?, ?)
            """

        /// Creates the new tables and copies the rows. They are inserted in the order of their old ids,
        /// because records with the same number are shown in the order they were added.
        public static let rebuildTables = """
            CREATE TABLE "new_Recipe" (
                "id" TEXT PRIMARY KEY NOT NULL,
                "name" TEXT NOT NULL ON CONFLICT REPLACE DEFAULT '',
                "info" TEXT NOT NULL ON CONFLICT REPLACE DEFAULT '',
                "isFavorite" BOOLEAN NOT NULL ON CONFLICT REPLACE DEFAULT 0,
                "difficulty" INTEGER NOT NULL ON CONFLICT REPLACE DEFAULT 0,
                "inverted" BOOLEAN NOT NULL ON CONFLICT REPLACE DEFAULT 0,
                "times" REAL,
                "date" DATETIME NOT NULL ON CONFLICT REPLACE DEFAULT CURRENT_TIMESTAMP,
                "number" INTEGER NOT NULL ON CONFLICT REPLACE DEFAULT 0
            );
            CREATE TABLE "RecipeImage" (
                "recipeId" TEXT PRIMARY KEY NOT NULL REFERENCES "Recipe"("id") ON DELETE CASCADE,
                "imageData" BLOB
            );
            CREATE TABLE "new_Step" (
                "id" TEXT PRIMARY KEY NOT NULL,
                "name" TEXT NOT NULL ON CONFLICT REPLACE DEFAULT '',
                "duration" DOUBLE NOT NULL ON CONFLICT REPLACE DEFAULT 60,
                "temperature" DOUBLE,
                "notes" TEXT NOT NULL ON CONFLICT REPLACE DEFAULT '',
                "recipeId" TEXT NOT NULL REFERENCES "Recipe"("id") ON DELETE CASCADE,
                "superStepId" TEXT,
                "number" INTEGER NOT NULL ON CONFLICT REPLACE DEFAULT 0,
                "isKneadingStep" BOOLEAN NOT NULL ON CONFLICT REPLACE DEFAULT 0,
                "endTemp" DOUBLE
            );
            CREATE TABLE "new_Ingredient" (
                "id" TEXT PRIMARY KEY NOT NULL,
                "name" TEXT NOT NULL ON CONFLICT REPLACE DEFAULT '',
                "temperature" DOUBLE,
                "mass" DOUBLE NOT NULL ON CONFLICT REPLACE DEFAULT 0,
                "c" DOUBLE NOT NULL ON CONFLICT REPLACE DEFAULT 1,
                "stepId" TEXT NOT NULL REFERENCES "Step"("id") ON DELETE CASCADE,
                "number" INTEGER NOT NULL ON CONFLICT REPLACE DEFAULT 0
            );

            -- "times" can be the text 'NaN', stored by importing a file with an out of range quantity up to version 1.4
            INSERT INTO "new_Recipe" ("id", "name", "info", "isFavorite", "difficulty", "inverted", "times", "date", "number")
            SELECT "key"."id", "name", "info", "isFavorite", "difficulty", "inverted",
                CASE WHEN typeof("times") IN ('integer', 'real') THEN "times" END, "date", "number"
            FROM "Recipe" JOIN "keyMap" AS "key" ON "key"."kind" = 'recipe' AND "key"."oldId" = "Recipe"."id"
            ORDER BY "Recipe"."id";

            INSERT INTO "RecipeImage" ("recipeId", "imageData")
            SELECT "key"."id", "imageData"
            FROM "Recipe" JOIN "keyMap" AS "key" ON "key"."kind" = 'recipe' AND "key"."oldId" = "Recipe"."id"
            WHERE "imageData" IS NOT NULL;

            INSERT INTO "new_Step" ("id", "name", "duration", "temperature", "notes", "recipeId", "superStepId", "number", "isKneadingStep", "endTemp")
            SELECT "key"."id", "name", "duration", "temperature", "notes", "recipe"."id", "super"."id", "number", "isKneadingStep", "endTemp"
            FROM "Step" JOIN "keyMap" AS "key" ON "key"."kind" = 'step' AND "key"."oldId" = "Step"."id"
            JOIN "keyMap" AS "recipe" ON "recipe"."kind" = 'recipe' AND "recipe"."oldId" = "Step"."recipeId"
            LEFT JOIN "keyMap" AS "super" ON "super"."kind" = 'step' AND "super"."oldId" = "Step"."superStepId"
            ORDER BY "Step"."id";

            INSERT INTO "new_Ingredient" ("id", "name", "temperature", "mass", "c", "stepId", "number")
            SELECT "key"."id", "name", "temperature", "mass", "c", "step"."id", "number"
            FROM "Ingredient" JOIN "keyMap" AS "key" ON "key"."kind" = 'ingredient' AND "key"."oldId" = "Ingredient"."id"
            JOIN "keyMap" AS "step" ON "step"."kind" = 'step' AND "step"."oldId" = "Ingredient"."stepId"
            ORDER BY "Ingredient"."id";

            DROP TABLE "Ingredient";
            DROP TABLE "Step";
            DROP TABLE "Recipe";
            DROP TABLE "keyMap";
            ALTER TABLE "new_Recipe" RENAME TO "Recipe";
            ALTER TABLE "new_Step" RENAME TO "Step";
            ALTER TABLE "new_Ingredient" RENAME TO "Ingredient";

            CREATE INDEX "Step_recipeId" ON "Step"("recipeId");
            CREATE INDEX "Step_superStepId" ON "Step"("superStepId");
            CREATE INDEX "Ingredient_stepId" ON "Ingredient"("stepId");

            -- the substeps of a deleted step stay in the recipe as steps of their own
            CREATE TRIGGER "Step_keepSubsteps" AFTER DELETE ON "Step" BEGIN
                UPDATE "Step" SET "superStepId" = NULL WHERE "superStepId" = OLD."id";
            END;
            """
    }
}
