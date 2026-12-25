// SPDX-FileCopyrightText: 2026 Moritz Schaub <moritz@pfaender.net>
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import Foundation
import GRDB
import BakingRecipeFoundation

public extension BackAppData {

    /// the times to avoid that schedules use: none if the user turned adjusting flexible steps off
    var scheduleAvoidedTimeWindows: [TimeWindow] {
        Standarts.adjustsFlexibleSteps ? Standarts.avoidedTimeWindows : []
    }

    /// The schedule of a recipe, with its stored date, and flexible durations chosen to avoid
    /// `scheduleAvoidedTimeWindows`. Nil if the recipe doesn't exist.
    ///
    /// The schedule screen asks for it once for every step, and choosing durations can take a moment,
    /// so the last schedule is kept until the recipe, its steps, the times or the time zone change.
    func schedule(for recipeId: Int64) -> Schedule? {
        guard let recipe = record(with: recipeId, of: Recipe.self),
              let nodes = try? databaseReader.read({ try recipe.scheduleNodes(db: $0) }) else {
            return nil
        }
        let windows = scheduleAvoidedTimeWindows
        let calendar = Calendar.current
        let key = ScheduleCache.Key(recipe: recipe, nodes: nodes, windows: windows, timeZone: calendar.timeZone)
        return scheduleCache.schedule(for: key) {
            ScheduleCalculator.schedule(for: nodes, date: recipe.date, inverted: recipe.inverted, avoiding: windows, calendar: calendar)
        }
    }

    /// The steps of a recipe in the order they start in its schedule.
    ///
    /// `reorderedSteps(for:)` orders substeps by their preferred durations, but with adjusted durations
    /// another substep can have to start first. Steps with the same start keep that order.
    func scheduledSteps(for recipeId: Int64) -> [Step] {
        let steps = reorderedSteps(for: recipeId)
        guard let schedule = schedule(for: recipeId) else { return steps }
        return schedule.sortedByStart(steps)
    }
}

/// Keeps the last calculated schedule with everything it was calculated from.
final class ScheduleCache: @unchecked Sendable {

    /// everything a schedule depends on
    struct Key: Equatable {
        let recipe: Recipe
        let nodes: [ScheduleNode]
        let windows: [TimeWindow]
        let timeZone: TimeZone
    }

    private let lock = NSLock()
    private var cached: (key: Key, schedule: Schedule)?

    /// the cached schedule if it was calculated for `key`, otherwise the result of `calculate`, which is then cached
    func schedule(for key: Key, calculate: () -> Schedule) -> Schedule {
        lock.lock()
        if let cached, cached.key == key {
            lock.unlock()
            return cached.schedule
        }
        lock.unlock()

        let schedule = calculate()

        lock.lock()
        cached = (key, schedule)
        lock.unlock()
        return schedule
    }
}
