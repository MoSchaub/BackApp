// SPDX-FileCopyrightText: 2024 Moritz Schaub <moritz@pfaender.net>
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import SwiftUI
import BakingRecipeFoundation
import BackAppCore

extension Step {

    private func firstLineHStack(showDate: Bool) -> UIStackView {

        // primary Label with formated name and headline font
        let primparyLabel = UILabel(frame: .zero)
        primparyLabel.attributedText = NSAttributedString(string: formattedName, attributes: [.font: UIFont.preferredFont(forTextStyle: .headline)])
        primparyLabel.textColor = .primaryCellTextColor

        // secondary Label
        let secondaryLabel = UILabel(frame: .zero)

        let tempText = self.endTempEnabled ? formattedEndTemp(roomTemp: Standarts.roomTemp) : formattedTemp(roomTemp: Standarts.roomTemp)
        //duration and temp if showing date else only temp
        let secondaryText = (showDate ? formattedDuration + ", " : "") + tempText
        secondaryLabel.attributedText = NSAttributedString(string: secondaryText, attributes: [.font: UIFont.preferredFont(forTextStyle: .subheadline)])
        secondaryLabel.textColor = .secondaryCellTextColor //"gray" color

        // add primary and secondary Label together in a vertical stack
        let nameTempVStack = UIStackView(arrangedSubviews: [primparyLabel, secondaryLabel])
        nameTempVStack.axis = .vertical
        nameTempVStack.alignment = .leading

        // label in the corner with either date or duration
        let cornerLabel = UILabel(frame: .zero)
        if showDate {
            cornerLabel.attributedText = NSAttributedString(string: BackAppData.shared.formattedStartDate(for: self, with: recipeId), attributes: [.font: UIFont.preferredFont(forTextStyle: .body)])
            cornerLabel.textColor = .primaryCellTextColor
        } else {
            cornerLabel.attributedText = NSAttributedString(string: formattedDuration, attributes: [.font:UIFont.preferredFont(forTextStyle: .subheadline)])
            cornerLabel.textColor = .secondaryCellTextColor
        }

        let hstack = UIStackView(arrangedSubviews: [nameTempVStack, cornerLabel])
        hstack.axis = .horizontal
        hstack.alignment = .center

        return hstack
    }

    /// vertical stack view for the step in recipe detail
    /// - Parameter scaleFactor: the scalefactor for the amount, This determines wether it shows the date or the duration in the corner and wether there is spacing between the ingredients
    /// - Parameter editing: whether to show the notes label 
    func vstack(scaleFactor: Double? = nil, editing: Bool = false) -> UIStackView {
        let rows = StepRows(step: self, reader: BackAppData.shared.databaseReader, scaleFactor: scaleFactor ?? 1)
        return vstack(rows: rows, showDate: scaleFactor != nil, editing: editing)
    }

    /// vertical stack view for the step in recipe detail from rows read with the recipe, without reading the database
    func vstack(rows: StepRows) -> UIStackView {
        vstack(rows: rows, showDate: false, editing: false)
    }

    private func vstack(rows: StepRows, showDate: Bool, editing: Bool) -> UIStackView {
        var subviews = [UIView]()

        //first line
        subviews.append(firstLineHStack(showDate: showDate))
        subviews.append(contentsOf: rows.ingredients.enumerated().map { (index, row) in
            stepSubRow(formattedName: row.name, tempText: row.tempText, amountText: row.amountText, even: index % 2 == 0)
        })
        // the substep rows continue the alternating colors of the ingredient rows
        subviews.append(contentsOf: rows.substeps.enumerated().map { (index, row) in
            stepSubRow(formattedName: row.name, tempText: row.tempText, amountText: row.amountText,
                       even: (index % 2 == 0) != rows.hasOddIngredientCount)
        })

        if !editing && !notes.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            let notesLabel = UILabel(frame: .zero)
            notesLabel.attributedText = NSAttributedString(string: notes.trimmingCharacters(in: .whitespacesAndNewlines), attributes: [.font : UIFont.preferredFont(forTextStyle: .subheadline)])
            notesLabel.textColor = .primaryCellTextColor
            notesLabel.numberOfLines = 0 //to make it autogrow

            subviews.append(notesLabel)
        }

        let totalVStack = UIStackView(arrangedSubviews: subviews)
        totalVStack.axis = .vertical
        totalVStack.spacing = showDate ? 5 : 0
        return totalVStack
    }

}
