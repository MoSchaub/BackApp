// SPDX-FileCopyrightText: 2026 Moritz Schaub <moritz@pfaender.net>
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import Foundation
import Testing
@testable import BackAppCore
@testable import BakingRecipeFoundation

/// Storing the times to avoid in `UserDefaults`, and schedules that avoid them (issue #24).
/// Serialized, and every test puts back the stored settings, because `UserDefaults.standard` is shared.
@Suite("Stored times to avoid", .serialized)
struct AvoidedTimeWindowsTests {

    private let key = UserDefaultsWrapper<Data>.Key.avoidedTimeWindows.rawValue
    private let adjustsKey = UserDefaultsWrapper<Bool>.Key.adjustsFlexibleSteps.rawValue

    /// runs `body` and then restores whatever was stored before
    private func withStoredData(_ body: () throws -> Void) rethrows {
        let previous = UserDefaults.standard.object(forKey: key)
        let previousAdjusts = UserDefaults.standard.object(forKey: adjustsKey)
        defer {
            UserDefaults.standard.set(previous, forKey: key)
            UserDefaults.standard.set(previousAdjusts, forKey: adjustsKey)
        }
        try body()
    }

    @Test("Times to avoid are stored and read back")
    func roundTrip() {
        withStoredData {
            let windows = [TimeWindow.night, TimeWindow(startMinute: 12 * 60, endMinute: 13 * 60)]
            Standarts.avoidedTimeWindows = windows
            #expect(Standarts.avoidedTimeWindows == windows)

            Standarts.avoidedTimeWindows = []
            #expect(Standarts.avoidedTimeWindows.isEmpty)
        }
    }

    @Test("Without stored data there are no times to avoid")
    func nothingStored() {
        withStoredData {
            UserDefaults.standard.removeObject(forKey: key)
            #expect(Standarts.avoidedTimeWindows.isEmpty)
        }
    }

    @Test("Data that can't be read counts as no times to avoid")
    func unreadableData() {
        withStoredData {
            UserDefaults.standard.set(Data("not json".utf8), forKey: key)
            #expect(Standarts.avoidedTimeWindows.isEmpty)
        }
    }

    // MARK: Schedules

    /// a recipe starting today at 18:00 local time, with a flexible 3 h step (2 h to 5 h) and a fixed 1 h step
    private func insertFlexibleRecipe(into appData: BackAppData) throws -> (recipeId: Int64, flexibleStep: Step) {
        let start = try #require(Calendar.current.date(bySettingHour: 18, minute: 0, second: 0, of: Date()))
        var recipe = Recipe(name: "Brot", number: 0)
        recipe.date = start
        appData.insert(&recipe)
        let recipeId = try #require(recipe.id)

        var flexible = Step(name: "Stockgare", duration: 3 * 3600, recipeId: recipeId, number: 0)
        flexible.setDuration(2 * 3600, .shortest)
        flexible.setDuration(5 * 3600, .longest)
        appData.insert(&flexible)
        var baking = Step(name: "Backen", duration: 3600, recipeId: recipeId, number: 1)
        appData.insert(&baking)
        return (recipeId, flexible)
    }

    @Test("Schedules change flexible durations to avoid the stored times")
    func scheduleAvoidsTimes() throws {
        try withStoredData {
            let appData = BackAppData.empty()
            let (recipeId, flexible) = try insertFlexibleRecipe(into: appData)
            let stepId = try #require(flexible.id)

            Standarts.avoidedTimeWindows = [.night]
            Standarts.adjustsFlexibleSteps = true
            // preferred: done at 22:00, in the night; 5 minutes shorter it is done at 21:55
            let schedule = try #require(appData.schedule(for: recipeId))
            #expect(schedule.entries[stepId]?.duration == TimeInterval(3 * 3600 - 300))
            #expect(schedule.avoidedTimeConflicts == 0)
        }
    }

    @Test("Turning adjusting off keeps the preferred durations")
    func adjustingOff() throws {
        try withStoredData {
            let appData = BackAppData.empty()
            let (recipeId, flexible) = try insertFlexibleRecipe(into: appData)
            let stepId = try #require(flexible.id)

            Standarts.avoidedTimeWindows = [.night]
            Standarts.adjustsFlexibleSteps = false
            #expect(appData.scheduleAvoidedTimeWindows.isEmpty)
            let schedule = try #require(appData.schedule(for: recipeId))
            #expect(schedule.entries[stepId]?.duration == TimeInterval(3 * 3600))
            #expect(schedule.entries[stepId]?.isAdjusted == false)
        }
    }

    @Test("The cached schedule is recalculated when a step changes")
    func cacheFollowsChanges() throws {
        try withStoredData {
            let appData = BackAppData.empty()
            let (recipeId, flexible) = try insertFlexibleRecipe(into: appData)
            let stepId = try #require(flexible.id)
            Standarts.avoidedTimeWindows = []

            let before = try #require(appData.schedule(for: recipeId))
            #expect(before.entries[stepId]?.duration == TimeInterval(3 * 3600))

            var changed = try #require(appData.record(with: stepId, of: Step.self))
            changed.setDuration(4 * 3600, .preferred)
            appData.update(changed)

            let after = try #require(appData.schedule(for: recipeId))
            #expect(after.entries[stepId]?.duration == TimeInterval(4 * 3600))
        }
    }

    @Test("The cached schedule is recalculated when the times to avoid change")
    func cacheFollowsTimes() throws {
        try withStoredData {
            let appData = BackAppData.empty()
            let (recipeId, flexible) = try insertFlexibleRecipe(into: appData)
            let stepId = try #require(flexible.id)
            Standarts.adjustsFlexibleSteps = true

            Standarts.avoidedTimeWindows = []
            #expect(appData.schedule(for: recipeId)?.entries[stepId]?.isAdjusted == false)
            Standarts.avoidedTimeWindows = [.night]
            #expect(appData.schedule(for: recipeId)?.entries[stepId]?.isAdjusted == true)
        }
    }

    @Test("A recipe that doesn't exist has no schedule")
    func missingRecipe() {
        let appData = BackAppData.empty()
        #expect(appData.schedule(for: 1) == nil)
        #expect(appData.scheduledSteps(for: 1).isEmpty)
    }

    @Test("Steps and the shared text follow the order in which the adjusted steps start")
    func orderOfAdjustedSteps() throws {
        try withStoredData {
            let appData = BackAppData.empty()
            var recipe = Recipe(name: "Brot", number: 0)
            recipe.date = try #require(Calendar.current.date(from: DateComponents(year: 2026, month: 11, day: 29, hour: 12)))
            recipe.inverted = true
            appData.insert(&recipe)
            let recipeId = try #require(recipe.id)
            var dough = Step(name: "Hauptteig", duration: 3600, recipeId: recipeId, number: 0)
            appData.insert(&dough)
            var fixed = Step(name: "Poolish", duration: 2 * 3600, recipeId: recipeId, number: 1)
            fixed.superStepId = dough.id
            appData.insert(&fixed)
            var flexible = Step(name: "Sauerteig", duration: 3 * 3600, recipeId: recipeId, number: 2)
            flexible.superStepId = dough.id
            flexible.setDuration(3600, .shortest)
            appData.insert(&flexible)

            /// the names of the steps in the order the shared text describes them, each with its start
            func namesInText() -> [String] {
                let lines = appData.text(for: recipeId, roomTemp: 20, scaleFactor: 1, kneadingHeating: 0).components(separatedBy: "\n")
                return lines.dropFirst().compactMap { line in
                    ["Hauptteig", "Poolish", "Sauerteig"].first { line.hasPrefix($0) }
                }
            }

            // the sourdough starts at 8:00, the poolish at 9:00
            Standarts.adjustsFlexibleSteps = true
            Standarts.avoidedTimeWindows = []
            #expect(appData.scheduledSteps(for: recipeId).map(\.name) == ["Sauerteig", "Poolish", "Hauptteig"])
            #expect(namesInText() == ["Sauerteig", "Poolish", "Hauptteig"])

            // to avoid 7:30 to 9:30, the sourdough starts at 9:30, after the poolish
            Standarts.avoidedTimeWindows = [TimeWindow(startMinute: 7 * 60 + 30, endMinute: 9 * 60 + 30)]
            #expect(appData.scheduledSteps(for: recipeId).map(\.name) == ["Poolish", "Sauerteig", "Hauptteig"])
            #expect(namesInText() == ["Poolish", "Sauerteig", "Hauptteig"])
        }
    }
}
