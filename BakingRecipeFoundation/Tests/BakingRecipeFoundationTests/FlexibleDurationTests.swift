// SPDX-FileCopyrightText: 2026 Moritz Schaub <moritz@pfaender.net>
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import Foundation
import GRDB
import Testing
import BakingRecipeStrings
@testable import BakingRecipeFoundation

@Suite("Flexible step duration")
struct FlexibleDurationTests {

    /// a step with a preferred duration of one hour
    func makeStep() -> Step {
        Step(name: "Stockgare", duration: 3600, recipeId: 1, number: 0)
    }

    @Test("A new step has a fixed duration")
    func fixedByDefault() {
        let step = makeStep()
        #expect(!step.isDurationFlexible)
        #expect(step.durationRange == nil)
        for kind in Step.DurationKind.allCases {
            #expect(step.duration(kind) == 3600)
        }
        #expect(step.formattedDurationRange == step.formattedDuration)
    }

    @Test("Turning it on starts both bounds at the duration, turning it off removes them")
    func toggling() {
        var step = makeStep()
        step.isDurationFlexible = true
        #expect(step.minDuration == 3600)
        #expect(step.maxDuration == 3600)
        #expect(step.durationRange == 3600...3600)
        // no actual range yet, so it is shown like a fixed duration
        #expect(step.formattedDurationRange == step.formattedDuration)

        step.isDurationFlexible = false
        #expect(step.minDuration == nil)
        #expect(step.maxDuration == nil)
    }

    @Test("Turning it on again keeps existing bounds")
    func togglingOnKeepsBounds() {
        var step = makeStep()
        step.setDuration(1800, .shortest)
        step.isDurationFlexible = true
        #expect(step.durationRange == 1800...3600)
    }

    @Test("Setting the shortest or longest duration makes the duration flexible")
    func settingABoundMakesFlexible() {
        var shorter = makeStep()
        shorter.setDuration(1800, .shortest)
        #expect(shorter.durationRange == 1800...3600)
        #expect(shorter.duration == 3600)

        var longer = makeStep()
        longer.setDuration(7200, .longest)
        #expect(longer.durationRange == 3600...7200)
        #expect(longer.duration == 3600)
    }

    @Test("A shortest duration above the preferred one moves the preferred and longest duration up")
    func shortestAbovePreferred() {
        var step = makeStep()
        step.setDuration(5400, .longest)
        step.setDuration(6000, .shortest)
        #expect(step.duration == 6000)
        #expect(step.durationRange == 6000...6000)
    }

    @Test("A longest duration below the preferred one moves the preferred and shortest duration down")
    func longestBelowPreferred() {
        var step = makeStep()
        step.setDuration(2400, .shortest)
        step.setDuration(1800, .longest)
        #expect(step.duration == 1800)
        #expect(step.durationRange == 1800...1800)
    }

    @Test("A preferred duration outside the range widens the range")
    func preferredOutsideRange() {
        var step = makeStep()
        step.setDuration(3000, .shortest)
        step.setDuration(4200, .longest)

        step.setDuration(1800, .preferred)
        #expect(step.durationRange == 1800...4200)

        step.setDuration(7200, .preferred)
        #expect(step.durationRange == 1800...7200)
        #expect(step.duration == 7200)
    }

    @Test("Changing a fixed duration keeps it fixed")
    func preferredOnFixedStep() {
        var step = makeStep()
        step.setDuration(600, .preferred)
        #expect(step.duration == 600)
        #expect(!step.isDurationFlexible)
    }

    @Test("The range always contains the duration, even if the stored bounds don't")
    func rangeContainsDuration() {
        var step = makeStep()
        // e.g. from an imported file
        step.minDuration = 5400
        step.maxDuration = 1800
        #expect(step.durationRange == 3600...3600)

        step.minDuration = 1800
        step.maxDuration = nil
        #expect(step.durationRange == 1800...3600)
        #expect(step.duration(.longest) == 3600)
    }

    @Test("A range is formatted from its bounds")
    func formattedRange() {
        var step = makeStep()
        step.setDuration(5400, .longest)
        #expect(step.formattedDurationRange == Strings.durationRange(60.formattedDuration, 90.formattedDuration))
        #expect(step.formattedDuration(.shortest) == 60.formattedDuration)
        #expect(step.formattedDuration(.longest) == 90.formattedDuration)
        // the preferred duration stays the plain duration
        #expect(step.formattedDuration == 60.formattedDuration)
    }

    @Test("Flexible durations survive a JSON round trip")
    func codableRoundTrip() throws {
        var step = makeStep()
        step.setDuration(1800, .shortest)
        step.setDuration(7200, .longest)
        let decoded = try JSONDecoder().decode(Step.self, from: JSONEncoder().encode(step))
        #expect(decoded == step)
    }

    @Test("Steps encoded before flexible durations existed decode with a fixed duration")
    func decodingOldStep() throws {
        let json = """
        {"name": "Mischen", "duration": 120, "notes": "", "isKneadingStep": false, "recipeId": 1, "number": 0}
        """
        let step = try JSONDecoder().decode(Step.self, from: Data(json.utf8))
        #expect(!step.isDurationFlexible)
    }

    @Test("Flexible durations are stored in the database")
    func databaseRoundTrip() throws {
        let dbQueue = try makeDatabase()
        let (flexible, fixed) = try dbQueue.write { db -> (Step, Step) in
            let recipe = try insertRecipe(db)
            let flexible = try insertStep(db, in: recipe, name: "flexible", duration: 3600) {
                $0.setDuration(1800, .shortest)
                $0.setDuration(7200, .longest)
            }
            let fixed = try insertStep(db, in: recipe, name: "fixed", duration: 600, number: 1)
            return (flexible, fixed)
        }

        try dbQueue.read { db in
            let fetchedFlexible = try #require(try Step.fetchOne(db, key: flexible.id))
            #expect(fetchedFlexible == flexible)
            #expect(fetchedFlexible.durationRange == 1800...7200)

            let fetchedFixed = try #require(try Step.fetchOne(db, key: fixed.id))
            #expect(!fetchedFixed.isDurationFlexible)
        }
    }

    @Test("Duplicating a recipe keeps flexible durations")
    func duplicating() throws {
        let dbQueue = try makeDatabase()
        let original = try dbQueue.write { db -> Recipe in
            let recipe = try insertRecipe(db, name: "Brot")
            try insertStep(db, in: recipe, name: "Stockgare", duration: 3600) {
                $0.setDuration(1800, .shortest)
                $0.setDuration(7200, .longest)
            }
            return recipe
        }

        original.duplicate(writer: dbQueue)

        let steps = try dbQueue.read { db in try Step.all().fetchAll(db) }
        let expected: [ClosedRange<TimeInterval>?] = [1800...7200, 1800...7200]
        #expect(steps.map(\.durationRange) == expected)
    }

    @Test("Extreme durations saved by older versions don't crash formatting or scheduling")
    func extremeDurations() {
        var step = Step(duration: 1e300, recipeId: 1, number: 0)
        step.minDuration = 60
        step.maxDuration = 1e300
        #expect(!step.formattedDurationRange.isEmpty)
        #expect(!step.formattedDuration(.longest).isEmpty)

        let node = ScheduleNode(stepId: 1, duration: step.duration, durationRange: step.durationRange)
        let schedule = ScheduleCalculator.schedule(for: [node], date: Date(timeIntervalSinceReferenceDate: 0), inverted: false, avoiding: [.night])
        #expect(schedule.entries.count == 1)
    }

    @Test("Turning the wheels one after the other only moves the preferred duration if the chosen value needs it")
    func editingInTwoTurns() {
        var step = Step(name: "Stockgare", duration: 135 * 60, recipeId: 1, number: 0)
        step.setDuration(180 * 60, .longest)
        let editor = DurationEditor()

        // from 3 h 00 min to 2 h 30 min: first the hours, then the minutes
        editor.set(120 * 60, .longest, of: &step)
        #expect(step.duration == 120 * 60)
        editor.set(150 * 60, .longest, of: &step)
        #expect(step.duration == 135 * 60)
        #expect(step.durationRange == 135 * 60...150 * 60)
    }

    @Test("Passing 0 minutes doesn't leave a duration of 0")
    func editingPastZero() {
        var step = makeStep()
        step.isDurationFlexible = true
        let editor = DurationEditor()

        editor.set(0, .longest, of: &step)
        #expect(step.duration == 60)
        #expect(step.durationRange == 60...60)

        // from 1 h to 45 min
        step = makeStep()
        step.isDurationFlexible = true
        editor.finish()
        editor.set(0, .preferred, of: &step)
        editor.set(2700, .preferred, of: &step)
        #expect(step.duration == 2700)
        #expect(step.durationRange == 2700...3600)
    }

    @Test("Editing another duration, or a change from elsewhere, starts from the current durations")
    func newEdit() {
        var step = makeStep()
        step.isDurationFlexible = true
        let editor = DurationEditor()

        editor.set(1800, .longest, of: &step)
        editor.set(1200, .shortest, of: &step)
        #expect(step.duration == 1800)
        #expect(step.durationRange == 1200...1800)

        step.duration = 1500
        editor.set(900, .shortest, of: &step)
        #expect(step.duration == 1500)
        #expect(step.durationRange == 900...1800)
    }

    @Test("The short range is a range only if the duration is flexible")
    func shortRange() {
        var step = makeStep()
        #expect(step.shortFormattedDurationRange == step.formattedDuration)
        step.setDuration(5400, .longest)
        #expect(step.shortFormattedDurationRange == Strings.durationRange(60.shortFormattedDuration, 90.shortFormattedDuration))
        #expect(90.shortFormattedDuration.count < 90.formattedDuration.count)
    }
}
