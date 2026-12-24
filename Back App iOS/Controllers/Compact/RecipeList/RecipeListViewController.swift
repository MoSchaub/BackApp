// SPDX-FileCopyrightText: 2024 Moritz Schaub <moritz@pfaender.net>
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import SwiftUI
import MobileCoreServices
import BackAppCore
import BakingRecipeStrings
import BakingRecipeFoundation
import BakingRecipeUIFoundation
import Combine
import UniformTypeIdentifiers

class RecipeListViewController: UITableViewController {
    
    typealias DataSource = RecipeListDataSource
    typealias Snapshot = NSDiffableDataSourceSnapshot<HomeSection,TextItem>
    
    // MARK: Properties
    
    ///data source for the recipe
    private(set) lazy var dataSource = makeDataSource()
    
    /// appData storage interface
    private(set) var appData: BackAppData
    
    
    /// for managing the theme
    private var themeManager: ThemeManager
    
    private(set) lazy var searchController = makeSearchController()
    
    internal var delegate: RecipeListViewDelegate
    
    /// for picking documents
    internal lazy var documentPicker = UIDocumentPickerViewController(forOpeningContentTypes: [UTType.json])

    /// set for storing publishers
    private var tokens = Set<AnyCancellable>()

    /// id of the recipe shown in the split view's secondary column
    ///
    /// While the split view is expanded, the list keeps this recipe's row selected,
    /// so the sidebar always shows which recipe the detail column belongs to
    /// (also after state restoration and after the list reloaded).
    private(set) var shownRecipeId: RecordID? {
        didSet {
            // e.g. a new recipe without input is deleted once it is no longer shown
            if let oldValue, oldValue != shownRecipeId {
                delegate.didStopShowingRecipe(id: oldValue)
            }
        }
    }

    /// whether the next selection of the shown recipe should scroll its row into view
    private var shouldScrollToShownRecipe = false

    // MARK: - Initializers

    init(appData: BackAppData, delegate: RecipeListViewDelegate) {
        self.appData = appData
        self.delegate = delegate
        self.themeManager = .default
        super.init(style: .insetGrouped)
    }

    required init?(coder: NSCoder) {
        fatalError(Strings.init_coder_not_implemented)
    }

    deinit {
        //cancel listening to all publishers
        for token in tokens{
            token.cancel()
        }
    }

    // MARK: - Startup functions

    override func viewDidLoad() {
        super.viewDidLoad()
        registerCells()

        //attach publisher for navbar reload
        NotificationCenter.default.publisher(for: .homeNavBarShouldReload).sink { [weak self] _ in
            guard let self = self else { return }
            self.configureNavigationBar()
        }.store(in: &tokens)

        //attach publisher for alert
        NotificationCenter.default.publisher(for: .alertShouldBePresented).sink { [weak self] notification in
            guard let self = self else { return }
            // the import passes the alert's text along with the notification
            let title = notification.userInfo?[BackAppData.AlertUserInfoKey.title] as? String ?? ""
            let message = notification.userInfo?[BackAppData.AlertUserInfoKey.message] as? String ?? ""
            self.delegate.presentImportAlert(title: title, message: message, from: self)
        }.store(in: &tokens)

        NotificationCenter.default.publisher(for: .homeShouldPopSplitVC, object: appData.database).sink { [weak self] notification in
            guard let self = self else { return }
            DispatchQueue.main.async {
                // a deleted recipe is only closed if it is the shown one, e.g. a blank new recipe
                // is deleted after another recipe was shown
                if let deletedRecipeId = notification.userInfo?[BackAppData.DeletedRecipeUserInfoKey.id] as? RecordID,
                   deletedRecipeId != self.shownRecipeId {
                    return
                }
                // the recipe is gone, so show the placeholder in the detail column again
                if let splitViewController = self.splitViewController, !splitViewController.isCollapsed {
                    splitViewController.showDetailViewController(RecipeSplitViewDelegate.makePlaceholder(), sender: self)
                }
                self.setShownRecipe(id: nil)
            }
        }.store(in: &tokens)

        // the list reloaded, e.g. after editing a recipe or on launch
        dataSource.didApplySnapshot = { [weak self] in
            self?.updateShownRecipeSelection()
        }

        // the split view collapsed or expanded: the sidebar uses a different navigation bar layout
        NotificationCenter.default.publisher(for: .horizontalSizeClassDidChange).sink { [weak self] _ in
            self?.configureNavigationBar()
            DispatchQueue.main.async {
                self?.updateShownRecipeSelection()
            }
        }.store(in: &tokens)

        BackAppData.shared.recipeListPublisher
            .sink(receiveCompletion: { _ in}) { [weak self] recipeListItems in
                guard let self = self else { return }
                self.editButtonItem.isEnabled = !recipeListItems.isEmpty
                self.configureNavigationBar()
            }
            .store(in: &tokens)
        
        self.tableView.separatorColor = .secondaryCellBackgroundColor

#if !DEBUG
        //ask for room temp
        delegate.presentRoomTempSheet(from: self)
#endif
    }

    override func setEditing(_ editing: Bool, animated: Bool) {
        super.setEditing(editing, animated: animated)
        // the bar shows Done while editing instead of the pencil (or, in the sidebar, instead of +)
        configureNavigationBar()
    }

    override func loadView() {
        super.loadView()
        _ = dataSource
    }

    override func viewWillAppear(_ animated: Bool) {
        // navigating back to the list in a collapsed split view: no recipe is shown anymore,
        // and `clearsSelectionOnViewWillAppear` deselects its row
        let isCollapsed = splitViewController?.isCollapsed ?? true
        // on its first appearance no recipe was shown before it, and a restored recipe pushed right after
        // mustn't be forgotten by the deferred check below
        if isCollapsed, !isMovingToParent {
            // The list also starts to appear when the user starts swiping back, when the split view expands
            // (e.g. unfolding the iPhone Duo) while it still counts as collapsed, and on launch right before a
            // restored recipe is pushed. So the recipe is only no longer shown once the swipe wasn't cancelled,
            // the split view is still collapsed and the list is the top screen.
            let forgetShownRecipeIfStillCollapsed = { [weak self] in
                guard let self, self.splitViewController?.isCollapsed ?? true,
                      self.navigationController?.topViewController === self
                else { return }
                self.shownRecipeId = nil
            }
            if let transitionCoordinator {
                transitionCoordinator.animate(alongsideTransition: nil) { context in
                    if !context.isCancelled {
                        forgetShownRecipeIfStillCollapsed()
                    }
                }
            } else {
                DispatchQueue.main.async(execute: forgetShownRecipeIfStillCollapsed)
            }
        }
        // in an expanded split view the list also appears again after a full screen presentation,
        // e.g. the editor for a new recipe, the selected row still marks the shown recipe there
        clearsSelectionOnViewWillAppear = isCollapsed
        super.viewWillAppear(animated)
    }

    override func viewIsAppearing(_ animated: Bool) {
        super.viewIsAppearing(animated)
        // the bar layout depends on whether the split view is collapsed, which is only known from here on:
        // the bar built on load could otherwise stay in the wrong layout until the next size change
        configureNavigationBar()
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)

#if DEBUG
        // posts on the main queue after this appearance, no need to go through a background queue
        postRecipeListVCAvailable()
#endif
    }

#if DEBUG
    private var triggerCounter = 0

    func postRecipeListVCAvailable() {
        DispatchQueue.main.async {
            if !triggering {
                self.triggerCounter += 1
                if self.triggerCounter == 1 {
                    NotificationCenter.default.post(name: .recipeListVCAvailable, object: nil)
                    triggering = true
                }
            }
        }
    }
#endif
}

#if DEBUG
var triggering = false

public extension NSNotification.Name {
    static var recipeListVCAvailable = NSNotification.Name.init(rawValue: "recipeListVCAvailable")
    static var recipeListNavbarDidLoad = NSNotification.Name.init(rawValue: "recipeListNavbarDidLoad")
}
#endif

// MARK: - Selection of the shown recipe

extension RecipeListViewController {

    /// remembers the recipe shown in the secondary column and selects its row
    /// - Parameters:
    ///   - recipeId: id of the shown recipe, nil if none is shown
    ///   - scrollToVisible: whether to scroll the row into view, e.g. after state restoration
    func setShownRecipe(id recipeId: RecordID?, scrollToVisible: Bool = false) {
        shownRecipeId = recipeId
        shouldScrollToShownRecipe = scrollToVisible
        updateShownRecipeSelection()
    }

    /// selects the row of `shownRecipeId` while the split view shows the list beside the detail
    private func updateShownRecipeSelection() {
        guard isViewLoaded else { return }

        // in a collapsed split view the list is only visible when no recipe is pushed,
        // a selected row there would be stale (HIG: only show selection persistently in a sidebar)
        guard let splitViewController, !splitViewController.isCollapsed,
              let shownRecipeId
        else {
            if shownRecipeId == nil { deselectRow() }
            return
        }

        // the row may not exist yet (the list loads asynchronously) or is filtered out by
        // the search; it is selected after the next snapshot was applied
        guard let indexPath = dataSource.indexPath(forRecipeId: shownRecipeId) else { return }

        guard tableView.indexPathForSelectedRow != indexPath || shouldScrollToShownRecipe else { return }
        tableView.selectRow(at: indexPath, animated: false,
                            scrollPosition: shouldScrollToShownRecipe ? .middle : .none)
        shouldScrollToShownRecipe = false
    }
}

extension RecipeListViewController {

    // MARK: - Cell Registration

    private func registerCells() {
        tableView.register(RecipeCell.self, forCellReuseIdentifier: Strings.recipeCell)
    }
}

private extension RecipeListViewController {

    // MARK: - DataSource

    private func makeDataSource() -> DataSource {
        RecipeListDataSource(tableView: tableView, appData: appData)
    }
}

// MARK: - SwipeActions

extension RecipeListViewController {
    override func tableView(_ tableView: UITableView, leadingSwipeActionsConfigurationForRowAt indexPath: IndexPath) -> UISwipeActionsConfiguration? {

        // Get current state from data source
        guard var recipe = dataSource.itemIdentifier(for: indexPath)?.recipe else { return nil }

        let title = recipe.isFavorite ? Strings.removeFavorite : Strings.addFavorite

        let toggleFavAction = UIContextualAction(style: .normal, title: title,
                                                 handler: { (action, view, completionHandler) in
            // Update data source when user taps action
            BackAppData.shared.toggleFavorite(for: &recipe)
            completionHandler(true)
        })

        toggleFavAction.image = UIImage(systemName: recipe.isFavorite ? "star.slash" : "star")
        toggleFavAction.backgroundColor = recipe.isFavorite ? .red : .systemYellow
        return UISwipeActionsConfiguration(actions: [toggleFavAction])
    }

}

// MARK: - Context Menu



// MARK: - Document Picker

extension RecipeListViewController: UIDocumentPickerDelegate {
    func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
        guard urls.count == 1, let url = urls.first else { return }
        appData.open(url)
    }

}

// MARK: - Search
extension RecipeListViewController {

    func makeSearchController() -> UISearchController {
        let searchController = UISearchController()
        searchController.searchResultsUpdater = self.dataSource
        searchController.searchBar.tintColor = .label

        searchController.obscuresBackgroundDuringPresentation = false
        return searchController
    }

}
