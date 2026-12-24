// SPDX-FileCopyrightText: 2024 Moritz Schaub <moritz@pfaender.net>
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import Foundation

public class ImageItem: Item {
    public var imageData: Data?
    
    public init(id: String? = nil, imageData: Data?) {
        self.imageData = imageData
        super.init(id: id)
    }
}
