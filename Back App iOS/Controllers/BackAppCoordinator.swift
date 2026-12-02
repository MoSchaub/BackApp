// SPDX-FileCopyrightText: 2024 Moritz Schaub <moritz@pfaender.net>
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import UIKit
import BackAppCore

protocol BackAppCoordinatorDelegate {
    func cordinatorDidCompleteStart()
}

final class BackAppCoordinator: Coordinator, RecipeListCoordinatorDelegate {

    var childCoordinators: [Coordinator] = []

    private let splitViewController: BASplitViewController

    var navigationController: UINavigationController

    internal var appData: BackAppData

    private let window: UIWindow

    /// keeps the placeholder in the detail column while no recipe is shown, the split view only holds it weakly
    private var splitViewDelegate: RecipeSplitViewDelegate?

    init(windowScene: UIWindowScene) {
        self.window = UIWindow(windowScene: windowScene)

        //the navigation controller is needed to make the title and navbar work
        self.navigationController = UINavigationController()
        
        if #available(iOS 26.0, *) {
            self.splitViewController = BASplitViewController(style: UISplitViewController.Style.doubleColumn)
        } else {
            self.splitViewController = BASplitViewController()
        }

        self.appData = BackAppData.shared

        splitViewController.preferredDisplayMode = .oneBesideSecondary
        if #available(iOS 26.0, *) {
            splitViewController.displayModeButtonVisibility = .never
        }

        // show a placeholder in the detail column until a recipe is selected
        let placeholder = RecipeSplitViewDelegate.makePlaceholder()
        if splitViewController.style == .unspecified {
            splitViewController.viewControllers = [navigationController, placeholder]
        } else {
            splitViewController.setViewController(navigationController, for: .primary)
            splitViewController.setViewController(placeholder, for: .secondary)
        }
        let splitViewDelegate = RecipeSplitViewDelegate(
            isShowingRecipe: { [weak self] in self?.recipeListViewController?.shownRecipeId != nil },
            didCollapseOrExpand: { [weak self] in self?.recipeListViewController?.configureNavigationBar() })
        splitViewController.delegate = splitViewDelegate
        self.splitViewDelegate = splitViewDelegate
    }

    private var recipeListViewController: RecipeListViewController? {
        childCoordinators.lazy.compactMap { ($0 as? RecipeListCoordinator)?.recipeListViewController }.first
    }

    func start() {
        window.rootViewController = splitViewController

        let recipeListCoordinator = RecipeListCoordinator(navigationController: navigationController,
                                                          splitViewController: splitViewController,
                                                          delegate: self)
        recipeListCoordinator.start()
        add(childCoordinator: recipeListCoordinator)

        window.makeKeyAndVisible()
        window.tintColor = UIColor.baTintColor //needs to be called after making the window visible
    }


    /// whether the settings can be opened from the menu bar: not while another sheet or the settings are shown
    var canShowSettings: Bool {
        splitViewController.presentedViewController == nil
    }

    /// opens the settings from the menu bar or with ⌘,
    func showSettings() {
        guard canShowSettings else { return }
        splitViewController.present(SettingsViewController.makeSheet(appData: appData), animated: true)
    }

    /// shows the recipe described by a state restoration activity, if it still exists
    func restoreState(from activity: NSUserActivity?) {
        guard let recipe = appData.recipeToRestore(from: activity),
              let recipeListCoordinator = childCoordinators.lazy.compactMap({ $0 as? RecipeListCoordinator }).first
        else { return }

        recipeListCoordinator.restore(recipe)
    }

    /// imports the recipe files at the given urls
    public func open(urls: [URL]) {
        for url in urls {
            appData.open(url)
        }
    }

    public func getWindow() -> UIWindow {
        return self.window
    }

    func stop() {}
    
}
