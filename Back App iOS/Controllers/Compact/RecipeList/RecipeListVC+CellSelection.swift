// SPDX-FileCopyrightText: 2024 Moritz Schaub <moritz@pfaender.net>
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import Foundation
import BackAppCore

extension RecipeListViewController {

    override func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        // on the main thread right away: going through another queue delayed opening the recipe,
        // and the data source must only be used on the main thread
        guard let item = dataSource.itemIdentifier(for: indexPath) else { return }
        // on a single screen a second tap while the recipe is being pushed would push it a second time
        if splitViewController?.isCollapsed ?? true, item.recipe.id == shownRecipeId { return }
        delegate.navigateToRecipeDetail(from: self, with: item)
    }

}
