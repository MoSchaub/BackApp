// SPDX-FileCopyrightText: 2026 Moritz Schaub <moritz@pfaender.net>
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import Foundation
import GRDB
import SQLiteData

/// The image of a recipe. A recipe without an image has none.
///
/// It isn't part of `Recipe`, so that a recipe is read without its image, and so that iCloud sync
/// doesn't upload the image again when something else in the recipe changes.
@Table("RecipeImage")
public struct RecipeImage: Hashable, Codable, Sendable, FetchableRecord, PersistableRecord {

    /// the id of the recipe the image belongs to
    @Column(primaryKey: true)
    public let recipeId: RecordID

    /// the compressed image; nil only if it couldn't be downloaded from iCloud
    public var imageData: Data?

    public init(recipeId: RecordID, imageData: Data?) {
        self.recipeId = recipeId
        self.imageData = imageData
    }
}
