// SPDX-FileCopyrightText: 2026 Moritz Schaub <moritz@pfaender.net>
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import Testing
import UIKit
import BakingRecipeUIFoundation
@testable import Back_App

/// The focus halo of a recipe row matches the row's rounded corners
/// and the selected row stays readable and distinguishable from the other rows.
@MainActor
struct RecipeCellTests {

    private let size = CGSize(width: 288, height: 62)
    private let radius: CGFloat = 26

    private func makeCell() -> RecipeCell {
        let cell = RecipeCell(name: "Recipe", minuteLabel: "2 steps", imageData: nil, reuseIdentifier: nil)
        cell.frame = CGRect(origin: .zero, size: size)
        return cell
    }

    // points just inside the corners of the row, outside of a rounded corner but inside a square one
    private var topCorners: [CGPoint] { [CGPoint(x: 1, y: 1), CGPoint(x: size.width - 1, y: 1)] }
    private var bottomCorners: [CGPoint] { [CGPoint(x: 1, y: size.height - 1), CGPoint(x: size.width - 1, y: size.height - 1)] }

    // MARK: - Focus halo

    @Test func haloIsAppliedOnLayout() {
        let cell = makeCell()
        cell.layoutIfNeeded()

        #expect(cell.focusEffect is UIFocusHaloEffect)
    }

    @Test func haloCoversTheWholeRow() {
        let path = makeCell().focusHaloPath

        #expect(path.bounds == CGRect(origin: .zero, size: size))
    }

    @Test func haloOfAMiddleRowIsSquare() {
        let path = makeCell().focusHaloPath

        for point in topCorners + bottomCorners {
            #expect(path.contains(point), "corner at \(point) should be square")
        }
    }

    @available(iOS 26.0, *)
    @Test func haloOfTheFirstRowRoundsTheTopCorners() {
        let cell = makeCell()
        cell.cornerConfiguration = .corners(
            topLeftRadius: .fixed(radius), topRightRadius: .fixed(radius),
            bottomLeftRadius: nil, bottomRightRadius: nil
        )
        let path = cell.focusHaloPath

        for point in topCorners {
            #expect(path.contains(point) == false, "corner at \(point) should be rounded")
        }
        for point in bottomCorners {
            #expect(path.contains(point), "corner at \(point) should be square")
        }
    }

    @available(iOS 26.0, *)
    @Test func haloOfTheLastRowRoundsTheBottomCorners() {
        let cell = makeCell()
        cell.cornerConfiguration = .corners(
            topLeftRadius: nil, topRightRadius: nil,
            bottomLeftRadius: .fixed(radius), bottomRightRadius: .fixed(radius)
        )
        let path = cell.focusHaloPath

        for point in topCorners {
            #expect(path.contains(point), "corner at \(point) should be square")
        }
        for point in bottomCorners {
            #expect(path.contains(point) == false, "corner at \(point) should be rounded")
        }
    }

    @available(iOS 26.0, *)
    @Test func haloOfASingleRowRoundsAllCorners() {
        let cell = makeCell()
        cell.cornerConfiguration = .corners(radius: .fixed(radius))
        let path = cell.focusHaloPath

        for point in topCorners + bottomCorners {
            #expect(path.contains(point) == false, "corner at \(point) should be rounded")
        }
    }

    /// the corners come from the inset grouped table, not from the cell itself
    @Test func haloFollowsTheCornersOfAnInsetGroupedTable() async throws {
        let dataSource = RecipeCellDataSource(rowCount: 3)
        let tableViewController = UITableViewController(style: .insetGrouped)
        let tableView = tableViewController.tableView!
        tableView.dataSource = dataSource

        let window = UIWindow(frame: UIScreen.main.bounds)
        window.rootViewController = tableViewController
        window.makeKeyAndVisible()
        tableView.layoutIfNeeded()

        func cell(atRow row: Int) throws -> RecipeCell {
            try #require(tableView.cellForRow(at: IndexPath(row: row, section: 0)) as? RecipeCell)
        }

        // the table applies the corners of its rows after it laid them out
        try await HostSceneTests.waitUntil {
            let firstCell = tableView.cellForRow(at: IndexPath(row: 0, section: 0)) as? RecipeCell
            return (firstCell?.effectiveRadius(corner: .topLeft) ?? 0) > 0
        }

        func corners(ofRow row: Int) throws -> (top: Bool, bottom: Bool) {
            let cell = try cell(atRow: row)
            cell.layoutIfNeeded()
            let path = cell.focusHaloPath
            let topLeft = CGPoint(x: 1, y: 1)
            let bottomLeft = CGPoint(x: 1, y: cell.bounds.height - 1)
            return (top: path.contains(topLeft) == false, bottom: path.contains(bottomLeft) == false)
        }

        let first = try corners(ofRow: 0)
        #expect(first.top && first.bottom == false, "first row should only round its top corners")
        let middle = try corners(ofRow: 1)
        #expect(middle.top == false && middle.bottom == false, "middle row should be square")
        let last = try corners(ofRow: 2)
        #expect(last.top == false && last.bottom, "last row should only round its bottom corners")
    }

    // MARK: - Photo

    @Test func photoIsDecodedInTheBackgroundAndCached() async throws {
        let photo = try RecipeDetailPerformanceTests.examplePhoto()
        RecipeCell.removeCachedThumbnails()

        let cell = RecipeCell(name: "Recipe", minuteLabel: "", imageData: photo, reuseIdentifier: nil)
        let imageView = try #require(cell.accessoryView as? UIImageView)
        // the row is created without decoding the photo on the main queue, the thumbnail is set from there later
        #expect(imageView.image == nil)
        try await HostSceneTests.waitUntil { imageView.image != nil }
        #expect(imageView.image != nil)

        // the row for the same photo after the list reloaded shows it right away
        let secondCell = RecipeCell(name: "Recipe", minuteLabel: "", imageData: photo, reuseIdentifier: nil)
        #expect((secondCell.accessoryView as? UIImageView)?.image === imageView.image)
    }

    // MARK: - Selected text color

    @Test func labelsKeepTheirColorWhileSelected() throws {
        let cell = makeCell()
        let textLabel = try #require(cell.textLabel)
        let detailTextLabel = try #require(cell.detailTextLabel)

        #expect(textLabel.highlightedTextColor == UIColor.primaryCellTextColor)
        #expect(detailTextLabel.highlightedTextColor == UIColor.secondaryCellTextColor)

        cell.setSelected(true, animated: false)
        #expect(textLabel.isHighlighted)
        #expect(textLabel.highlightedTextColor == textLabel.textColor)
        #expect(detailTextLabel.highlightedTextColor == detailTextLabel.textColor)
    }

    // MARK: - Selected background contrast

    @Test(arguments: [UIUserInterfaceStyle.light, .dark])
    func selectedBackgroundStandsOutFromTheRows(style: UIUserInterfaceStyle) throws {
        let traits = UITraitCollection(userInterfaceStyle: style)
        let row = try #require(UIColor.cellBackgroundColor).resolvedColor(with: traits)
        let selected = try #require(UIColor.selectedCellBackgroundColor).resolvedColor(with: traits)

        // the previous selected color only had a ratio of about 1.3 to the row
        #expect(contrastRatio(row, selected) >= 1.8)
    }

    @Test(arguments: [UIUserInterfaceStyle.light, .dark])
    func textIsReadableOnTheSelectedBackground(style: UIUserInterfaceStyle) throws {
        let traits = UITraitCollection(userInterfaceStyle: style)
        let selected = try #require(UIColor.selectedCellBackgroundColor).resolvedColor(with: traits)
        let text = try #require(UIColor.primaryCellTextColor).resolvedColor(with: traits)

        // WCAG AA for normal text
        #expect(contrastRatio(text, selected) >= 4.5)
    }
}

// MARK: - Helpers

/// shows a single section of recipe rows
private final class RecipeCellDataSource: NSObject, UITableViewDataSource {
    let rowCount: Int

    init(rowCount: Int) {
        self.rowCount = rowCount
    }

    func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        rowCount
    }

    func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        RecipeCell(name: "Recipe \(indexPath.row)", minuteLabel: "", imageData: nil, reuseIdentifier: nil)
    }
}

/// WCAG contrast ratio of two opaque colors, from 1 (same) to 21 (black on white)
private func contrastRatio(_ first: UIColor, _ second: UIColor) -> CGFloat {
    let luminances = [first, second].map(relativeLuminance).sorted()
    return (luminances[1] + 0.05) / (luminances[0] + 0.05)
}

private func relativeLuminance(of color: UIColor) -> CGFloat {
    var red: CGFloat = 0, green: CGFloat = 0, blue: CGFloat = 0, alpha: CGFloat = 0
    color.getRed(&red, green: &green, blue: &blue, alpha: &alpha)

    func linear(_ component: CGFloat) -> CGFloat {
        component <= 0.03928 ? component / 12.92 : pow((component + 0.055) / 1.055, 2.4)
    }
    return 0.2126 * linear(red) + 0.7152 * linear(green) + 0.0722 * linear(blue)
}
