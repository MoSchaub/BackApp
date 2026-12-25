// SPDX-FileCopyrightText: 2026 Moritz Schaub <moritz@pfaender.net>
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import Foundation
import Testing
@testable import Back_App
import BakingRecipeFoundation

/// The view model of the times to avoid screen. Saves into `saved` instead of the app's settings.
@MainActor
struct AvoidedTimesViewModelTests {

    /// collects everything the view model saves
    private final class Saved {
        var calls: [[TimeWindow]] = []
    }

    private let saved = Saved()
    private let evening = TimeWindow(startMinute: 18 * 60, endMinute: 20 * 60)
    private let morning = TimeWindow(startMinute: 6 * 60, endMinute: 8 * 60)

    private func makeSUT(_ windows: [TimeWindow]) -> AvoidedTimesViewModel {
        AvoidedTimesViewModel(windows: windows, save: { [saved] in saved.calls.append($0) })
    }

    @Test("The first added time is the night, the next one the lunch break")
    func adding() throws {
        let sut = makeSUT([])

        sut.addWindow()
        sut.addWindow()

        try #require(sut.windows.count == 2)
        #expect(sut.windows[0].startMinute == TimeWindow.night.startMinute)
        #expect(sut.windows[0].endMinute == TimeWindow.night.endMinute)
        #expect(sut.windows[1].startMinute == 12 * 60)
        #expect(sut.windows[1].endMinute == 13 * 60)
        #expect(saved.calls.count == 2)
        #expect(saved.calls.last == sut.windows)
    }

    @Test("Deleting removes only the chosen times and ignores rows that don't exist")
    func deleting() {
        let sut = makeSUT([.night, evening, morning])

        sut.deleteWindows(at: IndexSet([0, 2, 7]))

        #expect(sut.windows == [evening])
        #expect(saved.calls == [[evening]])
    }

    @Test("Changing the start or end changes and saves only that time")
    func editing() throws {
        let sut = makeSUT([evening, morning])

        sut.setStartDate(TimeWindow.referenceDate(forMinute: 17 * 60 + 30), ofWindowWithId: evening.id)
        sut.setEndDate(TimeWindow.referenceDate(forMinute: 21 * 60 + 15), ofWindowWithId: evening.id)

        let changed = try #require(sut.windows.first)
        #expect(changed.id == evening.id)
        #expect(changed.startMinute == 17 * 60 + 30)
        #expect(changed.endMinute == 21 * 60 + 15)
        #expect(sut.windows.last == morning)
        #expect(saved.calls.count == 2)
        #expect(saved.calls.last == sut.windows)
    }

    @Test("The pickers get the times of the window")
    func pickerDates() {
        let sut = makeSUT([evening])
        #expect(TimeWindow.minute(ofReferenceDate: sut.startDate(of: evening)) == 18 * 60)
        #expect(TimeWindow.minute(ofReferenceDate: sut.endDate(of: evening)) == 20 * 60)
    }

    @Test("A change to a time that was deleted is ignored")
    func editingDeletedWindow() {
        let sut = makeSUT([evening])
        sut.setStartDate(TimeWindow.referenceDate(forMinute: 0), ofWindowWithId: morning.id)
        #expect(sut.windows == [evening])
        #expect(saved.calls.isEmpty)
    }
}
