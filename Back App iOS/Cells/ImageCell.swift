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
    private static let cache: NSCache<NSString, UIImage> = {
        let cache = NSCache<NSString, UIImage>()
        // a decoded 2048 pixel photo takes about 16 MB, so this keeps a few
        cache.totalCostLimit = 64 * 1024 * 1024
        return cache
    }()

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

    /// shows the photo; an own image view instead of the cell's built-in one, which the cell only lays out
    /// when it has an image, so a photo that arrives after the first layout wouldn't show
    let photoView = UIImageView()

    public init(reuseIdentifier: String?, data: Data?) {
        super.init(style: .default, reuseIdentifier: reuseIdentifier)
        photoView.clipsToBounds = true
        contentView.addSubview(photoView)
        photoView.fillSuperview()
        NSLayoutConstraint.activate([contentView.heightAnchor.constraint(equalToConstant: 250)])

        guard let data else {
            photoView.image = Images.largePhoto
            photoView.tintColor = .primaryCellTextColor
            photoView.contentMode = .scaleAspectFit
            return
        }
        photoView.contentMode = .scaleAspectFill
        let key = Self.cacheKey(for: data)
        if let image = Self.cache.object(forKey: key) {
            photoView.image = image
            return
        }
        // decoding a camera photo takes tens of milliseconds on a device,
        // so the screen opens without waiting for it and the photo fades in
        Task { @MainActor [weak self] in
            let image = await Self.decodedImage(from: data, key: key)
            guard let photoView = self?.photoView else { return }
            UIView.transition(with: photoView, duration: 0.2, options: .transitionCrossDissolve) {
                photoView.image = image
            }
        }
    }

    /// decodes and caches the photo off the main actor; only Sendable values cross over, not the cell
    private static func decodedImage(from data: Data, key: NSString) async -> UIImage {
        await Task.detached(priority: .userInitiated) {
            // big enough for the full width of an iPad, without decoding a full camera resolution photo
            let image = UIImage.downsampled(from: data, maxPixelSize: 2048) ?? Images.largePhoto
            let cost = image.cgImage.map { $0.bytesPerRow * $0.height } ?? 0
            Self.cache.setObject(image, forKey: key, cost: cost)
            return image
        }.value
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

}
