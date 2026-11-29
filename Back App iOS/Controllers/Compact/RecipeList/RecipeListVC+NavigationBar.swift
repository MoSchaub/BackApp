// SPDX-FileCopyrightText: 2024 Moritz Schaub <moritz@pfaender.net>
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import Foundation
import BakingRecipeStrings

extension RecipeListViewController {
    @objc func configureNavigationBar(completion: (() -> Void)? = nil) {
        DispatchQueue.main.async { //force to main thread since ui is updated
            self.title = Strings.recipes
            self.navigationController?.navigationBar.prefersLargeTitles = true
            self.navigationController?.navigationItem.largeTitleDisplayMode = .automatic

            //left / leading
            let settingsButtonItem = UIBarButtonItem(image: UIImage(systemName: "gear"), style: .plain, target: self, action: #selector(self.navigateToSettings))
            settingsButtonItem.accessibilityIdentifier = AccessibilityID.settingsButton
            let editButtonItem = self.editButtonItem
            self.navigationItem.leftBarButtonItems = [settingsButtonItem]

            //trailing
            if #available(iOS 14.0, *) {
                let importAction = UIAction(title: Strings.importFile) { action in
                    self.openImportFilePopover()
                }
                let addAction = UIAction(title: Strings.addRecipe, image: UIImage(systemName: "plus")) { _ in
                    self.presentAddRecipePopover(self.navigationItem.rightBarButtonItem!)
                }
                
                let addButtonItem = UIBarButtonItem(title: Strings.addRecipe, image: UIImage(systemName: "plus"), primaryAction: addAction, menu: UIMenu(children: [addAction, importAction]))
                addButtonItem.accessibilityIdentifier = AccessibilityID.addRecipeButton
                self.navigationItem.rightBarButtonItems = [addButtonItem, .flexible, editButtonItem]
            } else {
                let addButtonItem = UIBarButtonItem(barButtonSystemItem: .add, target: self, action: #selector(self.presentAddRecipePopover))
                addButtonItem.accessibilityIdentifier = AccessibilityID.addRecipeButton
                let importButtonItem = UIBarButtonItem(image: UIImage(systemName: "arrow.down.doc"), style: .plain, target: self, action: #selector(self.openImportFilePopover))
                self.navigationItem.rightBarButtonItems = [addButtonItem, importButtonItem, editButtonItem]
            }
            
            // search
            self.navigationItem.searchController = self.searchController
            if #available(iOS 26.0, *) {
                //enable search 
                self.navigationItem.searchBarPlacementAllowsExternalIntegration = true
            }

            if let completion = completion {
                completion()
            }
        }
    }

    @objc private func navigateToSettings() {
        delegate.navigateToSettings(from: self)
    }

    @objc private func openImportFilePopover() {
        //set the delegate
        self.documentPicker.delegate = self

        // Present the document picker.
        // no deselecting here: in an expanded split view the selected row marks the shown recipe
        self.present(documentPicker, animated: true)
    }

    ///present popover for creating new recipe
    @objc internal func presentAddRecipePopover(_ sender: UIBarButtonItem) {
        delegate.presentNewRecipePopover(from: self)
        //create the vc
        
    }
}

#if DEBUG
extension RecipeListViewController {
    @objc func _test_openImportFilePopover() {
        // Forward to the real implementation so tests can invoke via selector
        self.openImportFilePopover()
    }
}
#endif
