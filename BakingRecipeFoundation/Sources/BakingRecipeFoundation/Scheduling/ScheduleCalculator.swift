// SPDX-FileCopyrightText: 2026 Moritz Schaub <moritz@pfaender.net>
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import Foundation

/// A step as the schedule sees it: its own duration and its substeps.
///
/// This is a plain value without database access, so schedules can be calculated and tested
/// without a database. `Recipe.scheduleNodes(db:)` builds the tree for a recipe.
public struct ScheduleNode: Equatable, Sendable {

    /// id of the step this node stands for
    public let stepId: Int64

    /// how long the step itself takes, in seconds. For a flexible duration, this is the preferred duration.
    public let duration: TimeInterval

    /// the shortest to the longest the step can take, or nil if its duration is fixed
    public let durationRange: ClosedRange<TimeInterval>?

    /// the substeps of the step. They run in parallel and all end when the step starts.
    public let substeps: [ScheduleNode]

    /// the duration of this step plus its longest substep chain, with the preferred durations
    public let durationWithSubsteps: TimeInterval

    public init(stepId: Int64, duration: TimeInterval, durationRange: ClosedRange<TimeInterval>? = nil, substeps: [ScheduleNode] = []) {
        self.stepId = stepId
        self.duration = duration
        self.durationRange = durationRange.map { Swift.min($0.lowerBound, duration)...Swift.max($0.upperBound, duration) }
        self.substeps = substeps
        self.durationWithSubsteps = duration + (substeps.map(\.durationWithSubsteps).max() ?? 0)
    }

    /// whether the step can take longer or shorter than `duration`
    var isFlexible: Bool {
        guard let durationRange else { return false }
        return durationRange.lowerBound < durationRange.upperBound
    }

    /// this node and all nodes below it
    var allNodes: [ScheduleNode] {
        [self] + substeps.flatMap(\.allNodes)
    }

    /// the duration of this step plus its longest substep chain, with the durations in `durations`
    /// and the preferred duration for steps that aren't in it
    func durationWithSubsteps(using durations: [Int64: TimeInterval]) -> TimeInterval {
        (durations[stepId] ?? duration) + (substeps.map { $0.durationWithSubsteps(using: durations) }.max() ?? 0)
    }
}

/// When each step of a recipe starts and ends.
public struct Schedule: Equatable, Sendable {

    /// start and duration of one step
    public struct Entry: Equatable, Sendable {
        public let start: Date

        /// how long the step takes in this schedule
        public let duration: TimeInterval

        /// the step's normal duration. Differs from `duration` if a flexible duration was adjusted.
        public let preferredDuration: TimeInterval

        /// whether the step starts in a time to avoid
        public let isInAvoidedTime: Bool

        init(start: Date, duration: TimeInterval, preferredDuration: TimeInterval? = nil, isInAvoidedTime: Bool = false) {
            self.start = start
            self.duration = duration
            self.preferredDuration = preferredDuration ?? duration
            self.isInAvoidedTime = isInAvoidedTime
        }

        public var end: Date {
            start.addingTimeInterval(duration)
        }

        /// whether the schedule uses another duration than the step's normal one
        public var isAdjusted: Bool {
            duration != preferredDuration
        }
    }

    /// when the first step starts
    public let startDate: Date

    /// when the last step ends, so the recipe is done
    public let endDate: Date

    /// the start and duration of every step, keyed by step id
    public let entries: [Int64: Entry]

    /// whether the recipe is done in a time to avoid
    public let endIsInAvoidedTime: Bool

    init(startDate: Date, endDate: Date, entries: [Int64: Entry], endIsInAvoidedTime: Bool = false) {
        self.startDate = startDate
        self.endDate = endDate
        self.entries = entries
        self.endIsInAvoidedTime = endIsInAvoidedTime
    }

    /// when the step with the given id starts, or nil if it isn't part of the schedule
    public func startDate(ofStepWithId stepId: Int64) -> Date? {
        entries[stepId]?.start
    }

    /// how many step starts and the end are in a time to avoid
    public var avoidedTimeConflicts: Int {
        entries.values.filter(\.isInAvoidedTime).count + (endIsInAvoidedTime ? 1 : 0)
    }
}

/// Works out when each step of a recipe starts.
///
/// The top-level steps run one after another. The substeps of a step run in parallel and all end
/// when that step starts, so its longest substep chain starts first.
public enum ScheduleCalculator {

    /// - Parameters:
    ///   - steps: the top-level steps of the recipe in the order they are done
    ///   - date: the start date, or the end date if `inverted` is true
    ///   - inverted: whether `date` is when the recipe should be done rather than when it starts
    ///   - windows: times of day no step should start at and the recipe shouldn't be done at.
    ///     Flexible durations are chosen to avoid them as well as possible, see `ScheduleOptimizer`.
    ///     The date itself is never moved.
    ///   - calendar: the calendar whose time zone the windows are in
    public static func schedule(
        for steps: [ScheduleNode],
        date: Date,
        inverted: Bool,
        avoiding windows: [TimeWindow] = [],
        calendar: Calendar = .current
    ) -> Schedule {
        let activeWindows = windows.filter { $0.durationInMinutes > 0 }
        var durations = [Int64: TimeInterval]()
        if !activeWindows.isEmpty, steps.contains(where: { $0.allNodes.contains(where: \.isFlexible) }) {
            durations = ScheduleOptimizer(steps: steps, date: date, inverted: inverted, windows: activeWindows, calendar: calendar).bestDurations()
        }

        let layout = self.layout(of: steps, using: durations, inverted: inverted)
        func isInAvoidedTime(_ offset: TimeInterval) -> Bool {
            let moment = date.addingTimeInterval(offset)
            return activeWindows.contains { $0.contains(moment, calendar: calendar) }
        }

        var entries = [Int64: Schedule.Entry]()
        for node in steps.flatMap(\.allNodes) {
            guard let offset = layout.starts[node.stepId] else { continue }
            entries[node.stepId] = Schedule.Entry(
                start: date.addingTimeInterval(offset),
                duration: durations[node.stepId] ?? node.duration,
                preferredDuration: node.duration,
                isInAvoidedTime: isInAvoidedTime(offset)
            )
        }

        return Schedule(
            startDate: date.addingTimeInterval(layout.start),
            endDate: date.addingTimeInterval(layout.end),
            entries: entries,
            endIsInAvoidedTime: isInAvoidedTime(layout.end)
        )
    }

    /// Where every step starts, as offsets in seconds from the date: from the start date, or
    /// (negative) from the end date if `inverted` is true.
    /// - Parameter durations: durations to use instead of the preferred ones, keyed by step id
    static func layout(of steps: [ScheduleNode], using durations: [Int64: TimeInterval], inverted: Bool) -> (start: TimeInterval, end: TimeInterval, starts: [Int64: TimeInterval]) {
        let totalDuration = steps.reduce(0) { $0 + $1.durationWithSubsteps(using: durations) }
        let start: TimeInterval = inverted ? -totalDuration : 0

        var starts = [Int64: TimeInterval]()
        var chainStart = start
        for step in steps {
            let stepStart = place(step, chainStart: chainStart, using: durations, into: &starts)
            chainStart = stepStart + (durations[step.stepId] ?? step.duration)
        }
        return (start, chainStart, starts)
    }

    /// Adds the start of `node` and its substeps to `starts`.
    /// - Parameter chainStart: when the longest substep chain of `node` starts
    /// - Returns: when `node` itself starts, which is when all its substep chains have ended
    private static func place(_ node: ScheduleNode, chainStart: TimeInterval, using durations: [Int64: TimeInterval], into starts: inout [Int64: TimeInterval]) -> TimeInterval {
        let ownDuration = durations[node.stepId] ?? node.duration
        let stepStart = chainStart + node.durationWithSubsteps(using: durations) - ownDuration
        for substep in node.substeps {
            _ = place(substep, chainStart: stepStart - substep.durationWithSubsteps(using: durations), using: durations, into: &starts)
        }
        starts[node.stepId] = stepStart
        return stepStart
    }
}
