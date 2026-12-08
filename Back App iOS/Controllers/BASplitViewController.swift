// SPDX-FileCopyrightText: 2024 Moritz Schaub <moritz@pfaender.net>
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import Foundation

class BASplitViewController: UISplitViewController {

    override func viewDidLoad() {
        super.viewDidLoad()

        // the list rebuilds its navigation bar and selection when the split view collapses or expands,
        // e.g. when folding or unfolding the iPhone Duo. Registering keeps UIKit's own trait handling intact.
        registerForTraitChanges([UITraitHorizontalSizeClass.self]) { (self: Self, previousTraitCollection: UITraitCollection) in
            self.horizontalSizeClassMayHaveChanged(from: previousTraitCollection)
        }
    }

    private func horizontalSizeClassMayHaveChanged(from previousTraitCollection: UITraitCollection) {
        guard traitCollection.horizontalSizeClass != previousTraitCollection.horizontalSizeClass else { return }
        NotificationCenter.default.post(name: .horizontalSizeClassDidChange, object: nil)
    }
}
