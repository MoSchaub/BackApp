// SPDX-FileCopyrightText: 2026 Moritz Schaub <moritz@pfaender.net>
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import Foundation

/// Chooses durations for steps with a flexible duration, so that as few step starts as possible,
/// and preferably not the end of the recipe, fall into a time to avoid.
///
/// What is checked: the start of every step, including substeps, and the end of the recipe.
/// The anchor date (start date, or end date if inverted) is never moved.
///
/// A schedule is better if, in this order:
/// 1. fewer of those moments are in a time to avoid,
/// 2. the durations differ less from the preferred durations in total,
/// 3. the changes are made to later rather than earlier steps.
///
/// Durations are tried in steps of 5 minutes (more for very wide ranges), plus the shortest,
/// longest and preferred duration. The durations of the top-level steps are found by dynamic
/// programming over the steps in order, which is exact for them. Substep durations are improved
/// one change at a time, where a change can also shorten parallel substeps together. Both are repeated
/// a few times, once starting with the top-level steps and once with the substeps, and the better
/// result is used. Equally good schedules are always chosen the same way.
final class ScheduleOptimizer {

    private let steps: [ScheduleNode]
    private let date: Date
    private let inverted: Bool
    private let windows: [TimeWindow]
    private let calendar: Calendar

    /// at most this many end times are kept per step in the dynamic programming
    private let maxStates = 2000

    /// how many times the top-level and substep durations are improved in turn
    private let maxRounds = 3

    /// the index of the top-level step each step belongs to, keyed by step id
    private let blockIndex: [Int64: Int]

    /// whether the moment at an offset in whole seconds from `date` is in a time to avoid
    private var conflictCache = [Int: Bool]()

    init(steps: [ScheduleNode], date: Date, inverted: Bool, windows: [TimeWindow], calendar: Calendar) {
        self.steps = steps
        self.date = date
        self.inverted = inverted
        self.windows = windows
        self.calendar = calendar

        var blockIndex = [Int64: Int]()
        for (index, step) in steps.enumerated() {
            for node in step.allNodes {
                blockIndex[node.stepId] = index
            }
        }
        self.blockIndex = blockIndex
    }

    // MARK: Cost

    /// how good a schedule is; smaller is better
    struct Cost: Comparable {
        /// step starts and the end in a time to avoid
        var conflicts = 0
        /// how far the durations are from the preferred ones in total, in seconds
        var deviation: TimeInterval = 0
        /// the deviation weighted more for earlier steps, so later steps are changed first
        var earlyDeviation: TimeInterval = 0

        static func + (lhs: Cost, rhs: Cost) -> Cost {
            Cost(conflicts: lhs.conflicts + rhs.conflicts, deviation: lhs.deviation + rhs.deviation, earlyDeviation: lhs.earlyDeviation + rhs.earlyDeviation)
        }

        static func < (lhs: Cost, rhs: Cost) -> Bool {
            (lhs.conflicts, lhs.deviation, lhs.earlyDeviation) < (rhs.conflicts, rhs.deviation, rhs.earlyDeviation)
        }
    }

    /// `offset` in whole seconds, limited so that extreme durations saved by older versions don't crash the conversion
    private static func wholeSeconds(_ offset: TimeInterval) -> Int {
        let limit: TimeInterval = 1e12
        return Int(Swift.min(Swift.max(offset, -limit), limit).rounded())
    }

    /// whether the moment `offset` seconds after `date` is in a time to avoid
    private func isConflict(at offset: TimeInterval) -> Bool {
        let key = Self.wholeSeconds(offset)
        if let cached = conflictCache[key] {
            return cached
        }
        let moment = date.addingTimeInterval(TimeInterval(key))
        let result = windows.contains { $0.contains(moment, calendar: calendar) }
        conflictCache[key] = result
        return result
    }

    private func conflictCost(at offset: TimeInterval) -> Cost {
        Cost(conflicts: isConflict(at: offset) ? 1 : 0)
    }

    /// the cost of giving `node` the duration `duration` instead of its preferred one
    private func deviationCost(of node: ScheduleNode, _ duration: TimeInterval) -> Cost {
        let deviation = abs(duration - node.duration)
        let weight = TimeInterval(steps.count - (blockIndex[node.stepId] ?? 0))
        return Cost(deviation: deviation, earlyDeviation: deviation * weight)
    }

    /// the cost of the whole schedule with the given durations
    func cost(of durations: [Int64: TimeInterval]) -> Cost {
        let layout = ScheduleCalculator.layout(of: steps, using: durations, inverted: inverted)
        var cost = conflictCost(at: layout.end)
        for node in steps.flatMap(\.allNodes) {
            if let start = layout.starts[node.stepId] {
                cost = cost + conflictCost(at: start)
            }
            cost = cost + deviationCost(of: node, durations[node.stepId] ?? node.duration)
        }
        return cost
    }

    // MARK: Candidates

    /// the durations tried for `node`: its preferred duration, the bounds of its range and a grid in between
    func candidates(for node: ScheduleNode) -> [TimeInterval] {
        guard node.isFlexible, let range = node.durationRange else { return [node.duration] }

        // at most about 100 values per step: 5 minutes, or a multiple of it for wide ranges
        let gridStep = max(300, ((range.upperBound - range.lowerBound) / 100 / 300).rounded(.up) * 300)
        var values: Set<TimeInterval> = [node.duration, range.lowerBound, range.upperBound]
        var value = node.duration - gridStep
        while value > range.lowerBound {
            values.insert(value)
            value -= gridStep
        }
        value = node.duration + gridStep
        while value < range.upperBound {
            values.insert(value)
            value += gridStep
        }
        return values.sorted()
    }

    // MARK: Search

    /// the chosen durations of the flexible steps, keyed by step id
    func bestDurations() -> [Int64: TimeInterval] {
        let preferredCost = cost(of: [:])
        guard preferredCost.conflicts > 0 else { return [:] }

        var (best, bestCost) = improvedDurations(startingWith: [:], cost: preferredCost)
        if steps.contains(where: { $0.allNodes.dropFirst().contains(where: \.isFlexible) }) {
            // Changing a substep a little can be better than changing a top-level step a lot
            let substepsFirst = improvedSubstepDurations(startingWith: [:])
            let result = improvedDurations(startingWith: substepsFirst, cost: cost(of: substepsFirst))
            if result.cost < bestCost {
                (best, bestCost) = result
            }
        }
        return best.filter { id, duration in
            steps.flatMap(\.allNodes).first { $0.stepId == id }?.duration != duration
        }
    }

    /// Improves the top-level and the substep durations in turn, as long as there are conflicts and it helps.
    private func improvedDurations(startingWith durations: [Int64: TimeInterval], cost startCost: Cost) -> (durations: [Int64: TimeInterval], cost: Cost) {
        var best = durations
        var bestCost = startCost
        for _ in 0..<maxRounds {
            guard bestCost.conflicts > 0 else { break }
            var candidate = bestTopLevelDurations(substepDurations: best)
            candidate = improvedSubstepDurations(startingWith: candidate)
            let candidateCost = cost(of: candidate)
            guard candidateCost < bestCost else { break }
            best = candidate
            bestCost = candidateCost
        }
        return (best, bestCost)
    }

    /// One state of the dynamic programming: where the steps processed so far end (or, if inverted,
    /// start), the cheapest cost to get there, and the duration of the last step and the state
    /// before it on that cheapest way.
    private struct State {
        var offset: TimeInterval
        var cost: Cost
        var duration: TimeInterval
        var previousKey: Int
    }

    /// The best durations for the top-level steps, with the substeps at the given durations.
    ///
    /// Processes the top-level steps in order (or in reverse order if inverted), keeping the best way
    /// to reach every end time. Where a step ends only depends on that end time and the step's own
    /// choices, so this finds the best choice for all top-level steps together.
    private func bestTopLevelDurations(substepDurations: [Int64: TimeInterval]) -> [Int64: TimeInterval] {
        var substepDurations = substepDurations
        for step in steps {
            substepDurations[step.stepId] = nil
        }

        let order = inverted ? Array(steps.reversed()) : steps
        // states are keyed by their offset in whole seconds
        var layers: [[Int: State]] = []
        var states: [Int: State] = [0: State(offset: 0, cost: Cost(), duration: 0, previousKey: 0)]

        for step in order {
            // where the substeps start relative to the step's start, and how long before it the longest chain starts
            var substepStarts = [Int64: TimeInterval]()
            let chain = step.durationWithSubsteps(using: substepDurations) - (substepDurations[step.stepId] ?? step.duration)
            for substep in step.substeps {
                relativeStarts(of: substep, end: 0, using: substepDurations, into: &substepStarts)
            }
            var substepCost = Cost()
            for node in step.allNodes where node.stepId != step.stepId {
                substepCost = substepCost + deviationCost(of: node, substepDurations[node.stepId] ?? node.duration)
            }
            let candidates = self.candidates(for: step)

            var next = [Int: State]()
            // in a fixed order, since the order of a dictionary differs between launches
            for (key, state) in states.sorted(by: { $0.key < $1.key }) {
                for duration in candidates {
                    // forward: the chain starts at the state, the step after it; inverted: the step ends at the state
                    let stepStart = inverted ? state.offset - duration : state.offset + chain
                    var cost = state.cost + substepCost + deviationCost(of: step, duration) + conflictCost(at: stepStart)
                    for relative in substepStarts.values {
                        cost = cost + conflictCost(at: stepStart + relative)
                    }
                    let offset = inverted ? stepStart - chain : stepStart + duration

                    let nextKey = Self.wholeSeconds(offset)
                    if let existing = next[nextKey], !(cost < existing.cost) {
                        continue
                    }
                    next[nextKey] = State(offset: offset, cost: cost, duration: duration, previousKey: key)
                }
            }
            states = pruned(next)
            layers.append(states)
        }

        // the end of the recipe is a moment to check too; if inverted it is the date itself, the same for all states
        // of equally good states, the first one in a fixed order is used
        let best = states.sorted(by: { $0.key < $1.key }).min { lhs, rhs in
            (lhs.value.cost + conflictCost(at: inverted ? 0 : lhs.value.offset)) < (rhs.value.cost + conflictCost(at: inverted ? 0 : rhs.value.offset))
        }
        guard var key = best?.key else { return substepDurations }

        // follow the cheapest way back through the layers
        var durations = substepDurations
        for (step, layer) in zip(order, layers).reversed() {
            guard let state = layer[key] else { break }
            durations[step.stepId] = state.duration
            key = state.previousKey
        }
        return durations
    }

    /// the `maxStates` cheapest states, so the search stays fast for many flexible steps
    private func pruned(_ states: [Int: State]) -> [Int: State] {
        guard states.count > maxStates else { return states }
        let kept = states.sorted { ($0.value.cost, $0.key) < ($1.value.cost, $1.key) }.prefix(maxStates)
        return Dictionary(uniqueKeysWithValues: kept.map { ($0.key, $0.value) })
    }

    /// Adds the start of `node` and its substeps relative to its parent's start, given that `node` ends at `end`.
    private func relativeStarts(of node: ScheduleNode, end: TimeInterval, using durations: [Int64: TimeInterval], into starts: inout [Int64: TimeInterval]) {
        let start = end - (durations[node.stepId] ?? node.duration)
        starts[node.stepId] = start
        for substep in node.substeps {
            relativeStarts(of: substep, end: start, using: durations, into: &starts)
        }
    }

    /// The ways to shorten the longest substep chain of a step, by shortening all its longer chains together.
    ///
    /// If parallel substeps take equally long, shortening only one of them doesn't move the step.
    private func shortenedChains(using durations: [Int64: TimeInterval]) -> [[Int64: TimeInterval]] {
        var results = [[Int64: TimeInterval]]()
        for node in steps.flatMap(\.allNodes) where node.substeps.count > 1 {
            let longest = node.substeps.map { $0.durationWithSubsteps(using: durations) }.max() ?? 0
            // no chain can get shorter than this
            let shortest = node.substeps.map { shortestChain(of: $0) }.max() ?? 0
            guard shortest < longest else { continue }

            // at most about 100 lengths, like for `candidates(for:)`
            let gridStep = max(300, ((longest - shortest) / 100 / 300).rounded(.up) * 300)
            var targets = [TimeInterval]()
            var target = longest - gridStep
            while target > shortest {
                targets.append(target)
                target -= gridStep
            }
            targets.append(shortest)

            for target in targets {
                var shortened = durations
                for substep in node.substeps {
                    shorten(substep, to: target, durations: &shortened)
                }
                results.append(shortened)
            }
        }
        return results
    }

    /// the shortest `node` and its longest substep chain can take together
    private func shortestChain(of node: ScheduleNode) -> TimeInterval {
        (node.durationRange?.lowerBound ?? node.duration) + (node.substeps.map { shortestChain(of: $0) }.max() ?? 0)
    }

    /// Shortens `node`, and its substeps if that isn't enough, until they take at most `length` together.
    /// Changes nothing if they already do.
    private func shorten(_ node: ScheduleNode, to length: TimeInterval, durations: inout [Int64: TimeInterval]) {
        let excess = node.durationWithSubsteps(using: durations) - length
        guard excess > 0 else { return }
        let current = durations[node.stepId] ?? node.duration
        let duration = max(node.durationRange?.lowerBound ?? node.duration, current - excess)
        durations[node.stepId] = duration
        for substep in node.substeps {
            shorten(substep, to: length - duration, durations: &durations)
        }
    }

    /// Improves the durations of flexible substeps one change at a time, as long as that makes the schedule better.
    /// A change is a new duration for one substep, or a shorter length for all parallel substeps of a step.
    private func improvedSubstepDurations(startingWith durations: [Int64: TimeInterval]) -> [Int64: TimeInterval] {
        let flexibleSubsteps = steps.flatMap { $0.allNodes.dropFirst() }.filter(\.isFlexible)
        guard !flexibleSubsteps.isEmpty else { return durations }

        var current = durations
        var currentCost = cost(of: current)
        // each pass makes the best single change; there are at most as many useful passes as substeps
        for _ in 0..<(flexibleSubsteps.count * 2) {
            var bestChange: (durations: [Int64: TimeInterval], cost: Cost)?
            for substep in flexibleSubsteps {
                for duration in candidates(for: substep) where duration != (current[substep.stepId] ?? substep.duration) {
                    var trial = current
                    trial[substep.stepId] = duration
                    let trialCost = cost(of: trial)
                    if trialCost < (bestChange?.cost ?? currentCost) {
                        bestChange = (trial, trialCost)
                    }
                }
            }
            for trial in shortenedChains(using: current) {
                let trialCost = cost(of: trial)
                if trialCost < (bestChange?.cost ?? currentCost) {
                    bestChange = (trial, trialCost)
                }
            }
            guard let change = bestChange else { break }
            current = change.durations
            currentCost = change.cost
        }
        return current
    }
}
