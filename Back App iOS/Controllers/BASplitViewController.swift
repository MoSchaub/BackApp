// SPDX-FileCopyrightText: 2024 Moritz Schaub <moritz@pfaender.net>
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import Foundation

class BASplitViewController: UISplitViewController {

    override func viewDidLoad() {
        super.viewDidLoad()

        // the list rebuilds its navigation bar and selection when the split view collapses or expands,
        // e.g. when folding or unfolding the iPhone Duo. Registering keeps UIKit's own trait handling intact,
        // unlike overriding the deprecated traitCollectionDidChange without calling super.
        registerForTraitChanges([UITraitHorizontalSizeClass.self]) { (self: Self, previousTraitCollection: UITraitCollection) in
            guard self.traitCollection.horizontalSizeClass != previousTraitCollection.horizontalSizeClass else { return }
            NotificationCenter.default.post(name: .horizontalSizeClassDidChange, object: nil)
        }
    }
}
