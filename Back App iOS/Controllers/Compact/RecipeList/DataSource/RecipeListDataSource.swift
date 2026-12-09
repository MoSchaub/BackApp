// Copyright © 2020 Moritz Schaub. All rights reserved.
// SPDX-FileCopyrightText: 2024 Moritz Schaub <moritz@pfaender.net>
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import SwiftUI
import BakingRecipeStrings

import BakingRecipeFoundation
import BackAppCore
import GRDB

import Combine

class RecipeListDataSource: UITableViewDiffableDataSource<HomeSection, BackAppData.RecipeListItem> {

    private var searchText: String? {
        didSet {
            attachRecipeListPublisher()
        }
    }

    private var numberOfFavorites: Int!

    private var recipesListPublisher: AnyCancellable!

    /// the database the list shows
    private let appData: BackAppData

    /// called on the main thread after every update of the table view,
    /// e.g. to select the recipe shown in the split view's secondary column again
    var didApplySnapshot: (() -> Void)?

    init(tableView: UITableView, appData: BackAppData) {
        self.appData = appData

        super.init(tableView: tableView) { (_, _, recipeListItem) -> UITableViewCell? in
            RecipeCell(name: recipeListItem.recipe.formattedName, minuteLabel: Strings.stepsCount(recipeListItem.stepCount), imageData: recipeListItem.recipe.imageData, reuseIdentifier: Strings.recipeCell)
        }
        self.setup()
    }
    
    deinit {
        // stop listening to subscribers
        recipesListPublisher.cancel()
    }
    
    private func setup() {
        // set animation
        self.defaultRowAnimation = .fade
        attachRecipeListPublisher()
        // add publisher to update when the database changes
    }

    private func attachRecipeListPublisher() {
        self.recipesListPublisher = self.appData.recipeListPublisher
            .sink(receiveCompletion: { _ in }) { [weak self] recipeListItems in
                self?.update(recipeListItems: recipeListItems)
            }
    }
    
    ///refetches the data and renders the sections and items
    private func update(recipeListItems: [BackAppData.RecipeListItem]) {
        var snapshot = NSDiffableDataSourceSnapshot<HomeSection, BackAppData.RecipeListItem>()

        var recipeListItems = recipeListItems
        let favoriteItems = recipeListItems.filter{ $0.recipe.isFavorite }
        if !favoriteItems.isEmpty && self.searchText == nil {
            numberOfFavorites = favoriteItems.count
            //favorites
            snapshot.appendSections([.favourites])
            snapshot.appendItems(favoriteItems, toSection: .favourites)
        } else {
            numberOfFavorites = 0
        }

        //normal
        if let searchText = self.searchText {
            recipeListItems = recipeListItems.filter { $0.recipe.formattedName.localizedCaseInsensitiveContains(searchText)}
        } else {
            recipeListItems = recipeListItems.filter { !$0.recipe.isFavorite }
        }
        snapshot.appendSections([.recipes])
        snapshot.appendItems(recipeListItems, toSection: .recipes)

        //update; already on the main queue, where GRDB's `.immediate` scheduling delivers the values,
        //so the first snapshot is shown right away instead of on the next run loop pass
        apply(snapshot, animatingDifferences: false) { [weak self] in
            self?.didApplySnapshot?()
        }
    }

    /// index path of the row showing the recipe with `recipeId`, or nil if it is not listed
    /// (e.g. not loaded yet, filtered out by the search or deleted)
    func indexPath(forRecipeId recipeId: Int64) -> IndexPath? {
        guard let item = snapshot().itemIdentifiers.first(where: { $0.recipe.id == recipeId }) else {
            return nil
        }
        return indexPath(for: item)
    }

    /// enable deleting recipes
    override func tableView(_ tableView: UITableView, commit editingStyle: UITableViewCell.EditingStyle, forRowAt indexPath: IndexPath) {
        // get the recipe
        guard let recipe = self.itemIdentifier(for: indexPath)?.recipe else { return }
        //delete it
        self.appData.delete(recipe)
    }

    //wether a row can be deleted or not
    override func tableView(_ tableView: UITableView, canEditRowAt indexPath: IndexPath) -> Bool {
        itemIdentifier(for: indexPath) != nil
    }

    /// resetting tableview used for reordering
    private func reset() {
        attachRecipeListPublisher()
    }
    
    /// moving recipes
    override func tableView(_ tableView: UITableView, moveRowAt sourceIndexPath: IndexPath, to destinationIndexPath: IndexPath) {
        let snapshot = snapshot()
        guard destinationIndexPath.row < snapshot.numberOfItems(inSection: .recipes) else { reset(); return }
        guard destinationIndexPath.section == 0 && snapshot.numberOfSections == 1 || destinationIndexPath.section == 1 && snapshot.numberOfSections == 2 else { reset(); return}
        guard snapshot.numberOfItems(inSection: .recipes) > sourceIndexPath.row else { reset(); return }
        Task { @MainActor in
            do {
                try await appData.moveRecipe(from: sourceIndexPath.row, to: destinationIndexPath.row)
            } catch {
                print(error.localizedDescription)
                reset()
            }
        }
    }

    //wether a row can be moved or not
    override func tableView(_ tableView: UITableView, canMoveRowAt indexPath: IndexPath) -> Bool {
        if self.numberOfFavorites == 0 {
            return true
        } else {
            return indexPath.section == HomeSection.recipes.rawValue
        }
    }
    
    override func tableView(_ tableView: UITableView, titleForHeaderInSection section: Int) -> String? {
        guard let section = HomeSection.init(rawValue: section) else { return nil }

        return section.headerTitle(favouritesEmpty: snapshot().numberOfSections != 2)
    }
}

//MARK: UISearchResults
extension RecipeListDataSource: UISearchResultsUpdating {
    func updateSearchResults(for searchController: UISearchController) {
        if let searchText = searchController.searchBar.searchTextField.text {
            if !searchText.isEmpty {
                self.searchText = searchText
            } else {
                self.searchText = nil
            }
        }
    }
}
