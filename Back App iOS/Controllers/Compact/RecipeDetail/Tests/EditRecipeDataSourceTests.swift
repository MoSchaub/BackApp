// SPDX-FileCopyrightText: 2026 Moritz Schaub <moritz@pfaender.net>
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import Foundation
import Testing
import GRDB
@testable import Back_App
@preconcurrency @testable import BackAppCore
import BakingRecipeFoundation
import BakingRecipeStrings

/// Moving a step row must rebuild the edit recipe table from the database,
/// otherwise the snapshot keeps the old order and substeps don't follow their superstep.
///
/// Uses its own in-memory database: the other app tests reset the shared database
/// with `BackAppData.shared(includeTestingRecipe:)` while this test waits for the move.
@MainActor
struct EditRecipeDataSourceTests {

    let appData: BackAppData
    let recipeId: Int64
    let sut: EditRecipeViewController

    /// recipe with the steps "Vorteig", "Hauptteig" and "Sauerteig" (substep of "Hauptteig"),
    /// so the table shows `["Vorteig", "Sauerteig", "Hauptteig"]`
    init() throws {
        appData = try BackAppData(DatabaseQueue())

        var recipe = Recipe(name: "Reorder", number: 0)
        appData.insert(&recipe)
        recipeId = try #require(recipe.id)

        var vorteig = Step(name: "Vorteig", recipeId: recipeId, number: 0)
        appData.insert(&vorteig)
        var hauptteig = Step(name: "Hauptteig", recipeId: recipeId, number: 1)
        appData.insert(&hauptteig)
        var sauerteig = Step(name: "Sauerteig", recipeId: recipeId, number: 2)
        sauerteig.superStepId = hauptteig.id
        appData.insert(&sauerteig)

        sut = EditRecipeViewController(recipeId: recipeId, creating: false, appData: appData)
        sut.beginAppearanceTransition(true, animated: false)
    }

    /// names of the step rows currently in the table
    private var displayedSteps: [String] {
        sut.dataSource.snapshot().itemIdentifiers(inSection: .steps).compactMap { ($0 as? StepItem)?.step.formattedName }
    }

    /// names of the steps in the order they are stored in the database
    private var storedSteps: [String] {
        appData.reorderedSteps(for: recipeId).map(\.formattedName)
    }

    private var stepsSection: Int {
        get throws { try #require(RecipeDetailSection.allCases.firstIndex(of: .steps)) }
    }

    /// ids of all rows that are not steps, including the add step row
    private var otherRowIds: [Int] {
        let snapshot = sut.dataSource.snapshot()
        return snapshot.sectionIdentifiers.flatMap { snapshot.itemIdentifiers(inSection: $0) }
            .filter { !($0 is StepItem) }
            .map(\.id)
    }

    /// moves a row like UIKit does after a drag, without waiting for the stored order
    private func startMove(from source: Int, to destination: Int) throws {
        let section = try stepsSection
        sut.dataSource.tableView(sut.tableView, moveRowAt: IndexPath(row: source, section: section), to: IndexPath(row: destination, section: section))
    }

    private func waitUntil(timeout: TimeInterval = 3, _ condition: () -> Bool) async throws {
        let deadline = Date().addingTimeInterval(timeout)
        while condition() == false, Date() < deadline {
            try await Task.sleep(nanoseconds: 50_000_000)
        }
    }

    /// moves a row and waits for the table to show `expected`
    private func moveRow(from source: Int, to destination: Int, expecting expected: [String]) async throws {
        try startMove(from: source, to: destination)
        try await waitUntil { displayedSteps == expected }
    }

    /// expects the table to still be in edit mode
    private func expectEditing(sourceLocation: SourceLocation = #_sourceLocation) {
        #expect(sut.isEditing, sourceLocation: sourceLocation)
        #expect(sut.tableView.isEditing, sourceLocation: sourceLocation)
    }

    @Test
    func movingRowRefreshesSnapshot() async throws {
        sut.setEditing(true, animated: false)
        let otherRows = otherRowIds
        #expect(displayedSteps == ["Vorteig", "Sauerteig", "Hauptteig"])

        // dragging the superstep to the top takes its substep along
        try await moveRow(from: 2, to: 0, expecting: ["Sauerteig", "Hauptteig", "Vorteig"])

        #expect(displayedSteps == ["Sauerteig", "Hauptteig", "Vorteig"])
        #expect(displayedSteps == storedSteps)
        // only the step rows changed, the other rows were not replaced
        #expect(otherRowIds == otherRows)
        expectEditing()
    }

    @Test
    func secondMoveUsesRefreshedRows() async throws {
        sut.setEditing(true, animated: false)
        try await moveRow(from: 2, to: 0, expecting: ["Sauerteig", "Hauptteig", "Vorteig"])
        #expect(displayedSteps == ["Sauerteig", "Hauptteig", "Vorteig"])
        expectEditing()

        // the rows of the refreshed table must point at the right steps again
        try await moveRow(from: 2, to: 0, expecting: ["Vorteig", "Sauerteig", "Hauptteig"])

        #expect(displayedSteps == ["Vorteig", "Sauerteig", "Hauptteig"])
        #expect(displayedSteps == storedSteps)
        expectEditing()
    }

    /// moving a top-level step without substeps shows the stored order
    @Test
    func plainSwapShowsStoredOrder() async throws {
        sut.setEditing(true, animated: false)

        try await moveRow(from: 0, to: 2, expecting: ["Sauerteig", "Hauptteig", "Vorteig"])

        #expect(displayedSteps == ["Sauerteig", "Hauptteig", "Vorteig"])
        #expect(displayedSteps == storedSteps)
        expectEditing()
    }

    @Test
    func rejectedMoveKeepsTableAndEditMode() throws {
        sut.setEditing(true, animated: false)
        let otherRows = otherRowIds

        // row 3 is the add step row
        try startMove(from: 0, to: 3)

        #expect(displayedSteps == ["Vorteig", "Sauerteig", "Hauptteig"])
        #expect(storedSteps == ["Vorteig", "Sauerteig", "Hauptteig"])
        #expect(otherRowIds == otherRows)
        expectEditing()
    }

    @Test
    func moveTargetIsClampedToSteps() throws {
        let section = try stepsSection
        let source = IndexPath(row: 0, section: section)
        func target(_ proposed: IndexPath) -> IndexPath {
            sut.tableView(sut.tableView, targetIndexPathForMoveFromRowAt: source, toProposedIndexPath: proposed)
        }

        // the add step row
        #expect(target(IndexPath(row: 3, section: section)) == IndexPath(row: 2, section: section))
        // sections above and below the steps
        #expect(target(IndexPath(row: 0, section: section - 1)) == IndexPath(row: 0, section: section))
        #expect(target(IndexPath(row: 0, section: section + 1)) == IndexPath(row: 2, section: section))
        // step rows stay as proposed
        #expect(target(IndexPath(row: 1, section: section)) == IndexPath(row: 1, section: section))
    }

    @Test
    func addStepRowIsDisabledWhileEditing() throws {
        let addStepRow = IndexPath(row: 3, section: try stepsSection)

        sut.setEditing(true, animated: false)
        let editingCell = sut.dataSource.tableView(sut.tableView, cellForRowAt: addStepRow)
        #expect(editingCell.accessibilityIdentifier == AccessibilityID.addStepCell)
        #expect(editingCell.accessoryType == .none)
        #expect(editingCell.accessibilityTraits.contains(.notEnabled))

        sut.setEditing(false, animated: false)
        let cell = sut.dataSource.tableView(sut.tableView, cellForRowAt: addStepRow)
        #expect(cell.accessoryType == .disclosureIndicator)
        #expect(!cell.accessibilityTraits.contains(.notEnabled))
    }

    @Test
    func editModeEndsWhenScreenDisappears() {
        sut.endAppearanceTransition()
        sut.setEditing(true, animated: false)

        sut.beginAppearanceTransition(false, animated: false)
        sut.endAppearanceTransition()

        #expect(!sut.isEditing)
        #expect(!sut.tableView.isEditing)
    }

    /// the reorder control uses the theme's secondary cell text color, the system gray is barely visible
    @Test
    func reorderControlUsesThemeColor() throws {
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 400, height: 2000))
        window.rootViewController = sut
        window.makeKeyAndVisible()
        defer { window.isHidden = true }

        sut.setEditing(true, animated: false)
        sut.tableView.layoutIfNeeded()

        let cell = try #require(sut.tableView.cellForRow(at: IndexPath(row: 0, section: try stepsSection)))
        cell.layoutIfNeeded()
        let reorderControl = try #require(cell.reorderControlImageView)
        #expect(reorderControl.image?.renderingMode == .alwaysTemplate)

        // UIKit may wrap the tint in an adjusted variant of the theme color, so check the outcome instead:
        // in light mode the cells are blue, the handle has to be light to be visible (the system gray is dark)
        var red: CGFloat = 0, green: CGFloat = 0, blue: CGFloat = 0, alpha: CGFloat = 0
        reorderControl.tintColor.resolvedColor(with: UITraitCollection(userInterfaceStyle: .light))
            .getRed(&red, green: &green, blue: &blue, alpha: &alpha)
        #expect((red + green + blue) / 3 > 0.6, "the reorder control is too dark for the blue cell background")
    }
}
