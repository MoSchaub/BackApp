// SPDX-FileCopyrightText: 2024 Moritz Schaub <moritz@pfaender.net>
//
// SPDX-License-Identifier: AGPL-3.0-or-later
//
//  ImageCell.swift
//  
//
//  Created by Moritz Schaub on 06.10.20.
//

import UIKit
import BakingRecipeUIFoundation

public class ImageCell: CustomCell {

    /// decoded photos by their data, so opening a recipe again or updating its screen shows the photo right away
    private static let cache = NSCache<NSString, UIImage>()

    /// a key for the photo's data that is cheap to compute: its size and its last bytes,
    /// which are compressed image data and differ between photos
    static func cacheKey(for data: Data) -> NSString {
        var hasher = Hasher()
        hasher.combine(data.suffix(4096))
        return "\(data.count)-\(hasher.finalize())" as NSString
    }

    static func removeCachedImages() {
        cache.removeAllObjects()
    }

    public init(reuseIdentifier: String?, data: Data?) {
        super.init(style: .default, reuseIdentifier: reuseIdentifier)
        guard let imageView = self.imageView else { return }
        if let data = data {
            imageView.contentMode = .scaleAspectFill
            let key = Self.cacheKey(for: data)
            if let image = Self.cache.object(forKey: key) {
                imageView.image = image
            } else {
                // decoding a camera photo takes tens of milliseconds on a device,
                // so the screen opens without waiting for it and the photo fades in
                DispatchQueue.global(qos: .userInitiated).async { [weak self] in
                    // big enough for the full width of an iPad, without decoding a full camera resolution photo
                    let image = UIImage.downsampled(from: data, maxPixelSize: 2048) ?? Images.largePhoto
                    Self.cache.setObject(image, forKey: key)
                    DispatchQueue.main.async {
                        guard let self, let imageView = self.imageView else { return }
                        UIView.transition(with: imageView, duration: 0.2, options: .transitionCrossDissolve) {
                            imageView.image = image
                        }
                    }
                }
            }
        } else {
            imageView.image = Images.largePhoto
            imageView.tintColor = .primaryCellTextColor
            imageView.contentMode = .scaleAspectFit
        }
        NSLayoutConstraint.activate([contentView.heightAnchor.constraint(equalToConstant: 250)])
        imageView.fillSuperview()
    }
    
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }
    
}

