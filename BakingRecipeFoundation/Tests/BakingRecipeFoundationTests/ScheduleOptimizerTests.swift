// SPDX-FileCopyrightText: 2026 Moritz Schaub <moritz@pfaender.net>
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import Foundation
import GRDB
import Testing
@testable import BakingRecipeFoundation

/// Choosing flexible durations so that no step starts, and the recipe isn't done, in a time to avoid.
/// All times are in UTC; the window is the night from 22:00 to 07:00.
@Suite("Avoiding times in schedules")
struct ScheduleOptimizerTests {

    let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }()

    let night = [TimeWindow.night]

    let hour: TimeInterval = 3600
    let minute: TimeInterval = 60

    /// 29 November 2026 at the given time of day in UTC
    func date(_ hour: Int, _ minute: Int = 0) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: 11, day: 29, hour: hour, minute: minute))!
    }

    func schedule(_ steps: [ScheduleNode], at date: Date, inverted: Bool = false, avoiding windows: [TimeWindow]? = nil) -> Schedule {
        ScheduleCalculator.schedule(for: steps, date: date, inverted: inverted, avoiding: windows ?? night, calendar: calendar)
    }

    @Test("Without times to avoid, the preferred durations are used")
    func noWindows() {
        let steps = [ScheduleNode(stepId: 1, duration: 3 * hour, durationRange: 2 * hour...5 * hour), ScheduleNode(stepId: 2, duration: hour)]
        let result = schedule(steps, at: date(18), avoiding: [])
        #expect(result.entries[1]?.duration == 3 * hour)
        #expect(result.endDate == date(22))
        #expect(result.avoidedTimeConflicts == 0)
        #expect(result.entries.values.allSatisfy { !$0.isAdjusted })
    }

    @Test("Fixed durations are kept, and conflicts are marked")
    func fixedDurationsAreMarked() {
        let steps = [ScheduleNode(stepId: 1, duration: 3 * hour), ScheduleNode(stepId: 2, duration: 2 * hour)]
        let result = schedule(steps, at: date(18))

        // step 2 starts at 21:00, the recipe is done at 23:00
        #expect(result.endDate == date(23))
        #expect(result.entries[2]?.isInAvoidedTime == false)
        #expect(result.endIsInAvoidedTime)
        #expect(result.avoidedTimeConflicts == 1)
    }

    @Test("A step is shortened as little as needed")
    func shortening() {
        // preferred: step 2 from 21:00, done at 22:00, which is already in the window
        let steps = [ScheduleNode(stepId: 1, duration: 3 * hour, durationRange: 2 * hour...5 * hour), ScheduleNode(stepId: 2, duration: hour)]
        let result = schedule(steps, at: date(18))

        #expect(result.entries[1]?.duration == 3 * hour - 5 * minute)
        #expect(result.entries[1]?.isAdjusted == true)
        #expect(result.endDate == date(21, 55))
        #expect(result.avoidedTimeConflicts == 0)
    }

    @Test("A step is lengthened until the next step starts after the night")
    func lengthening() {
        // preferred: step 2 from 21:00 to 23:00; shortening step 1 isn't enough, so it runs until 07:00
        let steps = [ScheduleNode(stepId: 1, duration: hour, durationRange: 30 * minute...12 * hour), ScheduleNode(stepId: 2, duration: 2 * hour)]
        let result = schedule(steps, at: date(20))

        #expect(result.entries[1]?.duration == 11 * hour)
        #expect(result.entries[2]?.start == date(7) + 24 * hour)
        #expect(result.avoidedTimeConflicts == 0)
    }

    @Test("With an end date, earlier steps are moved")
    func inverted() {
        // done at 09:00; step 2 starts at 08:00, so step 1 must not start before 07:00
        let steps = [ScheduleNode(stepId: 1, duration: 3 * hour, durationRange: hour...4 * hour), ScheduleNode(stepId: 2, duration: hour)]
        let result = schedule(steps, at: date(9), inverted: true)

        #expect(result.endDate == date(9))
        #expect(result.entries[1]?.duration == hour)
        #expect(result.startDate == date(7))
        #expect(result.avoidedTimeConflicts == 0)
    }

    @Test("Later steps are changed rather than earlier ones")
    func preferLaterSteps() {
        // The recipe must be done before 22:00, so the first two steps together must be 65 minutes
        // shorter. The second step gives up as much as it can (1 h), the first the remaining 5 minutes.
        let steps = [
            ScheduleNode(stepId: 1, duration: 2 * hour, durationRange: hour...3 * hour),
            ScheduleNode(stepId: 2, duration: 2 * hour, durationRange: hour...3 * hour),
            ScheduleNode(stepId: 3, duration: hour),
        ]
        let result = schedule(steps, at: date(18))

        #expect(result.entries[1]?.duration == 2 * hour - 5 * minute)
        #expect(result.entries[2]?.duration == hour)
        #expect(result.endDate == date(21, 55))
        #expect(result.avoidedTimeConflicts == 0)
    }

    @Test("Flexible substeps are changed too")
    func substeps() {
        // the preferment runs from 21:00; with its preferred 2 h the main dough would start at 23:00
        let steps = [
            ScheduleNode(stepId: 1, duration: hour, substeps: [
                ScheduleNode(stepId: 2, duration: 2 * hour, durationRange: hour...12 * hour),
            ]),
        ]
        let result = schedule(steps, at: date(21))

        #expect(result.entries[2]?.start == date(21))
        #expect(result.entries[2]?.duration == 10 * hour)
        #expect(result.entries[1]?.start == date(7) + 24 * hour)
        #expect(result.avoidedTimeConflicts == 0)
    }

    @Test("If the times can't all be avoided, as few as possible are hit")
    func fewestConflicts() {
        // done at 07:30: step 2 can start at 07:00 when shortened, but step 1 always starts at night
        let steps = [ScheduleNode(stepId: 1, duration: 2 * hour), ScheduleNode(stepId: 2, duration: hour, durationRange: 30 * minute...2 * hour)]
        let result = schedule(steps, at: date(7, 30), inverted: true)

        #expect(result.entries[2]?.duration == 30 * minute)
        #expect(result.entries[2]?.isInAvoidedTime == false)
        #expect(result.entries[1]?.isInAvoidedTime == true)
        #expect(result.avoidedTimeConflicts == 1)
    }

    @Test("Empty windows are ignored")
    func emptyWindow() {
        let steps = [ScheduleNode(stepId: 1, duration: 3 * hour, durationRange: 2 * hour...5 * hour)]
        let result = schedule(steps, at: date(18), avoiding: [TimeWindow(startMinute: 21 * 60, endMinute: 21 * 60)])
        #expect(result.entries[1]?.duration == 3 * hour)
        #expect(result.avoidedTimeConflicts == 0)
    }

    @Test("Many flexible steps with wide ranges are handled")
    func manySteps() {
        let steps = (1...15).map { ScheduleNode(stepId: Int64($0), duration: 2 * hour, durationRange: 10 * minute...20 * hour) }
        let preferred = schedule(steps, at: date(18), avoiding: [])
        let result = schedule(steps, at: date(18))

        let preferredConflicts = preferred.entries.values.filter { TimeWindow.night.contains($0.start, calendar: calendar) }.count
            + (TimeWindow.night.contains(preferred.endDate, calendar: calendar) ? 1 : 0)
        #expect(preferredConflicts > 0)
        #expect(result.avoidedTimeConflicts == 0)
        #expect(result.startDate == date(18))
    }

    @Test("A recipe's schedule uses the flexible durations stored in the database")
    func recipeSchedule() throws {
        let dbQueue = try makeDatabase()
        let start = date(18)
        let (recipe, steps) = try dbQueue.write { db -> (Recipe, [Step]) in
            let recipe = try insertRecipe(db) { $0.date = start }
            let first = try insertStep(db, in: recipe, name: "Stockgare", duration: 3 * hour) {
                $0.setDuration(2 * hour, .shortest)
                $0.setDuration(5 * hour, .longest)
            }
            let second = try insertStep(db, in: recipe, name: "Backen", duration: hour, number: 1)
            return (recipe, [first, second])
        }

        let plain = try dbQueue.read { try recipe.schedule(db: $0) }
        #expect(plain.endDate == date(22))

        let avoiding = try dbQueue.read { try recipe.schedule(db: $0, avoiding: night, calendar: calendar) }
        let firstId = try #require(steps[0].id)
        #expect(avoiding.entries[firstId]?.duration == 3 * hour - 5 * minute)
        #expect(avoiding.endDate == date(21, 55))
        #expect(avoiding.avoidedTimeConflicts == 0)
    }

    @Test("Candidates include the preferred duration, the bounds and a grid in between")
    func candidates() {
        let optimizer = ScheduleOptimizer(steps: [], date: date(0), inverted: false, windows: night, calendar: calendar)

        let narrow = ScheduleNode(stepId: 1, duration: 62 * minute, durationRange: hour...hour + 20 * minute)
        #expect(optimizer.candidates(for: narrow) == [60, 62, 67, 72, 77, 80].map { $0 * minute })

        let fixed = ScheduleNode(stepId: 2, duration: hour)
        #expect(optimizer.candidates(for: fixed) == [hour])

        let wide = ScheduleNode(stepId: 3, duration: hour, durationRange: 0...48 * hour)
        #expect(optimizer.candidates(for: wide).count <= 103)
    }

    @Test("Parallel substeps of the same length are shortened together")
    func parallelSubsteps() {
        // preferred: the main step starts at 21:00 and is done at 22:00, which is already in the window
        let steps = [
            ScheduleNode(stepId: 1, duration: hour, substeps: [
                ScheduleNode(stepId: 2, duration: 3 * hour, durationRange: 2 * hour...5 * hour),
                ScheduleNode(stepId: 3, duration: 3 * hour, durationRange: 2 * hour...5 * hour),
            ]),
        ]
        let result = schedule(steps, at: date(18))

        #expect(result.entries[2]?.duration == 3 * hour - 5 * minute)
        #expect(result.entries[3]?.duration == 3 * hour - 5 * minute)
        #expect(result.endDate == date(21, 55))
        #expect(result.avoidedTimeConflicts == 0)
    }

    @Test("A substep is changed a little rather than its step a lot")
    func substepBeforeTopLevelStep() {
        // the main step can only get longer, so without changing the substep it would run until 07:00
        let steps = [
            ScheduleNode(stepId: 1, duration: 3 * hour, durationRange: 3 * hour...12 * hour, substeps: [
                ScheduleNode(stepId: 2, duration: hour, durationRange: 45 * minute...hour),
            ]),
        ]
        let result = schedule(steps, at: date(18))

        #expect(result.entries[1]?.isAdjusted == false)
        #expect(result.entries[2]?.duration == 55 * minute)
        #expect(result.endDate == date(21, 55))
        #expect(result.avoidedTimeConflicts == 0)
    }

    @Test("Of equally good schedules, the one that is done first is used")
    func ties() {
        // preferred: done at 12:25; 30 minutes shorter or longer both avoid the window
        let window = [TimeWindow(startMinute: 12 * 60, endMinute: 12 * 60 + 55)]
        let steps = [ScheduleNode(stepId: 1, duration: 2 * hour, durationRange: hour...3 * hour)]
        let result = schedule(steps, at: date(10, 25), avoiding: window)

        #expect(result.endDate == date(11, 55))
        #expect(result.avoidedTimeConflicts == 0)
    }

    @Test("Steps are sorted by when they start with the adjusted durations")
    func sortedByStart() {
        var fixed = Step(name: "Fixed", recipeId: 1, number: 0)
        fixed.id = 2
        var flexible = Step(name: "Flexible", recipeId: 1, number: 0)
        flexible.id = 3
        let start = date(18)
        let schedule = Schedule(startDate: start, endDate: start + 3 * hour, entries: [
            2: .init(start: start, duration: 2 * hour),
            3: .init(start: start + hour, duration: hour, preferredDuration: 3 * hour),
        ])
        #expect(schedule.sortedByStart([flexible, fixed]).map(\.id) == [2, 3])
    }
}
