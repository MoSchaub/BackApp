// SPDX-FileCopyrightText: 2024 Moritz Schaub <moritz@pfaender.net>
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import Foundation
import BakingRecipeStrings

extension RecipeListViewController {

    /// Whether the list is shown as the sidebar of the split view (iPad, unfolded iPhone Duo).
    ///
    /// Uses `isCollapsed` like the rest of the list, so the bar can't disagree with the shown recipe's selection.
    var usesSidebarNavigationBar: Bool {
        !(splitViewController?.isCollapsed ?? true)
    }

    @objc func configureNavigationBar(completion: (() -> Void)? = nil) {
        DispatchQueue.main.async { //force to main thread since ui is updated
            self.title = Strings.recipes
            self.navigationController?.navigationBar.prefersLargeTitles = true
            self.navigationItem.largeTitleDisplayMode = .automatic

            let addButtonItem = self.makeAddButtonItem()

            // the same buttons in the sidebar as on iPhone, so the gear stays in place when
            // the iPhone Duo folds or unfolds (HIG: keep controls consistent across device poses)
            //left / leading
            self.navigationItem.leftBarButtonItems = [self.makeSettingsButtonItem()]

            //trailing
            // while editing, the system Done item ends editing
            let editItem = self.isEditing ? self.editButtonItem : self.makeEditButtonItem()
            self.navigationItem.rightBarButtonItems = [addButtonItem, .flexible, editItem]

            // search
            self.navigationItem.searchController = self.searchController
            // The search filters this list, so keep it in the sidebar (HIG: "Include search at the top of
            // the sidebar when filtering content or navigation there"). Allowing external integration
            // let the split view move it to the empty detail column, where it wasn't shown at all.
            // Without the sidebar it stays in the toolbar at the bottom (iPhone, folded iPhone Duo).
            if #available(iOS 26.0, *) {
                self.navigationItem.searchBarPlacementAllowsExternalIntegration = !self.usesSidebarNavigationBar
            }

            if let completion = completion {
                completion()
            }
        }
    }

    private func makeSettingsButtonItem() -> UIBarButtonItem {
        let settingsButtonItem = UIBarButtonItem(image: UIImage(systemName: "gear"), style: .plain, target: self, action: #selector(self.navigateToSettings))
        settingsButtonItem.title = Strings.settings
        settingsButtonItem.accessibilityIdentifier = AccessibilityID.settingsButton
        return settingsButtonItem
    }

    /// The pencil that starts editing the list.
    ///
    /// A symbol instead of the text-only system Edit item, which stays in a horizontal bar
    /// instead of moving into the vertical bar on iPhone Duo.
    private func makeEditButtonItem() -> UIBarButtonItem {
        let editButtonItem = UIBarButtonItem(image: UIImage(systemName: "pencil"), style: .plain, target: self, action: #selector(self.startEditing))
        editButtonItem.title = Strings.EditButton_Edit
        editButtonItem.isEnabled = self.editButtonItem.isEnabled
        editButtonItem.accessibilityIdentifier = AccessibilityID.editRecipeListAction
        return editButtonItem
    }

    @objc private func startEditing() {
        setEditing(true, animated: true)
    }

    /// The + button, which adds a recipe and offers importing one from a file in its menu.
    ///
    /// The bar is rebuilt often (editing, size changes, list updates), so the actions only capture the list weakly.
    private func makeAddButtonItem() -> UIBarButtonItem {
        let importAction = UIAction(title: Strings.importFile) { [weak self] _ in
            self?.openImportFilePopover()
        }
        let addAction = UIAction(title: Strings.addRecipe, image: UIImage(systemName: "plus")) { [weak self] _ in
            self?.addRecipe()
        }
        let addButtonItem = UIBarButtonItem(title: Strings.addRecipe, image: UIImage(systemName: "plus"), primaryAction: addAction, menu: UIMenu(children: [addAction, importAction]))
        addButtonItem.accessibilityIdentifier = AccessibilityID.addRecipeButton
        return addButtonItem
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

    /// creates a new recipe and opens its editor
    internal func addRecipe() {
        delegate.showNewRecipe(from: self)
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
