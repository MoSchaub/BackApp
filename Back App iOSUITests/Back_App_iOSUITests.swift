// SPDX-FileCopyrightText: 2024 Moritz Schaub <moritz@pfaender.net>
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import XCTest
import BakingRecipeStrings

final class Back_App_iOSUITests: BackAppUITestCase {

    /// The edit button of a recipe's detail screen, shown after going back from a new recipe with input
    private var editRecipeButton: XCUIElement { app.buttons[AccessibilityID.editRecipeButton].firstMatch }
    private var addStepCell: XCUIElement { cell(AccessibilityID.addStepCell) }
    private var editStepsButton: XCUIElement { app.buttons[AccessibilityID.editStepsButton].firstMatch }
    private var addIngredientCell: XCUIElement { cell(AccessibilityID.addIngredientCell) }
    private var amountTextField: XCUIElement { app.textFields[AccessibilityID.ingredientAmountField] }

    // MARK: - Tests

    /// On iPad with a hardware keyboard, ⌥⌘, opens the app's own settings from the menu bar
    /// (⌘, belongs to the system's item, which opens the app's page in the Settings app),
    /// and pressing it again doesn't open them a second time while they are shown.
    func testOptionCommandCommaOpensTheSettings() throws {
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .pad, "the menu bar and its key commands are on iPad")
        app.launch()
        let settingsTable = app.tables[AccessibilityID.settingsTable]
        assertExists(addButton)
        XCTAssertFalse(settingsTable.exists)

        app.typeKey(",", modifierFlags: [.command, .option])
        assertExists(settingsTable)

        app.typeKey(",", modifierFlags: [.command, .option])
        XCTAssertEqual(app.tables.matching(identifier: AccessibilityID.settingsTable).count, 1)
    }

    func testAddingRecipeStepUpdateBug() throws {
        app.launch()

        addButton.tap()
        type("testRezept", into: nameTextField)
        doneButton.tap()

        addStepCell.tap()
        type("testSchritt", into: nameTextField)
        doneButton.tap()

        goBack()
        // the new recipe has input, so going back from its editor shows it
        goBack()
        assertExists(editRecipeButton)
    }

    func testAddingIngredientBug() throws {
        app.launch()

        addButton.tap()
        addStepCell.tap()
        addIngredientCell.tap()

        type("test", into: nameTextField)

        cell(AccessibilityID.ingredientTypeCell).tap()
        cell(AccessibilityID.ingredientTypeOption("bulkLiquid")).tap()

        goBack()
        goBack()
        // the new recipe has input, so going back from its editor shows it
        goBack()
        assertExists(editRecipeButton)
    }

    func testIngredientMassTextConvertBug() throws {
        app.launch()

        addButton.tap()
        addStepCell.tap()
        addIngredientCell.tap()

        type("test", into: nameTextField)
        doneButton.tap()

        type("10,5", into: amountTextField)
        doneButton.tap()

        assertValue(of: amountTextField, is: "10.5 g")

        goBack()

        assertExists(app.staticTexts["10.5 g "].firstMatch)
    }

    /// Enters `Recipe.example` through the UI and checks it is still there after a relaunch.
    func testAddingExampleRecipe() throws {
        let recipe = Recipe.example

        app.launch()

        addButton.tap()

        // name
        type(recipe.name, into: nameTextField)
        doneButton.tap()

        // quantity
        type(recipe.timesText, into: app.textFields[AccessibilityID.recipeQuantityField])
        doneButton.tap()

        // steps
        for step in recipe.steps {
            addStep(step)
        }

        // going back shows the new recipe, then the list (on iPad it is already shown next to the recipe)
        goBack()
        assertExists(editRecipeButton)
        backToRecipeList()

        assertExists(app.staticTexts[recipe.name])

        // relaunch without resetting the database to check the recipe was persisted
        app.terminate()
        app.launchArguments.removeAll { $0 == "-reset" }
        app.launch()
        app.swipeDown()

        assertExists(app.staticTexts[recipe.name])
    }

    func testChangingRecipeExample() throws {
        app.launchArguments.append("-includeTestingRecipe")
        app.launch()

        app.staticTexts[Recipe.example.name].tap()
        app.buttons[AccessibilityID.editRecipeButton].firstMatch.tap()

        addStepCell.tap()
        goBack() // step -> edit recipe
        goBack() // edit recipe -> recipe detail
        backToRecipeList()

        assertExists(app.staticTexts["3 steps"])
    }

    /// After iOS terminated the app in the background, it reopens the recipe that was shown (#29).
    func testShownRecipeIsRestoredAfterTerminationInBackground() throws {
        try skipUnlessRelaunchTestsAreEnabled()
        app.launchArguments.append("-includeTestingRecipe")
        app.launch()

        app.staticTexts[Recipe.example.name].tap()
        assertExists(app.buttons[AccessibilityID.editRecipeButton])

        relaunchAfterTerminationInBackground()

        assertExists(app.buttons[AccessibilityID.editRecipeButton])
        XCTAssertTrue(app.navigationBars[Recipe.example.name].exists)
    }

    /// After going back to the list, a relaunch starts on the list again (#29).
    func testRecipeListIsRestoredAfterLeavingRecipe() throws {
        try skipUnlessRelaunchTestsAreEnabled()
        app.launchArguments.append("-includeTestingRecipe")
        app.launch()

        app.staticTexts[Recipe.example.name].tap()
        assertExists(app.buttons[AccessibilityID.editRecipeButton])
        try XCTSkipIf(showsRecipeList, "The recipe list is always shown next to the recipe in the split view, so the recipe can't be left.")
        goBack()
        assertExists(addButton)

        relaunchAfterTerminationInBackground()

        assertExists(addButton)
        XCTAssertFalse(app.buttons[AccessibilityID.editRecipeButton].exists)
    }

    func testInEditingDissmissCrash() throws {
        // on iPad the blank recipe is left by picking another recipe
        app.launchArguments.append("-includeTestingRecipe")
        app.launch()
        app.swipeDown()

        addButton.tap()
        nameTextField.tap()
        leaveBlankRecipe()
    }

    /// Going back from a new recipe without any input returns to the list and removes the recipe.
    func testAddingRecipeWithoutInputRemovesIt() throws {
        // on iPad the blank recipe is left by picking another recipe
        app.launchArguments.append("-includeTestingRecipe")
        app.launch()

        addButton.tap()
        assertExists(nameTextField)
        leaveBlankRecipe()

        assertExists(addButton)
        XCTAssertTrue(app.staticTexts["unnamed recipe"].waitForNonExistence(timeout: timeout),
                      "the blank recipe was not removed")
    }

    // The schedule tests (testnormalSchedule, testScheduleInverted, testScheduleDiffrentDate,
    // testScheduleDiffrentTimes) were reworked into unit tests, since they only verified
    // date math and amount scaling: see BackAppCoreTests/ScheduleAndFormattingTests.swift.

    // MARK: - Reordering steps

    /// Swapping steps keeps the steps section in edit mode (Recipe.example has "Mischen" and "Backen").
    func testReorderingStepsStaysInEditMode() throws {
        openExampleRecipeInEditMode()

        drag("Backen", above: stepCell("Mischen"))
        assertStepOrder(["Backen", "Mischen"])
        assertInEditMode()

        drag("Mischen", above: stepCell("Backen"))
        assertStepOrder(["Mischen", "Backen"])
        assertInEditMode()
    }

    /// A step can't be dropped on the add step row, it ends up as the last step instead.
    func testDroppingStepOnAddStepRowIsRejected() throws {
        openExampleRecipeInEditMode()
        let headerPosition = editStepsButton.frame.minY

        drag("Mischen", onto: addStepCell)

        assertStepOrder(["Backen", "Mischen"])
        assertInEditMode()
        // the table didn't jump, the position is only rounded differently
        XCTAssertEqual(editStepsButton.frame.minY, headerPosition, accuracy: 0.5)
    }

    /// The add step row is shown, but disabled while reordering.
    func testAddStepRowIsDisabledWhileEditing() throws {
        openExampleRecipeInEditMode()

        XCTAssertFalse(addStepCell.isEnabled)
        XCTAssertFalse(addStepCell.buttons["chevron"].exists, "the chevron is shown in edit mode")
        addStepCell.tap()
        XCTAssertFalse(cell(AccessibilityID.stepDurationCell).waitForExistence(timeout: 1))

        editStepsButton.tap()
        XCTAssertTrue(addStepCell.isEnabled)
        XCTAssertTrue(addStepCell.buttons["chevron"].exists)
        addStepCell.tap()
        assertExists(cell(AccessibilityID.stepDurationCell))
    }

    /// The new order is stored and shown again when the edit screen is reopened.
    func testReorderedStepsArePersisted() throws {
        openExampleRecipeInEditMode()

        drag("Backen", above: stepCell("Mischen"))
        assertStepOrder(["Backen", "Mischen"])

        editStepsButton.tap()
        goBack() // edit recipe -> recipe detail
        app.buttons[AccessibilityID.editRecipeButton].firstMatch.tap()

        showEditStepsButton()
        editStepsButton.tap()
        assertStepOrder(["Backen", "Mischen"])
    }

    /// Leaving the edit recipe screen ends edit mode.
    func testEditModeEndsWhenLeavingScreen() throws {
        openExampleRecipeInEditMode()

        goBack() // edit recipe -> recipe detail
        app.buttons[AccessibilityID.editRecipeButton].firstMatch.tap()

        showEditStepsButton()
        XCTAssertEqual(editStepsButton.label, "Edit")
        XCTAssertFalse(reorderButton("Mischen").exists)
    }

    // MARK: - Flows

    /// Leaves the editor of a new recipe without input: Back on iPhone; on iPad, where the list is shown
    /// next to it and there is no back button, by picking another recipe (HIG: the sidebar selection drives the detail).
    private func leaveBlankRecipe(file: StaticString = #filePath, line: UInt = #line) {
        if showsRecipeList {
            app.staticTexts[Recipe.example.name].tap()
        } else {
            goBack(file: file, line: line)
        }
    }

    /// Opens `Recipe.example` in the edit recipe screen and enters edit mode in the steps section.
    private func openExampleRecipeInEditMode() {
        app.launchArguments.append("-includeTestingRecipe")
        app.launch()

        app.staticTexts[Recipe.example.name].tap()
        app.buttons[AccessibilityID.editRecipeButton].firstMatch.tap()

        showEditStepsButton()
        editStepsButton.tap()
        assertInEditMode()
    }

    /// Scrolls the steps section to the top of the screen, so all step rows can be dragged on small screens.
    /// Drags on the header title, next to the Edit/Done button, so the button isn't triggered.
    private func showEditStepsButton() {
        assertExists(nameTextField)
        // the table only creates the header once it is near the screen, on an iPhone SE it starts below the bottom edge;
        // it can exist before it is visible above the toolbar
        for _ in 0..<5 where !(editStepsButton.exists && editStepsButton.isHittable) {
            scrollDetailUp()
        }
        assertExists(editStepsButton)
        XCTAssertTrue(editStepsButton.isHittable, "the steps header is not visible")
        let header = editStepsButton.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).withOffset(CGVector(dx: -150, dy: 0))
        let top = app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0)).withOffset(CGVector(dx: 0, dy: 120))
        header.press(forDuration: 0.05, thenDragTo: top, withVelocity: .slow, thenHoldForDuration: 0.3)
        XCTAssertTrue(editStepsButton.isHittable)
    }

    /// Drags the current screen up by a third of its height, without the momentum of a swipe.
    /// Starts right of the middle, because in the split view the recipe list is on the left.
    private func scrollDetailUp() {
        let window = app.windows.firstMatch
        let start = window.coordinate(withNormalizedOffset: CGVector(dx: 0.75, dy: 0.7))
        let end = window.coordinate(withNormalizedOffset: CGVector(dx: 0.75, dy: 0.7 - 1.0 / 3))
        start.press(forDuration: 0.05, thenDragTo: end, withVelocity: .slow, thenHoldForDuration: 0.3)
    }

    /// The reorder control of a step row; its label starts with "Reorder" and the step's text.
    private func reorderButton(_ step: String) -> XCUIElement {
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Reorder \(step)")).firstMatch
    }

    /// The table cell of a step, found by its reorder control.
    private func stepCell(_ step: String) -> XCUIElement {
        app.cells.containing(NSPredicate(format: "label BEGINSWITH %@", "Reorder \(step)")).firstMatch
    }

    /// Drags a step by its reorder control to just above the top edge of `target`.
    private func drag(_ step: String, above target: XCUIElement) {
        let end = target.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0)).withOffset(CGVector(dx: 0, dy: -5))
        drag(step, to: end)
    }

    /// Drags a step by its reorder control onto the middle of `target`.
    private func drag(_ step: String, onto target: XCUIElement) {
        drag(step, to: target.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)))
    }

    private func drag(_ step: String, to end: XCUICoordinate) {
        let handle = reorderButton(step)
        assertExists(handle)
        handle.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
            .press(forDuration: 0.5, thenDragTo: end, withVelocity: .slow, thenHoldForDuration: 0.5)
    }

    /// Fails if the step rows aren't shown in `order`, from top to bottom.
    private func assertStepOrder(_ order: [String], file: StaticString = #filePath, line: UInt = #line) {
        let positions = order.map { reorderButton($0).frame.minY }
        XCTAssertEqual(positions, positions.sorted(), "steps are not shown in the order \(order)", file: file, line: line)
    }

    /// Fails if the steps section isn't in edit mode.
    private func assertInEditMode(file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertEqual(editStepsButton.label, "Done", file: file, line: line)
        XCTAssertTrue(reorderButton("Mischen").exists, file: file, line: line)
        XCTAssertTrue(reorderButton("Backen").exists, file: file, line: line)
    }

    /// Skips the tests that relaunch the app after killing it in the background, unless `RUN_RELAUNCH_TESTS=1` is set.
    ///
    /// They are unreliable: apps aren't suspended while UI testing, so the simulator often hasn't stored the scene's
    /// state restoration activity yet when the test kills the app, and the relaunched app starts on the list.
    /// `RecipeStateRestorationTests` and `StateRestorationTests` cover state restoration instead.
    private func skipUnlessRelaunchTestsAreEnabled() throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["RUN_RELAUNCH_TESTS"] == "1",
                          "Relaunching after termination in the background is unreliable in UI tests, set RUN_RELAUNCH_TESTS=1 to run it.")
    }

    /// Sends the app to the background, kills it like iOS does to free memory and launches it again
    /// with the same database. Unlike swiping it away in the app switcher, this keeps the scene's
    /// state restoration activity.
    private func relaunchAfterTerminationInBackground() {
        // opening another app backgrounds this one on every device;
        // the Home button press doesn't on iPhone Duo
        XCUIApplication(bundleIdentifier: "com.apple.Preferences").activate()

        let inBackground = app.wait(for: .runningBackground, timeout: timeout) || app.state == .runningBackgroundSuspended
        XCTAssertTrue(inBackground, "app is not in the background, state: \(app.state.rawValue)")

        // iOS stores the scene's state restoration activity some time after the scene entered the background,
        // at the latest when it suspends the app. While testing, the app usually isn't suspended,
        // so wait for that a few seconds before killing the app, otherwise the activity is sometimes lost.
        _ = app.wait(for: .runningBackgroundSuspended, timeout: 5)

        app.terminate()
        app.launchArguments.removeAll { $0 == "-reset" || $0 == "-includeTestingRecipe" }
        app.launch()
    }

    private func addIngredient(_ ingredient: Ingredient) {
        addIngredientCell.tap()

        // name
        type(ingredient.name, into: nameTextField)
        doneButton.tap()

        // amount
        type("\(ingredient.amount)", into: amountTextField)
        doneButton.tap()

        assertValue(of: nameTextField, is: ingredient.name)

        // type
        cell(AccessibilityID.ingredientTypeCell).tap()
        cell(AccessibilityID.ingredientTypeOption("\(ingredient.type)")).tap()

        goBack()

        assertExists(app.staticTexts[ingredient.name])
    }

    private func addStep(_ step: Step) {
        addStepCell.tap()

        // name
        type(step.name, into: nameTextField)
        doneButton.tap()

        // notes
        type(step.notes, into: app.textViews.firstMatch)
        doneButton.tap()

        // duration
        cell(AccessibilityID.stepDurationCell).tap()
        if step.time != 60 {
            // the second wheel holds the minutes
            let minutesWheel = app.pickers[AccessibilityID.stepDurationPicker].pickerWheels.element(boundBy: 1)
            assertExists(minutesWheel)
            minutesWheel.adjust(toPickerWheelValue: "\(Int(step.time / 60)) minutes")
        }
        // close the picker again, it pushes the add ingredient row to the bottom edge of the screen
        cell(AccessibilityID.stepDurationCell).tap()

        // ingredients
        for ingredient in step.ingredients {
            addIngredient(ingredient)
        }

        // substeps (Recipe.example has none, so this isn't run at the moment)
        for substep in step.subSteps {
            addIngredientCell.tap()
            app.scrollViews.otherElements.buttons["step"].tap()
            app.scrollViews.otherElements.buttons[substep.formattedName].tap()
            app.cells.staticTexts[substep.name].firstMatch.tap()
            goBack()
            // TODO: test tapping all the substeps
        }

        goBack()

        assertExists(app.staticTexts[step.name])
    }
}
