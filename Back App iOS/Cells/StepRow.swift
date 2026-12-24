// SPDX-FileCopyrightText: 2024 Moritz Schaub <moritz@pfaender.net>
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import SwiftUI
import BakingRecipeFoundation
import BakingRecipeStrings
import BackAppCore

extension Step {

    private func firstLineHStack(showDate: Bool) -> UIStackView {

        // primary Label with formated name and headline font
        let primparyLabel = UILabel(frame: .zero)
        primparyLabel.attributedText = NSAttributedString(string: formattedName, attributes: [.font: UIFont.preferredFont(forTextStyle: .headline)])
        primparyLabel.textColor = .primaryCellTextColor
        // a long name wraps instead of being cut off next to the date or duration
        primparyLabel.numberOfLines = 0

        // secondary Label
        let secondaryLabel = UILabel(frame: .zero)

        // in the schedule: when and how long the step takes there, which can differ from its normal duration
        let scheduleEntry = showDate ? id.flatMap { BackAppData.shared.schedule(for: recipeId)?.entries[$0] } : nil

        let tempText = self.endTempEnabled ? formattedEndTemp(roomTemp: Standarts.roomTemp) : formattedTemp(roomTemp: Standarts.roomTemp)
        //duration and temp if showing date else only temp
        let secondaryText = (showDate ? scheduledDurationText(scheduleEntry) + ", " : "") + tempText
        secondaryLabel.attributedText = NSAttributedString(string: secondaryText, attributes: [.font: UIFont.preferredFont(forTextStyle: .subheadline)])
        secondaryLabel.textColor = .secondaryCellTextColor //"gray" color
        // the duration and temperature wrap instead of being cut off next to the date
        secondaryLabel.numberOfLines = 0
        if showDate {
            // VoiceOver reads the units in full
            secondaryLabel.accessibilityLabel = scheduledDurationText(scheduleEntry, short: false) + ", " + tempText
        }

        // add primary and secondary Label together in a vertical stack
        let nameTempVStack = UIStackView(arrangedSubviews: [primparyLabel, secondaryLabel])
        nameTempVStack.axis = .vertical
        nameTempVStack.alignment = .leading

        // label in the corner with either date or duration
        let cornerLabel = UILabel(frame: .zero)
        if showDate {
            let startText = BackAppData.shared.formattedStartDate(for: self, with: recipeId)
            let cornerText = NSMutableAttributedString()
            if scheduleEntry?.isInAvoidedTime == true {
                // the step starts in a time to avoid that couldn't be avoided
                if let warning = UIImage(systemName: "exclamationmark.triangle.fill")?.withTintColor(.systemOrange, renderingMode: .alwaysOriginal) {
                    cornerText.append(NSAttributedString(attachment: NSTextAttachment(image: warning)))
                    cornerText.append(NSAttributedString(string: " "))
                }
                cornerLabel.accessibilityLabel = Strings.startsInAvoidedTime(startText)
            }
            cornerText.append(NSAttributedString(string: startText, attributes: [.font: UIFont.preferredFont(forTextStyle: .body)]))
            cornerLabel.attributedText = cornerText
            cornerLabel.textColor = .primaryCellTextColor
        } else {
            // the range for a flexible duration, e.g. "2h – 3h"
            cornerLabel.attributedText = NSAttributedString(string: shortFormattedDurationRange, attributes: [.font:UIFont.preferredFont(forTextStyle: .subheadline)])
            cornerLabel.textColor = .secondaryCellTextColor
            // VoiceOver reads the units in full
            cornerLabel.accessibilityLabel = formattedDurationRange
        }
        cornerLabel.setContentCompressionResistancePriority(.required, for: .horizontal)
        cornerLabel.setContentHuggingPriority(.required, for: .horizontal)

        let hstack = UIStackView(arrangedSubviews: [nameTempVStack, cornerLabel])
        hstack.axis = .horizontal
        hstack.alignment = .center
        hstack.spacing = 8
        if UITraitCollection.current.preferredContentSizeCategory.isAccessibilityCategory {
            // with very large text there is no space for both next to each other
            hstack.axis = .vertical
            hstack.alignment = .leading
            cornerLabel.numberOfLines = 0
            cornerLabel.setContentCompressionResistancePriority(.defaultHigh, for: .horizontal)
        }

        return hstack
    }

    /// the duration the step takes in the schedule, marked if it differs from its normal duration
    /// - Parameter short: whether an adjusted duration has short units, since the mark needs space too
    private func scheduledDurationText(_ entry: Schedule.Entry?, short: Bool = true) -> String {
        guard let entry, entry.isAdjusted else { return formattedDuration }
        let minutes = entry.duration.wholeMinutes
        return Strings.adjustedDuration(short ? minutes.shortFormattedDuration : minutes.formattedDuration)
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
