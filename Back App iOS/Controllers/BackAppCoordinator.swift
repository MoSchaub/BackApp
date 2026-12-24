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

    private let window: BackAppWindow

    /// keeps the placeholder in the detail column while no recipe is shown, the split view only holds it weakly
    private var splitViewDelegate: RecipeSplitViewDelegate?

    init(windowScene: UIWindowScene) {
        self.window = BackAppWindow(windowScene: windowScene)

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
        // the menu bar's settings item opens the settings in this window when it has the keyboard focus
        window.showSettings = { [weak self] in self?.showSettings() }
        window.canShowSettings = { [weak self] in self?.canShowSettings ?? false }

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

    /// shows the recipe, or its schedule, described by a state restoration activity, if it still exists
    func restoreState(from activity: NSUserActivity?) {
        guard let recipe = appData.recipeToRestore(from: activity),
              let recipeListCoordinator = childCoordinators.lazy.compactMap({ $0 as? RecipeListCoordinator }).first
        else { return }

        recipeListCoordinator.restore(recipe, scheduleTimes: RecipeStateRestoration.scheduleTimes(from: activity))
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

/// The window of a scene. It handles the menu bar's settings item: UIKit sends the item's action up the responder
/// chain of the window with the keyboard focus, so the settings open in that window, also with several windows.
/// The scene delegates and the app delegate can't tell which window that is.
final class BackAppWindow: UIWindow {

    var showSettings: (() -> Void)?
    var canShowSettings: (() -> Bool)?

    @objc func showAppSettings(_ sender: Any?) {
        showSettings?()
    }

    override func canPerformAction(_ action: Selector, withSender sender: Any?) -> Bool {
        if action == #selector(showAppSettings(_:)) {
            return canShowSettings?() ?? false
        }
        return super.canPerformAction(action, withSender: sender)
    }
}
