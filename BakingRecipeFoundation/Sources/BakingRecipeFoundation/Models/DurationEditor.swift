// SPDX-FileCopyrightText: 2026 Moritz Schaub <moritz@pfaender.net>
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import Foundation

/// Applies the changes a picker makes to one duration of a step.
///
/// The hours and minutes wheels save one after the other, so on the way to the chosen duration there are
/// values the user never meant. `Step.setDuration(_:_:)` moves the other durations along, and they would stay
/// where such a value moved them. So while the same duration is edited, every change starts again from
/// the durations the step had before the first one.
public final class DurationEditor {

    /// the shortest duration that can be set
    public static let minimumDuration: TimeInterval = 60

    /// the durations of a step
    private struct Durations: Equatable {
        let preferred: TimeInterval
        let shortest: TimeInterval?
        let longest: TimeInterval?

        init(_ step: Step) {
            preferred = step.duration
            shortest = step.minDuration
            longest = step.maxDuration
        }

        func apply(to step: inout Step) {
            step.duration = preferred
            step.minDuration = shortest
            step.maxDuration = longest
        }
    }

    /// the edit in progress: what is edited, the durations before it and after its last change
    private var edit: (kind: Step.DurationKind, original: Durations, last: Durations)?

    public init() {}

    /// Sets a duration of `step`, at least `minimumDuration`.
    ///
    /// Starts a new edit if another duration is edited or the durations were changed elsewhere.
    public func set(_ value: TimeInterval, _ kind: Step.DurationKind, of step: inout Step) {
        var original = Durations(step)
        if let edit, edit.kind == kind, edit.last == original {
            original = edit.original
        }
        original.apply(to: &step)
        step.setDuration(max(value, Self.minimumDuration), kind)
        edit = (kind, original, Durations(step))
    }

    /// Ends the edit in progress, so the next change starts from the step's current durations.
    public func finish() {
        edit = nil
    }
}
