// SPDX-FileCopyrightText: 2026 Moritz Schaub <moritz@pfaender.net>
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import Foundation
import Combine
import BackAppCore
import BakingRecipeFoundation

/// View model of the times to avoid screen.
///
/// Every change is saved right away, by default to `Standarts.avoidedTimeWindows`.
final class AvoidedTimesViewModel: ObservableObject {

    @Published private(set) var windows: [TimeWindow]

    private let save: ([TimeWindow]) -> Void

    init(
        windows: [TimeWindow] = Standarts.avoidedTimeWindows,
        save: @escaping ([TimeWindow]) -> Void = { Standarts.avoidedTimeWindows = $0 }
    ) {
        self.windows = windows
        self.save = save
    }

    /// Adds the night (22:00 – 07:00), or the lunch break (12:00 – 13:00) if the night is already there.
    /// The user can change the times afterwards.
    func addWindow() {
        let night = TimeWindow.night
        let hasNight = windows.contains { $0.startMinute == night.startMinute && $0.endMinute == night.endMinute }
        windows.append(hasNight ? TimeWindow(startMinute: 12 * 60, endMinute: 13 * 60) : night)
        save(windows)
    }

    func deleteWindows(at offsets: IndexSet) {
        for index in offsets.sorted(by: >) where windows.indices.contains(index) {
            windows.remove(at: index)
        }
        save(windows)
    }

    // MARK: Times as dates for pickers
    // The pickers show these dates in UTC, see `TimeWindow.referenceDate(forMinute:)`.

    func startDate(of window: TimeWindow) -> Date {
        TimeWindow.referenceDate(forMinute: window.startMinute)
    }

    func endDate(of window: TimeWindow) -> Date {
        TimeWindow.referenceDate(forMinute: window.endMinute)
    }

    func setStartDate(_ date: Date, ofWindowWithId id: UUID) {
        updateWindow(withId: id) { $0.startMinute = TimeWindow.minute(ofReferenceDate: date) }
    }

    func setEndDate(_ date: Date, ofWindowWithId id: UUID) {
        updateWindow(withId: id) { $0.endMinute = TimeWindow.minute(ofReferenceDate: date) }
    }

    private func updateWindow(withId id: UUID, _ change: (inout TimeWindow) -> Void) {
        guard let index = windows.firstIndex(where: { $0.id == id }) else { return }
        change(&windows[index])
        save(windows)
    }
}
