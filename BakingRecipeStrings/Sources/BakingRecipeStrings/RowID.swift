// SPDX-FileCopyrightText: 2026 Moritz Schaub <moritz@pfaender.net>
//
// SPDX-License-Identifier: AGPL-3.0-or-later

/// Ids of table rows, which tell the rows of a diffable data source apart.
///
/// These are identifiers, not user-facing text, so they are not localized.
public enum RowID {

    // MARK: Recipe detail screen, the rows that aren't steps

    public static let image = "image"
    public static let startRecipe = "startRecipe"
    public static let infoStrip = "infoStrip"
    public static let times = "times"
    public static let info = "info"

    // MARK: Records

    /// The id of a record's row. It contains the record's type, because records of different types
    /// can have the same id and be shown in one table, e.g. a step's ingredients and substeps.
    public static func record<Record>(_ recordId: some CustomStringConvertible, of type: Record.Type) -> String {
        "\(type)-\(recordId)"
    }
}
