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
}
