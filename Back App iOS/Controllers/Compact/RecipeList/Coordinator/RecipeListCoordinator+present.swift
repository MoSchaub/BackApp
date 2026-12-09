// Copyright © 2022 Moritz Schaub. All rights reserved.
// SPDX-FileCopyrightText: 2024 Moritz Schaub <moritz@pfaender.net>
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import SwiftUI
import BackAppCore
import BakingRecipeStrings
import BakingRecipeFoundation

extension RecipeListCoordinator {
    func showNewRecipe(from recipeListViewController: RecipeListViewController) {
        DispatchQueue.main.async {
            do {
                let recipe = try self.delegate.appData.addBlankRecipe()
                self.showEditor(ofNewRecipe: recipe.id!)
            } catch {
                print(error)
            }
        }
    }

    /// Shows the editor of a recipe created with the add button in the detail column.
    /// The recipe is deleted if it is still blank once it is no longer shown.
    func showEditor(ofNewRecipe recipeId: Int64) {
        let editor = editRecipeViewController(for: recipeId)

        // while the recipe is blank, Back from the editor goes to the list and the recipe is deleted,
        // after the first input the recipe's detail screen is inserted below the editor (HIG: no modal)
        editor.didReceiveFirstInput = { [weak self, weak editor] in
            guard let self, let editor else { return }
            self.insertRecipeDetail(below: editor, for: recipeId)
        }

        splitViewController.showDetailViewController(
            UINavigationController(rootViewController: editor), sender: recipeListViewController)
        // reports the previously shown recipe as no longer shown, which deletes an earlier blank recipe,
        // so the new one is only remembered afterwards
        recipeListViewController?.setShownRecipe(id: recipeId, scrollToVisible: true)
        newRecipe = (recipeId, editor)

        // the recipe's detail screen saves it for state restoration once it appears, which only happens after Back,
        // so save it now: iOS reopens the new recipe after terminating the app in the background
        splitViewController.view.window?.windowScene?.userActivity = RecipeStateRestoration.activity(for: recipeId)
    }

    /// Shows a recipe again after iOS terminated the app in the background.
    /// A recipe that is still blank opens in its editor like a new recipe, so it is deleted if the user leaves it blank.
    func restore(_ recipe: Recipe) {
        guard let recipeId = recipe.id else { return }
        if delegate.appData.isBlankRecipe(id: recipeId) {
            showEditor(ofNewRecipe: recipeId)
        } else {
            showRecipeDetail(for: recipe, animated: false)
        }
    }

    /// puts the detail screen of the recipe below its editor, so Back from the editor shows the recipe
    private func insertRecipeDetail(below editor: EditRecipeViewController, for recipeId: Int64) {
        guard let navigationController = editor.navigationController,
              let editorIndex = navigationController.viewControllers.firstIndex(of: editor),
              let recipe = delegate.appData.record(with: recipeId, of: Recipe.self)
        else { return }

        var viewControllers = navigationController.viewControllers
        viewControllers.insert(makeRecipeDetail(for: recipe, editor: editor), at: editorIndex)
        navigationController.setViewControllers(viewControllers, animated: false)
    }

    func presentRoomTempSheet(from recipeListViewController: RecipeListViewController) {
        let roomTempBinding = Binding {
            return Standarts.roomTemp
        } set: {
            Standarts.roomTemp = $0
        }

        let hostingController = UIHostingController(rootView: RoomTempPickerSheet(roomTemp: Binding { return 0.0} set: { _ in}, dissmiss: {}))

        let roomTempSheet = RoomTempPickerSheet(roomTemp: roomTempBinding) {
            hostingController.dismiss(animated: true)
        }

        hostingController.rootView = roomTempSheet

        recipeListViewController.present(hostingController, animated: true)
    }

    /// imports the recipe files at `urls` one after another and tells the user about each import
    func importFiles(at urls: [URL]) {
        guard !urls.isEmpty else { return }
        // UI work stays on the main actor; each import itself runs off it
        Task { @MainActor in
            for url in urls {
                let result = await delegate.appData.open(url)
                guard let recipeListViewController = navigationController.viewControllers.first as? RecipeListViewController
                else { continue }
                presentImportAlert(for: result, from: recipeListViewController)
            }
        }
    }

    func presentImportAlert(for result: ImportResult, from recipeListViewController: RecipeListViewController) {
        //create the alert
        let alert = UIAlertController(title: result.alertTitle, message: result.alertMessage, preferredStyle: .alert)

        //add the "ok" action/option/button
        alert.addAction(UIAlertAction(title: Strings.Alert_ActionOk, style: .default, handler: { _ in
            alert.dismiss(animated: true)
        }))

        //finally present it
        recipeListViewController.present(alert, animated: true)
    }
}
