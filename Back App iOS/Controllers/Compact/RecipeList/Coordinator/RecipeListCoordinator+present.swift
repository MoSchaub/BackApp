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
                let recipeId = recipe.id!
                let editor = self.editRecipeViewController(for: recipeId)

                // while the recipe is blank, Back from the editor goes to the list and the recipe is deleted,
                // after the first input the recipe's detail screen is inserted below the editor (HIG: no modal)
                editor.didReceiveFirstInput = { [weak self, weak editor] in
                    guard let self, let editor else { return }
                    self.insertRecipeDetail(below: editor, for: recipeId)
                }

                self.splitViewController.showDetailViewController(
                    UINavigationController(rootViewController: editor), sender: recipeListViewController)
                // reports the previously shown recipe as no longer shown, which deletes an earlier blank recipe,
                // so the new one is only remembered afterwards
                self.recipeListViewController?.setShownRecipe(id: recipeId, scrollToVisible: true)
                self.newRecipe = (recipeId, editor)
            } catch {
                print(error)
            }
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

        // the detail screen saves the shown recipe for state restoration once it appears, which only happens
        // after Back, so save it now: iOS reopens the new recipe after terminating the app in the background
        editor.view.window?.windowScene?.userActivity = RecipeStateRestoration.activity(for: recipeId)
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

    func presentImportAlert(from recipeListViewController: RecipeListViewController) {
        DispatchQueue.main.async { //force to main thread since this is ui code

            //create the alert
            let alert = UIAlertController(title: inputAlertTitle, message: inputAlertMessage, preferredStyle: .alert)

            //add the "ok" action/option/button
            alert.addAction(UIAlertAction(title: Strings.Alert_ActionOk, style: .default, handler: { _ in
                alert.dismiss(animated: true)
            }))

            //finally present it
            recipeListViewController.present(alert, animated: true)
        }
    }
}
