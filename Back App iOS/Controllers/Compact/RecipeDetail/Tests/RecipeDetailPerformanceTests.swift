// SPDX-FileCopyrightText: 2026 Moritz Schaub <moritz@pfaender.net>
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import Foundation
import Testing
import UIKit
import Combine
import GRDB
@testable import Back_App
@preconcurrency @testable import BackAppCore
import BakingRecipeFoundation
import BakingRecipeStrings

/// Opening a big recipe with a photo: the photo is decoded in the background and cached,
/// and an on-demand measurement of the phases.
@MainActor
@Suite(.serialized)
struct RecipeDetailPerformanceTests {

    /// waits until the image cell shows a photo, the caller checks again;
    /// sleeping lets the main queue run the work that sets the decoded photo
    private func waitForPhoto(in cell: ImageCell) async throws {
        let deadline = Date().addingTimeInterval(3)
        while cell.photoView.image == nil, Date() < deadline {
            try await Task.sleep(nanoseconds: 50_000_000)
        }
    }

    @Test func photoIsDecodedInTheBackgroundAndCached() async throws {
        let photo = try Self.examplePhoto()
        ImageCell.removeCachedImages()

        let cell = ImageCell(reuseIdentifier: Strings.imageCell, data: photo)
        // the cell is created without decoding the 12 megapixel photo
        #expect(cell.photoView.image == nil)
        try await waitForPhoto(in: cell)
        // downsampled to 2048 pixels, not the placeholder
        #expect(cell.photoView.image?.size.width == 2048)

        // the next cell for the same photo, e.g. after opening the recipe again, shows it right away
        let secondCell = ImageCell(reuseIdentifier: Strings.imageCell, data: photo)
        #expect(secondCell.photoView.image === cell.photoView.image)
    }

    @Test func photoFillsTheImageCell() async throws {
        let photo = try Self.examplePhoto()
        ImageCell.removeCachedImages()
        let cell = ImageCell(reuseIdentifier: Strings.imageCell, data: photo)
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 402, height: 874))
        cell.frame = CGRect(x: 0, y: 0, width: 402, height: 250)
        window.addSubview(cell)
        window.makeKeyAndVisible()
        // laid out before the photo arrives, like a recipe opened for the first time
        cell.layoutIfNeeded()
        #expect(cell.photoView.image == nil)

        try await waitForPhoto(in: cell)

        // the photo that arrives later shows without another layout pass
        #expect(cell.photoView.image != nil)
        #expect(cell.photoView.frame.width >= 400 && cell.photoView.frame.height >= 249)
        #expect(!cell.photoView.isHidden && cell.photoView.superview === cell.contentView)
    }

    /// the camera photo of the bundled example "Simple cut rolls", 4032 × 3024
    static func examplePhoto() throws -> Data {
        let url = try #require(BackAppData.bundledExampleRecipeURLs(for: "en").first { $0.lastPathComponent.hasPrefix("1") })
        let object = try JSONSerialization.jsonObject(with: Data(contentsOf: url))
        let recipes = (object as? [String: Any])?["recipes"] as? [[String: Any]]
        let imageString = try #require(recipes?.first?["imageData"] as? String)
        return try #require(Data(base64Encoded: imageString))
    }

    /// a recipe with 12 steps of 6 ingredients each, every third step with 2 substeps, and notes
    static func insertBigRecipe(into appData: BackAppData, imageData: Data?) throws -> Int64 {
        var recipe = Recipe(name: "Big recipe", number: 0)
        recipe.imageData = imageData
        recipe.info = String(repeating: "A long description of the bread. ", count: 20)
        appData.insert(&recipe)
        let recipeId = try #require(recipe.id)
        for stepNumber in 0..<12 {
            var step = Step(name: "Step \(stepNumber)", duration: 1800, temperature: 24,
                            notes: "Mix well and let it rest", recipeId: recipeId, number: stepNumber)
            appData.insert(&step)
            let stepId = try #require(step.id)
            for number in 0..<6 {
                var ingredient = Ingredient(stepId: stepId, name: "Ingredient \(number)", amount: 100,
                                            type: number == 0 ? .flour : .bulkLiquid, number: number)
                appData.insert(&ingredient)
            }
            if stepNumber % 3 == 0 {
                for number in 0..<2 {
                    var substep = Step(name: "Substep \(stepNumber).\(number)", duration: 600, recipeId: recipeId, number: number)
                    substep.superStepId = stepId
                    appData.insert(&substep)
                    let substepId = try #require(substep.id)
                    var ingredient = Ingredient(stepId: substepId, name: "Starter", amount: 50, type: .ta200, number: 0)
                    appData.insert(&ingredient)
                }
            }
        }
        return recipeId
    }

    /// median duration of `block` in milliseconds, after one warm-up run
    static func measure(_ runs: Int = 7, _ block: () throws -> Void) rethrows -> Double {
        try block()
        var durations = [Double]()
        for _ in 0..<runs {
            let start = CFAbsoluteTimeGetCurrent()
            try block()
            durations.append((CFAbsoluteTimeGetCurrent() - start) * 1000)
        }
        return durations.sorted()[runs / 2]
    }

    /// the first content of the recipe's detail screen, it is read in the background
    static func detailItem(of recipeId: Int64, in appData: BackAppData) async throws -> BackAppData.RecipeDetailItem {
        for try await item in appData.recipeInfoPublisher(for: recipeId).values {
            return try #require(item)
        }
        throw CancellationError()
    }

    @Test func stepRowsAreReadWithTheRecipe() async throws {
        let appData = try BackAppData(DatabaseQueue())
        let recipeId = try Self.insertBigRecipe(into: appData, imageData: nil)

        let item = try await Self.detailItem(of: recipeId, in: appData)
        let stepItem = try #require(item.stepItems.first { $0.step.name == "Step 0" })
        let rows = try #require(stepItem.rows)

        // what the rows showed when they read the database themselves
        let temperature = try stepItem.step.bulkLiquidTemperature(roomTemp: Standarts.roomTemp, kneadingHeating: Standarts.activeKneadingHeating,
                                                                  databaseReader: appData.databaseReader)
        let temperatureText = Measurement(value: temperature, unit: UnitTemperature.celsius).formatted
        #expect(rows.ingredients.map(\.name) == (0..<6).map { "Ingredient \($0)" })
        // only bulk liquids show the water temperature, the first ingredient is flour
        #expect(rows.ingredients.map(\.tempText) == [nil] + Array(repeating: temperatureText, count: 5))
        #expect(rows.ingredients.allSatisfy { $0.amountText == Ingredient.scaledFormattedAmount(100, with: 1) })

        let substeps = stepItem.step.sortedSubsteps(reader: appData.databaseReader)
        #expect(rows.substeps.map(\.name) == substeps.map(\.formattedName))
        #expect(rows.substeps.map(\.tempText) == substeps.map { $0.formattedEndTemp(roomTemp: Standarts.roomTemp) })
        #expect(rows.substeps.map(\.amountText) == substeps.map { $0.totalFormattedMass(reader: appData.databaseReader) })
        #expect(rows.hasOddIngredientCount == false)
    }

    /// Prints how long the phases take, how long opening blocks the main thread and when the steps can be seen.
    /// Run it with `TEST_RUNNER_MEASURE_RECIPE_DETAIL=1 xcodebuild test …`. Not part of the normal runs:
    /// it uses the shared database, which the recipe screen reads from and other tests reset.
    @Test(.enabled(if: ProcessInfo.processInfo.environment["MEASURE_RECIPE_DETAIL"] != nil))
    func openingABigRecipeWithAPhoto() async throws {
        let appData = BackAppData.shared
        let photo = try Self.examplePhoto()
        let recipeId = try Self.insertBigRecipe(into: appData, imageData: photo)
        defer { appData.delete(appData.record(with: recipeId, of: Recipe.self)!) }

        // the read the observation runs in the background
        var readItem: BackAppData.RecipeDetailItem?
        let info = try Self.measure {
            readItem = try appData.databaseReader.read { db in try appData.recipeInfo(recipeId: recipeId, db: db) }
        }
        let detailItem = try #require(readItem)

        let image = Self.measure {
            ImageCell.removeCachedImages()
            _ = ImageCell(reuseIdentifier: Strings.imageCell, data: photo)
        }

        let stepRowsBuilt = try Self.measure {
            for stepItem in detailItem.stepItems {
                _ = stepItem.step.vstack(rows: try #require(stepItem.rows))
            }
        }

        let steps = try Self.measure {
            for stepItem in detailItem.stepItems {
                let cell = StepCell(vstack: stepItem.step.vstack(rows: try #require(stepItem.rows)), reuseIdentifier: Strings.stepCell, editMode: false)
                cell.frame = CGRect(x: 0, y: 0, width: 400, height: 300)
                cell.layoutIfNeeded()
            }
        }

        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 402, height: 874))
        window.makeKeyAndVisible()
        var blocked = [Double](), shown = [Double]()
        for _ in 0..<7 {
            // like opening the recipe for the first time
            ImageCell.removeCachedImages()
            let start = CFAbsoluteTimeGetCurrent()
            let detail = RecipeDetailViewController(recipeId: recipeId,
                                                    editVC: EditRecipeViewController(recipeId: recipeId, appData: appData),
                                                    recipeName: detailItem.recipe.formattedName)
            window.rootViewController = UINavigationController(rootViewController: detail)
            window.layoutIfNeeded()
            blocked.append((CFAbsoluteTimeGetCurrent() - start) * 1000)
            while detail.tableView.numberOfSections < 2 {
                try await Task.sleep(nanoseconds: 1_000_000)
            }
            window.layoutIfNeeded()
            shown.append((CFAbsoluteTimeGetCurrent() - start) * 1000)
        }

        print(String(format: "PERF database %.1f ms | image cell %.1f ms | %d step cells %.1f ms (rows built %.1f ms) | screen: main thread blocked %.1f ms, steps shown after %.1f ms",
                     info, image, detailItem.stepItems.count, steps, stepRowsBuilt, blocked.sorted()[3], shown.sorted()[3]))
    }
}
