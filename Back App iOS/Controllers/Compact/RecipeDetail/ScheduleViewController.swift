// SPDX-FileCopyrightText: 2024 Moritz Schaub <moritz@pfaender.net>
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import UIKit
import BakingRecipeFoundation
import BakingRecipeStrings
import BackAppCore

class ScheduleViewController: UITableViewController {
    // - MARK: - Properties
    let recipe: Recipe
    let roomTemp: Double
    let times: Decimal?
    let appData: BackAppData

    /// scene that saves this schedule for state restoration while it is shown
    private weak var restorationScene: UIScene?

    /// the navigation controller this schedule was shown in, still known after going back
    private weak var shownNavigationController: UINavigationController?
    
    private lazy var dataSource = makeDataSource()
    
    // - MARK: - Initializer
    init(recipe: Recipe, roomTemp: Double, times: Decimal?, appData: BackAppData) {
        self.recipe = recipe
        self.roomTemp = roomTemp
        self.times = times
        self.appData = appData
        super.init(style: .insetGrouped)
    }
    
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }
    
}

extension ScheduleViewController {
    override func viewDidLoad() {
        super.viewDidLoad()
        registerCells()
        updateList()
        setUpNavigationBar()
        self.tableView.separatorStyle = .none
    }
    
    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        
        
        tableView.rowHeight = UITableView.automaticDimension
        tableView.estimatedRowHeight = 50
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)

        // remember this schedule, so iOS reopens it after terminating the app in the background;
        // its start or end is saved with the recipe
        guard let recipeId = recipe.id else { return }
        shownNavigationController = navigationController
        restorationScene = view.window?.windowScene
        restorationScene?.userActivity = RecipeStateRestoration.activity(forScheduleOf: recipeId, times: times ?? 1)
    }

    override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)

        // only forget the schedule when leaving it; going back to the recipe list at once can remove
        // the whole navigation controller, since the recipe's screens are wrapped in their own
        let isLeavingRecipe = shownNavigationController?.isMovingFromParent == true
            || shownNavigationController?.isBeingDismissed == true
        guard isMovingFromParent || isLeavingRecipe, let recipeId = recipe.id,
              RecipeStateRestoration.recipeId(from: restorationScene?.userActivity) == recipeId
        else { return }
        // the recipe's screen isn't there when the schedule was started from the recipe list
        let showsRecipe = !isLeavingRecipe
            && shownNavigationController?.viewControllers.contains { $0 is RecipeDetailViewController } == true
        restorationScene?.userActivity = showsRecipe ? RecipeStateRestoration.activity(for: recipeId) : nil
    }
}

private extension ScheduleViewController {
    // - MARK: - Register Cells
    private func registerCells() {
        tableView.register(StepCell.self, forCellReuseIdentifier: Strings.scheduleCell)
    }
    
    // - MARK: - NavigationBar
    private func setUpNavigationBar() {
        title = recipe.formattedName + " - \(Strings.schedule) "
        let times = self.times ?? 1
        navigationItem.prompt = Strings.piecesCount(NSDecimalNumber(decimal: times).doubleValue, formatted: times.description)
        navigationItem.largeTitleDisplayMode = .never
        navigationItem.rightBarButtonItem = .init(barButtonSystemItem: .action, target: self, action: #selector(shareText))
        navigationController?.setToolbarHidden(true, animated: true)
    }
}

private extension ScheduleViewController {
    // - MARK: - Data Source
    private func makeDataSource() -> UITableViewDiffableDataSource<Int, StepItem> {
        UITableViewDiffableDataSource<Int, StepItem>(tableView: tableView) { (tableView, indexPath, item) -> UITableViewCell? in
            if let stepId = item.step.id, let step = self.appData.record(with: stepId, of: Step.self) {
                return StepCell(vstack: step.vstack(scaleFactor: self.factor), reuseIdentifier: Strings.scheduleCell, editMode: false)
            }
            return UITableViewCell()
        }
    }
    
    private func createUpdatedSnapshot(completion: @escaping (NSDiffableDataSourceSnapshot<Int, StepItem>) -> Void ) {
        var sections = [Int]()
        let _ = self.appData.reorderedSteps(for: self.recipe.id!).enumerated().map { sections.append($0.offset)} //get a section for each step
        
        var snapshot = NSDiffableDataSourceSnapshot<Int, StepItem>() // create the snapshot
        
        snapshot.appendSections(sections) //append sections
        // read the steps once, not once per section
        let stepItems = self.recipe.allReoderedStepItems(appData: self.appData)
        for section in sections {
            snapshot.appendItems([stepItems[section]], toSection: section)
        }
        completion(snapshot)
    }
    
    // - MARK: - Snapshot
    private func updateList(animated: Bool = true) {
        self.createUpdatedSnapshot { snapshot in
            self.dataSource.apply(snapshot, animatingDifferences: animated)
        }
    }
}

// - MARK: - Share text
private extension ScheduleViewController {
    @objc private func shareText(sender: UIBarButtonItem) {
        
        let textToShare = appData.text(for: recipe.id!, roomTemp: roomTemp, scaleFactor: factor, kneadingHeating: Standarts.activeKneadingHeating) //get the text to share
        
        let vc = UIActivityViewController(activityItems: [textToShare], applicationActivities: nil) //share the text
        vc.popoverPresentationController?.barButtonItem = sender
        present(vc, animated: true)
    }
    
    //calculate the factor
    private var factor: Double {
        let times = self.times ?? 1
        let recipeTimes = self.recipe.timesForScaling
        let devided = times/recipeTimes
        return Double.init(truncating: devided as NSNumber)
    }
}
