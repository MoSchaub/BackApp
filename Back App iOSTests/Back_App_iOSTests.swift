// SPDX-FileCopyrightText: 2024 Moritz Schaub <moritz@pfaender.net>
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import Testing
import GRDB
@testable import Back_App
@preconcurrency @testable import BackAppCore
import BakingRecipeFoundation
import SwiftUI

extension AvoidedTimesScreenTests {

    @MainActor struct Back_App_iOSTests{
    
        /// the form has another section if there are times to avoid
        private let settings = StoredScheduleSettings()

        var sut: ScheduleFormViewController
    
        @MainActor init() throws {
            // own in-memory database: resetting the shared one while other suites use it
            // made this binding update a recipe that no longer existed ("record not found")
            let appData = try BackAppData(DatabaseQueue())
            var recipe = Recipe.example.recipe
            appData.insert(&recipe)
            let recipeId = try #require(recipe.id)
            let recipeBinding = Binding {
                return appData.record(with: recipeId, of: Recipe.self) ?? Recipe.example.recipe
            } set: {
                appData.update($0)
            }

            sut = ScheduleFormViewController(recipe: recipeBinding, appData: appData)
            sut.loadViewIfNeeded()
            sut.beginAppearanceTransition(true, animated: false)
            sut.endAppearanceTransition()
        }
    
        @Test func testTableViewIsNotNil() {
            #expect(sut.tableView != nil, "The table view shoud be initialized")
        }
    
        @Test func testNumberOfRowsInSection() {
                // Expecting 2 rows based on the initial data provided in the viewDidLoad snapshot
            #expect(sut.tableView.numberOfSections == 2)
            #expect(sut.tableView.numberOfRows(inSection: 0) == 1, "TableView should have 1 row after initial data is loaded.")
            #expect(sut.tableView.numberOfRows(inSection: 1) == 2, "TableView should have 2 rows after initial data is loaded.")
        }
    
        @Test func testScheduleFormHeaderColor() {
            let cell = sut.dataSource.tableView(sut.tableView, cellForRowAt: IndexPath(row: 1, section: 1)) as! CustomCell
            let picker = cell.subviews.last! as! UISegmentedControl
        
            sut.didSelectOption(sender: picker)
            #expect(picker.backgroundColor == UIColor.cellBackgroundColor)
        
        }

    }
}

/// The settings open in the same sheet from every screen and the menu bar.
@MainActor struct SettingsSheetTests {

    @Test func settingsOpenInAResizableFormSheetWithAGrabber() throws {
        let sheet = SettingsViewController.makeSheet(appData: try BackAppData(DatabaseQueue()))

        #expect(sheet.viewControllers.first is SettingsViewController)
        // a form sheet on iPad, on iPhone it looks like a page sheet
        #expect(sheet.modalPresentationStyle == .formSheet)
        let presentation = try #require(sheet.sheetPresentationController)
        #expect(presentation.detents.map(\.identifier) == [.medium, .large])
        #expect(presentation.prefersGrabberVisible)
    }
}
