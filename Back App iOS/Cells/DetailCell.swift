// SPDX-FileCopyrightText: 2024 Moritz Schaub <moritz@pfaender.net>
//
// SPDX-License-Identifier: AGPL-3.0-or-later
//
//  DetailCell.swift
//  
//
//  Created by Moritz Schaub on 05.10.20.
//

import UIKit

public class DetailCell: CustomCell {
    
    /// the color of the chevron
    internal var indicatorColor: UIColor? { .baTintBackgroundColor }
    
    override public init(style: UITableViewCell.CellStyle, reuseIdentifier: String?) {
        super.init(style: .value1, reuseIdentifier: reuseIdentifier)
    }

    public override init(text: String, reuseIdentifier: String) {
        super.init(style: .value1, reuseIdentifier: reuseIdentifier)
        self.textLabel?.text = text
        self.setup()
    }
    
    required init?(coder: NSCoder) {
        super.init(coder: coder)
    }
    
    override func setup() {
        super.setup()
        self.accessoryType = .disclosureIndicator
        self.detailTextLabel?.textColor = .secondaryCellTextColor
    }
    
    public override func layoutSubviews() {
        super.layoutSubviews()
        
        if let indicatorButton = self.allSubviews.compactMap({ $0 as? UIButton }).last {
            let image = indicatorButton.backgroundImage(for: .normal)?.withRenderingMode(.alwaysTemplate)
            indicatorButton.setBackgroundImage(image, for: .normal)
            indicatorButton.tintColor = indicatorColor
        }
    }
}

/// The row that starts a recipe, in the accent color so it stands out from the recipe's other rows.
public final class StartRecipeCell: DetailCell {
    
    override var normalBackgroundColor: UIColor? { .baTintColor }
    
    // the usual chevron has nearly the same color as this background
    override var indicatorColor: UIColor? { .primaryCellTextColor }
    
    override func setup() {
        super.setup()
        accessibilityTraits.insert(.button)
    }
}
