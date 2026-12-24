// SPDX-FileCopyrightText: 2026 Moritz Schaub <moritz@pfaender.net>
//
// SPDX-License-Identifier: AGPL-3.0-or-later

/// Paths of records in a recipe file, e.g. "1en/recipes/0/steps/2".
///
/// The ids of the example recipes are derived from them, so changing the format gives the examples new ids.
public enum RecordPath {

    /// the path of the record at `index` in the list `list` of the record or file at `parent`
    public static func child(of parent: String, in list: String, at index: Int) -> String {
        "\(parent)/\(list)/\(index)"
    }

    /// describes a text that should be the id of a record but isn't
    public static func invalidID(_ string: String) -> String {
        "Invalid UUID string: \(string)"
    }
}
