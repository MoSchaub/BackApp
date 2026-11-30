// SPDX-FileCopyrightText: 2024 Moritz Schaub <moritz@pfaender.net>
//
// SPDX-License-Identifier: AGPL-3.0-or-later
//
//  RecipeCell.swift
//
//
//  Created by Moritz Schaub on 05.10.20.
//

import UIKit
import BackAppCore
import BakingRecipeUIFoundation
import BakingRecipeFoundation
import Combine

public class RecipeCell: CustomCell {
    public var name: String
    public var minuteLabel: String
    public var imageData: Data?
    
    lazy var imageAccessory = makeImageAccesory()
    
    public init(name: String, minuteLabel: String, imageData: Data?, reuseIdentifier: String?) {
        self.name = name
        self.minuteLabel = minuteLabel
        self.imageData = imageData
        super.init(style: .subtitle, reuseIdentifier: reuseIdentifier)
        setup()
    }
    
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }
    
    
    
    override func setup() {
        super.setup()
        
        self.textLabel?.text = name
        self.detailTextLabel?.text = minuteLabel
        
        self.accessoryView = imageAccessory
    }

    /// matches the halo focus ring to the row's rounded corners,
    /// by default it is a sharp rectangle (HIG: customize the halo to match contours like rounded corners)
    public override func layoutSubviews() {
        super.layoutSubviews()

        focusEffect = UIFocusHaloEffect(path: focusHaloPath)
    }

    /// outline of the row with the same rounded corners as the row
    var focusHaloPath: UIBezierPath {
        // the inset grouped table only rounds the outer corners of the first and last row of a section
        let corners: [UIRectCorner] = [.topLeft, .topRight, .bottomLeft, .bottomRight]
        let roundedCorners = corners.filter { effectiveRadius(corner: $0) > 0 }
        let radius = roundedCorners.map { effectiveRadius(corner: $0) }.max() ?? 0

        return UIBezierPath(
            roundedRect: bounds,
            byRoundingCorners: UIRectCorner(roundedCorners),
            cornerRadii: CGSize(width: radius, height: radius)
        )
    }
}

private extension RecipeCell {
    func makeImageAccesory() -> UIImageView? {
        guard let imageData = imageData else {
            return nil
        }
        let height = self.bounds.height
        // Decode the photo much smaller than full camera resolution, but large enough for the accessory:
        // this runs from init, before the row knows its height (taller with large Dynamic Type)
        // or its display scale (0 while unspecified, which decoded a single pixel), so assume
        // a generous row height and the largest display scale.
        let thumbnailWidth = max(height, 88) * 1.5
        let maxPixelSize = thumbnailWidth * 3
        guard let image = UIImage.downsampled(from: imageData, maxPixelSize: maxPixelSize) else {
            return nil
        }
        let imageView = UIImageView(frame: CGRect(origin: .zero, size: CGSize(width: height * 1.5, height: height)))
        
        
        imageView.image = image
        imageView.contentMode = .scaleAspectFill
        imageView.clipsToBounds = true
        imageView.layer.cornerRadius = 10.0
        
        return imageView
    }
}

extension UITableViewCell {
    
    var reorderControlImageView: UIImageView? {
        let reorderControl = self.subviews.first { view -> Bool in
            view.classForCoder.description() == "UITableViewCellReorderControl"
        }
        return reorderControl?.subviews.first { view -> Bool in
            view is UIImageView
        } as? UIImageView
    }
}
