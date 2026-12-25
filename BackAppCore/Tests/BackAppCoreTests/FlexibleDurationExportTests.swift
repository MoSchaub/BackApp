// SPDX-FileCopyrightText: 2026 Moritz Schaub <moritz@pfaender.net>
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import Foundation
import Testing
@testable import BackAppCore
@testable import BakingRecipeFoundation

/// Exporting and importing steps with a flexible duration (issue #24).
///
/// Each test uses its own in-memory databases and `exportData(for:)` instead of the shared
/// export file, so it doesn't interfere with other suites.
@Suite("Flexible durations in recipe files")
struct FlexibleDurationExportTests {

    /// a database with one recipe and one step, configured by `configure`
    private func makeAppData(configure: (inout Step) -> Void) throws -> BackAppData {
        let appData = BackAppData.empty()
        var recipe = Recipe(name: "Brot", number: 0)
        appData.insert(&recipe)
        var step = Step(name: "Stockgare", duration: 3600, recipeId: try #require(recipe.id), number: 0)
        configure(&step)
        appData.insert(&step)
        return appData
    }

    /// the first step's JSON object in an exported file
    private func exportedStep(in data: Data) throws -> [String: Any] {
        let file = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        let recipe = try #require((file["recipes"] as? [[String: Any]])?.first)
        return try #require((recipe["steps"] as? [[String: Any]])?.first)
    }

    @Test("A flexible duration survives exporting and importing")
    func roundTrip() throws {
        let source = try makeAppData {
            $0.setDuration(1800, .shortest)
            $0.setDuration(7200, .longest)
        }
        let data = try source.exportData(for: source.allRecipes)

        let stepJSON = try exportedStep(in: data)
        #expect(stepJSON["minDuration"] as? Double == 1800)
        #expect(stepJSON["maxDuration"] as? Double == 7200)

        let target = BackAppData.empty()
        #expect(target.importData(data) == 1)
        let step = try #require(target.allSteps.first)
        #expect(step.duration == 3600)
        #expect(step.durationRange == 1800...7200)
    }

    @Test("A fixed duration is exported without bounds")
    func fixedDuration() throws {
        let source = try makeAppData { _ in }
        let data = try source.exportData(for: source.allRecipes)

        let stepJSON = try exportedStep(in: data)
        #expect(stepJSON["minDuration"] == nil)
        #expect(stepJSON["maxDuration"] == nil)

        let target = BackAppData.empty()
        target.importData(data)
        #expect(target.allSteps.first?.isDurationFlexible == false)
    }

    @Test("Files from older versions import with a fixed duration")
    func olderFile() throws {
        let data = Data("""
        {"recipes": [{"name": "Old Bread", "number": 0, "steps": [
            {"name": "Mix", "duration": 600, "number": 0}
        ]}]}
        """.utf8)

        let appData = BackAppData.empty()
        #expect(appData.importData(data) == 1)
        let step = try #require(appData.allSteps.first)
        #expect(step.duration == 600)
        #expect(!step.isDurationFlexible)
    }

    @Test("Bounds that aren't positive are ignored")
    func invalidBounds() throws {
        let data = Data("""
        {"recipes": [{"name": "Broken Bread", "number": 0, "steps": [
            {"name": "Mix", "duration": 600, "number": 0, "minDuration": -60, "maxDuration": 0}
        ]}]}
        """.utf8)

        let appData = BackAppData.empty()
        appData.importData(data)
        #expect(appData.allSteps.first?.isDurationFlexible == false)
    }

    @Test("Bounds far out of range are ignored")
    func extremeBounds() throws {
        let data = Data("""
        {"recipes": [{"name": "Endless Bread", "number": 0, "steps": [
            {"name": "Mix", "duration": 600, "number": 0, "minDuration": 300, "maxDuration": 1e300}
        ]}]}
        """.utf8)

        let appData = BackAppData.empty()
        #expect(appData.importData(data) == 1)
        let step = try #require(appData.allSteps.first)
        #expect(step.durationRange == 300...600)
    }
}
