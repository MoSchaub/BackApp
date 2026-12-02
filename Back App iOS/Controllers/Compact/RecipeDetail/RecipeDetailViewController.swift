// SPDX-FileCopyrightText: 2024 Moritz Schaub <moritz@pfaender.net>
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import SwiftUI
import BakingRecipeFoundation
import BackAppCore
import BakingRecipeStrings
import Combine

typealias RecipeDetailDataSource = UITableViewDiffableDataSource<RecipeDetailSection, Item>

class RecipeDetailViewController: UITableViewController {

    //MARK: - Properties

    /// the diffable dataSource for this screen
    private(set) var dataSource: RecipeDetailDataSource!

    /// all of the info this screen needs for displaying the cellls
    private var recipeDetailItem: BackAppData.RecipeDetailItem? {
        didSet {
            //make sure its not nil
            guard let recipeDetailItem = recipeDetailItem else {
                return
            }

            self.updateDataSource()
            self.configureNavbarItems()
            self.recipeName = recipeDetailItem.recipe.formattedName
        }
    }

    /// the name of the recipe used to display the navbarTitle
    private var recipeName: String {
        didSet {
            self.configureNavbarTitle()
        }
    }

    //storing all publishers
    private var tokens = Set<AnyCancellable>()

    /// observes the recipe in the database
    private var recipeObservation: AnyCancellable?

    /// id of the recipe used to get the recipeDetailItem or a recipe binding
    let recipeId: Int64

    /// edit recipe vc provided by the init used for pushing to the detail screen
    private let editVC: EditRecipeViewController

    /// scene that saves this recipe for state restoration while it is shown
    private weak var restorationScene: UIScene?

    //MARK: - Init

    init(recipeId: Int64, editVC: EditRecipeViewController, recipeName: String) {

        //properties
        self.recipeId = recipeId
        self.editVC = editVC
        self.recipeName = recipeName
        super.init(style: .insetGrouped)

        registerCells()
        self.configureDataSource()
        attachPublishers()

        self.tableView.separatorStyle = .none
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    deinit {
        _ = tokens.map { $0.cancel() }
        recipeObservation?.cancel()
    }

    // MARK: - LifeCycle
    override func loadView() {
        super.loadView()

        configureNavbarTitle()
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)

        configureNavbarItems()
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)

        // remember this recipe, so iOS reopens it after terminating the app in the background
        restorationScene = view.window?.windowScene
        restorationScene?.userActivity = RecipeStateRestoration.activity(for: recipeId)
    }

    override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)

        // only forget the recipe when navigating back to the list, not when pushing a screen
        // on top of it; this controller is wrapped in its own navigation controller
        let isLeaving = isMovingFromParent || isBeingDismissed
            || navigationController?.isMovingFromParent == true
            || navigationController?.isBeingDismissed == true
        guard isLeaving,
              RecipeStateRestoration.recipeId(from: restorationScene?.userActivity) == recipeId
        else { return }

        restorationScene?.userActivity = nil
    }

    //MARK: - Helpers

    private func registerCells() {
        tableView.register(CustomCell.self, forCellReuseIdentifier: Strings.timesCell)
        tableView.register(StepCell.self, forCellReuseIdentifier: Strings.stepCell)
        tableView.register(ImageCell.self, forCellReuseIdentifier: Strings.imageCell)
        tableView.register(DetailCell.self, forCellReuseIdentifier: Strings.detailCell)
        tableView.register(InfoStripCell.self, forCellReuseIdentifier: Strings.infoStripCell)
        tableView.register(TextViewCell.self, forCellReuseIdentifier: Strings.infoCell)
    }


    //MARK: DataSource

    private func configureDataSource() {
        self.dataSource = RecipeDetailDataSource(tableView: tableView, cellProvider: { tableView, indexPath, item in
            if let imageItem = item as? ImageItem {

                //image
                let imageCell = ImageCell(reuseIdentifier: Strings.imageCell, data: imageItem.imageData)
                imageCell.selectionStyle = .none
                imageCell.isUserInteractionEnabled = false
                return imageCell
            } else if let detailItem = item as? DetailItem {

                //detail items
                return DetailCell(text: detailItem.text, reuseIdentifier: Strings.detailCell)
            } else if let stripItem = item as? InfoStripItem {

                //infoStrip
                return InfoStripCell(infoStripItem: stripItem, reuseIdentifier: Strings.infoStripCell)
            } else if let stepItem = item as? StepItem {

                //steps
                // the rows are read with the recipe, so building the cell doesn't read the database
                let vstack = stepItem.rows.map { stepItem.step.vstack(rows: $0) } ?? stepItem.step.vstack()
                return StepCell(vstack: vstack, reuseIdentifier: Strings.stepCell, editMode: false)
            } else if let textItem = item as? TextItem {
                if let infoItem = textItem as? InfoItem {

                    //info
                    return TextViewCell(textContent: .constant(infoItem.text), placeholder: Strings.info, reuseIdentifier: Strings.infoCell, isEditable: false)
                } else {

                    //times
                    let cell = CustomCell(text: textItem.text, reuseIdentifier: Strings.timesCell)
                    cell.selectionStyle = .none
                    cell.isUserInteractionEnabled = false
                    return cell
                }
            } else {
                return UITableViewCell()
            }
        })
        dataSource.defaultRowAnimation = .fade
        self.tableView.dataSource = dataSource
    }

    /// fixed ids of the rows that aren't steps, so an update can tell whether their content changed;
    /// negative, so they can't match a step's id
    private enum RowID {
        static let image = -1, startRecipe = -2, infoStrip = -3, times = -4, info = -5
    }

    private func updateDataSource() {
        guard let recipeDetailItem = recipeDetailItem else {
            return
        }

        var snapshot = NSDiffableDataSourceSnapshot<RecipeDetailSection, Item>()

        //attach the sections
        snapshot.appendSections([.imageControlStrip, .steps, .info])

        //image control strip
        let imageItem = ImageItem(id: RowID.image, imageData: recipeDetailItem.recipe.imageData)
        let startRecipeItem = DetailItem(id: RowID.startRecipe, name: Strings.startRecipe)
        let strip = recipeDetailItem.infoStripItem
        let infoStripItem = InfoStripItem(id: RowID.infoStrip, weighIn: strip.weighIn,
                                          formattedDuration: strip.formattedDuration, doughYield: strip.doughYield)
        let timesItem = TextItem(id: RowID.times, text: recipeDetailItem.timesText)
        snapshot.appendItems([imageItem, startRecipeItem, infoStripItem, timesItem], toSection: .imageControlStrip)

        //steps
        snapshot.appendItems(recipeDetailItem.stepItems, toSection: .steps)

        //info
        if !recipeDetailItem.recipe.info.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            snapshot.appendItems([InfoItem(id: RowID.info, text: recipeDetailItem.recipe.info)], toSection: .info)
        }

        // the rows keep their ids when their content changes, so the changed ones are built again,
        // e.g. after editing an ingredient or changing the room temperature; unchanged rows stay as they are
        let shown = Dictionary(dataSource.snapshot().itemIdentifiers.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let changed = snapshot.itemIdentifiers.filter { item in
            guard let old = shown[item.id] else { return false }
            return !Self.hasSameContent(old, item)
        }
        snapshot.reloadItems(changed)

        //apply the snapshot
        self.dataSource.apply(snapshot, animatingDifferences: true)
    }

    /// whether two rows with the same id show the same content
    private static func hasSameContent(_ old: Item, _ new: Item) -> Bool {
        switch (old, new) {
        case let (old as StepItem, new as StepItem):
            return old.step == new.step && old.rows == new.rows
        case let (old as ImageItem, new as ImageItem):
            return old.imageData == new.imageData
        case let (old as InfoStripItem, new as InfoStripItem):
            return old.weighIn == new.weighIn && old.formattedDuration == new.formattedDuration && old.doughYield == new.doughYield
        case let (old as TextItem, new as TextItem):
            return old.text == new.text
        default:
            return false
        }
    }

    //MARK: Observer
    private func attachPublishers() {
        NotificationCenter.default.publisher(for: .horizontalSizeClassDidChange)
            .sink { _ in
                self.configureNavbarItems()
            }
            .store(in: &tokens)

        observeRecipe()
        Standarts.standartsChangedPublisher.receive(on: DispatchQueue.main).sink { [weak self] _ in
            // the step rows' temperatures depend on the room temperature and kneading heating, which aren't in the
            // database; observing again reads the recipe with them
            self?.observeRecipe()
        }.store(in: &tokens)
    }

    private func observeRecipe() {
        recipeObservation = BackAppData.shared.recipeInfoPublisher(for: recipeId)
            .sink(receiveCompletion: { completion in
                print(completion)
            }) { [weak self] recipeDetailItem in
                self?.recipeDetailItem = recipeDetailItem
            }
    }

    // MARK: Navbar
    ///sets the title
    private func configureNavbarTitle() {
        self.title = recipeName
    }

    public func configureNavbarItems() {
        guard let recipeDetailItem = recipeDetailItem else {
            return
        }

        //create the items
        /// share item to share the recipe as a file
        let share = UIBarButtonItem(barButtonSystemItem: .action, target: self, action: #selector(shareRecipeFile))

        /// favourite item to add  the recipe to the favorites
        let favourite = UIBarButtonItem(image: UIImage(systemName: recipeDetailItem.recipe.isFavorite ? "star.fill" : "star"), style: .plain, target: self, action: #selector(favouriteRecipe))
        favourite.title = recipeDetailItem.recipe.isFavorite ? Strings.removeFavorite : Strings.addFavorite

        /// edit item to navigate to editRecipeVC
        /// a symbol instead of a text-only Edit button, so it can move into the vertical bar on iPhone Duo
        let edit = UIBarButtonItem(image: UIImage(systemName: "pencil"), style: .plain, target: self, action: #selector(editRecipe))
        edit.title = Strings.EditButton_Edit
        edit.accessibilityIdentifier = AccessibilityID.editRecipeButton

        //setup toolbar / navbar
        setUpItemToolbar(item1: share, item2: favourite, item3: edit) {
            let settingsViewController = SettingsViewController(appData: self.editVC.appData)
            let nav = UINavigationController(rootViewController: settingsViewController)
            if #available(iOS 15.0, *) {
                nav.sheetPresentationController?.detents = [.medium(), .large()]
            }
            nav.modalPresentationStyle = .pageSheet
            self.present(nav, animated: true)
        }
    }

    //MARK: Navbar Helpers

    @objc private func shareRecipeFile(sender: UIBarButtonItem) {
        // the buttons stay visible for a moment after the recipe was deleted
        guard let recipe = self.recipeDetailItem?.recipe else { return }
        guard let url = BackAppData.shared.exportRecipesToFile(recipes: [recipe]) else { return }
        let vc = UIActivityViewController(activityItems: [url], applicationActivities: nil)
        vc.popoverPresentationController?.barButtonItem = sender
        present(vc, animated: true)
    }

    @objc private func favouriteRecipe() {
        guard var recipe = self.recipeDetailItem?.recipe else { return }
        BackAppData.shared.toggleFavorite(for: &recipe)
    }

    @objc private func editRecipe() {
        navigationController?.pushViewController(editVC, animated: true)
    }


    public func startRecipe() {
        guard let recipe = BackAppData.shared.record(with: self.recipeId, of: Recipe.self),
              let recipeBinding = try? BackAppData.shared.recordBinding(for: recipe) else { return }
        let scheduleForm = ScheduleFormViewController(recipe: recipeBinding, appData: BackAppData.shared)

        navigationController?.pushViewController(scheduleForm, animated: true)
    }

    // MARK: - Row Selection

    override func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        guard let item = dataSource.itemIdentifier(for: indexPath) else { return }

        if let detailItem = item as? DetailItem {
            if detailItem.text == Strings.startRecipe {
                startRecipe()
            }
        }
    }
}

