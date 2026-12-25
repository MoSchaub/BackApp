// SPDX-FileCopyrightText: 2026 Moritz Schaub <moritz@pfaender.net>
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import Foundation
import SwiftUI
import Testing
import UIKit
import GRDB
@testable import Back_App
@preconcurrency @testable import BackAppCore
import BakingRecipeFoundation
import BakingRecipeStrings

/// Suites that need certain times to avoid. They share `UserDefaults.standard`, so they run one after another,
/// and each test puts back the stored settings through its `StoredScheduleSettings`.
@Suite("Screens that use the times to avoid", .serialized)
@MainActor
enum AvoidedTimesScreenTests {}

/// Starts without times to avoid, and restores the stored settings when the test is done.
final class StoredScheduleSettings {

    private let keys = [
        UserDefaultsWrapper<Data>.Key.avoidedTimeWindows.rawValue,
        UserDefaultsWrapper<Bool>.Key.adjustsFlexibleSteps.rawValue
    ]
    private let previous: [Any?]

    init() {
        previous = keys.map { UserDefaults.standard.object(forKey: $0) }
        keys.forEach { UserDefaults.standard.removeObject(forKey: $0) }
    }

    deinit {
        for (key, value) in zip(keys, previous) {
            UserDefaults.standard.set(value, forKey: key)
        }
    }
}

@MainActor
private func waitUntil(timeout: TimeInterval = 5, _ condition: () -> Bool) async throws {
    let deadline = Date().addingTimeInterval(timeout)
    while condition() == false, Date() < deadline {
        try await Task.sleep(nanoseconds: 50_000_000)
    }
}

@MainActor
private func show(_ viewController: UIViewController) -> UIWindow {
    // high enough for all rows, whatever the device and text size are
    let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 390, height: 2000))
    window.rootViewController = UINavigationController(rootViewController: viewController)
    window.makeKeyAndVisible()
    window.layoutIfNeeded()
    return window
}

/// Shows a new screen, hides it again and waits until it is released.
/// - Returns: whether nothing holds the screen anymore
@MainActor
private func isReleasedAfterShowing<Screen: UITableViewController>(rows: Int, _ make: () throws -> Screen) async throws -> Bool {
    weak var screen: Screen?
    try autoreleasepool {
        let sut = try make()
        screen = sut
        let window = show(sut)
        // all kinds of rows must be built, since each of them could hold the screen
        #expect(sut.tableView.visibleCells.count == rows)
        window.isHidden = true
        window.rootViewController = nil
    }
    try await waitUntil { screen == nil }
    return screen == nil
}

@MainActor
private func labels(in view: UIView) -> [UILabel] {
    view.subviews.flatMap { ($0 as? UILabel).map { [$0] } ?? labels(in: $0) }
}

// MARK: - Step detail

/// The rows and pickers of a flexible duration in the step's screen.
@MainActor
struct FlexibleDurationStepDetailTests {

    private let appData: BackAppData
    private let stepId: Int64
    private let sut: StepDetailViewController
    private let window: UIWindow
    private let section = StepDetailSection.durationTemp.rawValue

    init() throws {
        appData = try BackAppData(DatabaseQueue())
        var recipe = Recipe(name: "Bread", number: 0)
        appData.insert(&recipe)
        var step = Step(name: "Bulk fermentation", duration: 135 * 60, recipeId: try #require(recipe.id), number: 0)
        appData.insert(&step)
        stepId = try #require(step.id)
        sut = StepDetailViewController(stepId: stepId, appData: appData)
        window = show(sut)
    }

    private var rowCount: Int { sut.tableView.numberOfRows(inSection: section) }

    private func storedStep() throws -> Step {
        try #require(appData.record(with: stepId, of: Step.self))
    }

    private func cell(row: Int) throws -> UITableViewCell {
        let dataSource = try #require(sut.tableView.dataSource)
        return dataSource.tableView(sut.tableView, cellForRowAt: IndexPath(row: row, section: section))
    }

    private func setFlexible(_ isOn: Bool) throws {
        let cell = try #require(try cell(row: 1) as? SwitchCell)
        #expect(cell.accessibilityIdentifier == AccessibilityID.flexibleDurationSwitch)
        sut.switchCell(cell, didToggleSwitch: isOn)
    }

    @Test("The switch shows and hides the shortest and longest duration")
    func toggling() throws {
        // duration, switch, temperature, end temperature and kneading step
        #expect(rowCount == 5)

        try setFlexible(true)
        #expect(try storedStep().isDurationFlexible)
        try #require(rowCount == 7)
        #expect(try cell(row: 2).accessibilityIdentifier == AccessibilityID.shortestDurationCell)
        #expect(try cell(row: 3).accessibilityIdentifier == AccessibilityID.longestDurationCell)

        // the expanded picker is hidden with its row
        sut.tableView(sut.tableView, didSelectRowAt: IndexPath(row: 3, section: section))
        #expect(rowCount == 8)
        try setFlexible(false)
        #expect(try storedStep().isDurationFlexible == false)
        #expect(rowCount == 5)
    }

    @Test("Turning the hours and then the minutes of the longest duration keeps the preferred duration")
    func turningBothWheels() throws {
        var step = try storedStep()
        step.setDuration(180 * 60, .longest)
        appData.update(step)
        sut.updateDataSource(animated: false)

        let longestRow = IndexPath(row: 3, section: section)
        sut.tableView(sut.tableView, didSelectRowAt: longestRow)

        // from 3 h 00 min to 2 h 30 min; the row is replaced after each change, so get its cell again
        var picker = try #require(try cell(row: 4) as? TimePickerCell)
        picker.pickerView(picker.datePicker, didSelectRow: 2, inComponent: 0)
        #expect(try storedStep().duration(.longest) == TimeInterval(120 * 60))
        picker = try #require(try cell(row: 4) as? TimePickerCell)
        picker.pickerView(picker.datePicker, didSelectRow: 30, inComponent: 1)

        let stored = try storedStep()
        #expect(stored.duration == TimeInterval(135 * 60))
        #expect(stored.duration(.longest) == TimeInterval(150 * 60))
    }
}

// MARK: - Recipe and schedule rows

extension AvoidedTimesScreenTests {

    /// The first line of a step's row. `Step.vstack` always reads `BackAppData.shared`, so these tests use it too,
    /// without suspending, so no other test can reset it in between.
    @MainActor
    struct StepRowTests {

        private let settings = StoredScheduleSettings()

        /// inserts a recipe with one step into the shared database while `body` runs
        private func withStep(_ duration: TimeInterval, range: ClosedRange<TimeInterval>? = nil, startHour: Int, _ body: (Step) throws -> Void) throws {
            let appData = BackAppData.shared
            var recipe = Recipe(name: "Bread", number: 0)
            recipe.date = try #require(Calendar.current.date(from: DateComponents(year: 2026, month: 11, day: 29, hour: startHour)))
            appData.insert(&recipe)
            defer { appData.delete(recipe) }
            var step = Step(name: "Bulk fermentation", duration: duration, recipeId: try #require(recipe.id), number: 0)
            step.minDuration = range?.lowerBound
            step.maxDuration = range?.upperBound
            appData.insert(&step)
            defer { appData.delete(step) }
            try body(step)
        }

        @Test("The recipe shows a flexible duration as a short range, and VoiceOver reads it in full")
        func range() throws {
            try withStep(3 * 3600, range: 9000...45900, startHour: 18) { step in
                let label = try #require(labels(in: step.vstack()).first { $0.text == step.shortFormattedDurationRange })
                #expect(label.accessibilityLabel == step.formattedDurationRange)
            }
        }

        @Test("The schedule marks an adjusted duration")
        func adjusted() throws {
            Standarts.avoidedTimeWindows = [.night]
            // done at 22:00, so the step is 5 minutes shorter
            try withStep(4 * 3600, range: 7200...18000, startHour: 18) { step in
                let expected = Strings.adjustedDuration(235.shortFormattedDuration)
                let label = try #require(labels(in: step.vstack(scaleFactor: 1)).first { $0.text?.contains(expected) == true })
                #expect(label.accessibilityLabel?.contains(Strings.adjustedDuration(235.formattedDuration)) == true)
            }
        }

        @Test("The schedule warns about a start in a time to avoid", arguments: [(23, true), (12, false)])
        func warning(startHour: Int, isWarned: Bool) throws {
            Standarts.avoidedTimeWindows = [.night]
            try withStep(3600, startHour: startHour) { step in
                let start = BackAppData.shared.formattedStartDate(for: step, with: step.recipeId)
                let label = try #require(labels(in: step.vstack(scaleFactor: 1)).first { $0.text?.hasSuffix(start) == true })
                #expect((label.accessibilityLabel == Strings.startsInAvoidedTime(start)) == isWarned)
            }
        }
    }
}

// MARK: - Schedule

extension AvoidedTimesScreenTests {

    /// The bread is done at 12:00. The main dough starts at 11:00, the fixed poolish at 9:00 and the flexible sourdough at 8:00.
    @MainActor
    struct ScheduleScreenTests {

        private let settings = StoredScheduleSettings()
        private let sut: ScheduleViewController
        private let window: UIWindow

        /// from 7:30 to 9:30: the sourdough can start later, after the poolish; the poolish can't
        private static let morning = TimeWindow(startMinute: 7 * 60 + 30, endMinute: 9 * 60 + 30)

        init() throws {
            let appData = try BackAppData(DatabaseQueue())
            var recipe = Recipe(name: "Bread", number: 0)
            recipe.date = try #require(Calendar.current.date(from: DateComponents(year: 2026, month: 11, day: 29, hour: 12)))
            recipe.inverted = true
            appData.insert(&recipe)
            let recipeId = try #require(recipe.id)

            var dough = Step(name: "Dough", duration: 3600, recipeId: recipeId, number: 0)
            appData.insert(&dough)
            var poolish = Step(name: "Poolish", duration: 2 * 3600, recipeId: recipeId, number: 1)
            poolish.superStepId = dough.id
            appData.insert(&poolish)
            var sourdough = Step(name: "Sourdough", duration: 3 * 3600, recipeId: recipeId, number: 2)
            sourdough.superStepId = dough.id
            sourdough.setDuration(3600, .shortest)
            appData.insert(&sourdough)

            sut = ScheduleViewController(recipe: recipe, roomTemp: 20, times: 1, appData: appData)
            window = show(sut)
        }

        private var stepNames: [String] {
            let dataSource = sut.tableView.dataSource as? UITableViewDiffableDataSource<Int, StepItem>
            return dataSource?.snapshot().itemIdentifiers.map(\.step.name) ?? []
        }

        private var footerText: String? { (sut.tableView.tableFooterView as? UILabel)?.text }

        @Test("An open schedule follows changes of the times to avoid")
        func liveUpdate() async throws {
            #expect(stepNames == ["Sourdough", "Poolish", "Dough"])
            #expect(footerText == nil)

            // the steps are listed in the order they start now, and the poolish still starts in the window
            Standarts.avoidedTimeWindows = [Self.morning]
            try await waitUntil { footerText != nil }
            #expect(stepNames == ["Poolish", "Sourdough", "Dough"])
            #expect(footerText == Strings.avoidedTimeConflictsCount(1))

            Standarts.adjustsFlexibleSteps = false
            try await waitUntil { footerText == nil }
            #expect(stepNames == ["Sourdough", "Poolish", "Dough"])
            #expect(footerText == nil)
        }

        @Test("A closed schedule is released")
        func release() async throws {
            let isReleased = try await isReleasedAfterShowing(rows: 3) {
                ScheduleViewController(recipe: sut.recipe, roomTemp: 20, times: 1, appData: sut.appData)
            }
            #expect(isReleased)
        }
    }
}

// MARK: - Schedule form

extension AvoidedTimesScreenTests {

    @MainActor
    struct ScheduleFormTests {

        private let settings = StoredScheduleSettings()
        private let lunch = TimeWindow(startMinute: 12 * 60, endMinute: 13 * 60)

        private func makeSUT() throws -> ScheduleFormViewController {
            let appData = try BackAppData(DatabaseQueue())
            var recipe = Recipe(name: "Bread", number: 0)
            appData.insert(&recipe)
            let inserted = recipe
            let recipeId = try #require(recipe.id)
            let sut = ScheduleFormViewController(recipe: Binding(
                get: { appData.record(with: recipeId, of: Recipe.self) ?? inserted },
                set: { appData.update($0) }
            ), appData: appData)
            sut.loadViewIfNeeded()
            sut.updateDataSource(animated: false)
            return sut
        }

        private func switchCell(in sut: ScheduleFormViewController) throws -> SwitchCell {
            let section = try #require(sut.dataSource.snapshot().indexOfSection(.avoidTimes))
            return try #require(sut.dataSource.tableView(sut.tableView, cellForRowAt: IndexPath(row: 0, section: section)) as? SwitchCell)
        }

        @Test("The switch lists all times to avoid and stores whether steps are adjusted")
        func switchRow() throws {
            Standarts.avoidedTimeWindows = [.night, lunch]
            let sut = try makeSUT()

            let cell = try switchCell(in: sut)
            let detail = try #require(cell.detailTextLabel?.text)
            #expect(detail.contains(TimeWindow.night.formatted()))
            #expect(detail.contains(lunch.formatted()))
            #expect(cell.switchControl.isOn)

            sut.switchCell(cell, didToggleSwitch: false)
            #expect(Standarts.adjustsFlexibleSteps == false)
        }

        @Test("An open form shows and hides the switch without resetting the other rows")
        func liveUpdate() async throws {
            let sut = try makeSUT()
            let otherRows = sut.dataSource.snapshot().itemIdentifiers.map(\.id)
            #expect(sut.dataSource.snapshot().sectionIdentifiers == [.times, .datepicker])

            Standarts.avoidedTimeWindows = [lunch]
            try await waitUntil { sut.dataSource.snapshot().numberOfSections == 3 }
            #expect(sut.dataSource.snapshot().sectionIdentifiers == [.times, .datepicker, .avoidTimes])
            #expect(Array(sut.dataSource.snapshot().itemIdentifiers.map(\.id).prefix(otherRows.count)) == otherRows)

            Standarts.avoidedTimeWindows = []
            try await waitUntil { sut.dataSource.snapshot().numberOfSections == 2 }
            #expect(sut.dataSource.snapshot().itemIdentifiers.map(\.id) == otherRows)
        }

        @Test("The entered quantity, date and choice between start and end are used")
        func enteredValues() throws {
            let sut = try makeSUT()
            let window = show(sut)
            defer { window.isHidden = true }
            func cell(row: Int, section: Int) throws -> UITableViewCell {
                try #require(sut.tableView.cellForRow(at: IndexPath(row: row, section: section)))
            }
            func storedRecipe() throws -> Recipe { try #require(sut.appData.allRecipes.first) }
            func dateHeader() -> String? { sut.dataSource.tableView(sut.tableView, titleForHeaderInSection: 1) }

            let textField = try #require(try cell(row: 0, section: 0).subviews.compactMap { $0 as? UITextField }.first)
            textField.text = "3"
            textField.sendActions(for: .editingDidEnd)
            #expect(sut.times == 3)

            let date = try #require(Calendar.current.date(from: DateComponents(year: 2026, month: 11, day: 29, hour: 12)))
            let datePicker = try #require(try cell(row: 0, section: 1) as? DatePickerCell).datePicker
            datePicker.date = date
            datePicker.sendActions(for: .valueChanged)
            #expect(try storedRecipe().date == date)

            #expect(dateHeader() == Strings.startDate)
            let startOrEnd = try #require(try cell(row: 1, section: 1).subviews.compactMap { $0 as? UISegmentedControl }.first)
            startOrEnd.selectedSegmentIndex = 1
            startOrEnd.sendActions(for: .valueChanged)
            #expect(try storedRecipe().inverted)
            #expect(dateHeader() == Strings.endDate)
        }

        @Test("A closed form is released")
        func release() async throws {
            Standarts.avoidedTimeWindows = [lunch]
            let isReleased = try await isReleasedAfterShowing(rows: 4) { try makeSUT() }
            #expect(isReleased)
        }
    }
}

// MARK: - Settings

extension AvoidedTimesScreenTests {

    @MainActor
    struct SettingsRowTests {

        private let settings = StoredScheduleSettings()

        @Test("The settings show the times to avoid only in their own row")
        func rows() async throws {
            Standarts.avoidedTimeWindows = [.night]
            let sut = SettingsViewController(appData: try BackAppData(DatabaseQueue()))
            // so low that only about one row is visible, below the status bar
            let window = UIWindow(frame: CGRect(x: 0, y: 300, width: 390, height: 60))
            window.rootViewController = sut
            window.makeKeyAndVisible()
            defer { window.isHidden = true }
            try await waitUntil { sut.tableView.numberOfSections == SettingsSection.allCases.count }
            try #require(sut.tableView.numberOfSections == SettingsSection.allCases.count)

            func scrollToCell(in section: SettingsSection) throws -> UITableViewCell {
                let indexPath = IndexPath(row: 0, section: section.rawValue)
                sut.tableView.scrollToRow(at: indexPath, at: .middle, animated: false)
                sut.tableView.layoutIfNeeded()
                return try #require(sut.tableView.cellForRow(at: indexPath))
            }

            var isReused = false
            for _ in 0..<5 {
                let avoidedTimes = try scrollToCell(in: .avoidedTimes)
                #expect(avoidedTimes.detailTextLabel?.text == TimeWindow.night.formatted())
                // the language row has another kind of cell, and puts the cell of the times to avoid back for reuse
                _ = try scrollToCell(in: .language)
                let about = try scrollToCell(in: .about)
                // not in one line: `#expect((a ?? b).isEmpty)` passes even if the text isn't empty (Xcode 27.3)
                let aboutDetail = about.detailTextLabel?.text ?? ""
                #expect(aboutDetail.isEmpty)
                isReused = isReused || about === avoidedTimes
                _ = try scrollToCell(in: .language)
            }
            #expect(isReused, "Without a reused cell, this test checks nothing")
        }
    }
}
