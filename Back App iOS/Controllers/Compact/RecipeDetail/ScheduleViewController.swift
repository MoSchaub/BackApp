// SPDX-FileCopyrightText: 2024 Moritz Schaub <moritz@pfaender.net>
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import UIKit
import Combine
import BakingRecipeFoundation
import BakingRecipeStrings
import BackAppCore

class ScheduleViewController: UITableViewController {
    // - MARK: - Properties
    let recipe: Recipe
    let roomTemp: Double
    let times: Decimal?
    let appData: BackAppData

    private var tokens = Set<AnyCancellable>()
    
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
        updateConflictFooter()
        self.tableView.separatorStyle = .none
        attachPublishers()
    }

    /// the settings can be opened over this screen, and the times to avoid change the schedule
    private func attachPublishers() {
        Standarts.standartsChangedPublisher
            .receive(on: DispatchQueue.main)
            .sink { [weak self] key in
                switch key {
                case .avoidedTimeWindows, .adjustsFlexibleSteps:
                    self?.updateList(animated: false, reloading: true)
                    self?.updateConflictFooter()
                default:
                    break
                }
            }
            .store(in: &tokens)
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        sizeConflictFooter()
    }
    
    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        
        
        tableView.rowHeight = UITableView.automaticDimension
        tableView.estimatedRowHeight = 50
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
        // weak: the data source is owned by this view controller
        UITableViewDiffableDataSource<Int, StepItem>(tableView: tableView) { [weak self] (tableView, indexPath, item) -> UITableViewCell? in
            if let self, let stepId = item.step.id, let step = self.appData.record(with: stepId, of: Step.self) {
                return StepCell(vstack: step.vstack(scaleFactor: self.factor), reuseIdentifier: Strings.scheduleCell, editMode: false)
            }
            return UITableViewCell()
        }
    }
    
    private func createUpdatedSnapshot(completion: @escaping (NSDiffableDataSourceSnapshot<Int, StepItem>) -> Void ) {
        // read the steps once, not once per section
        let stepItems = self.appData.scheduledSteps(for: self.recipe.id!).map { StepItem(step: $0) }
        let sections = Array(stepItems.indices) //get a section for each step
        
        var snapshot = NSDiffableDataSourceSnapshot<Int, StepItem>() // create the snapshot
        
        snapshot.appendSections(sections) //append sections
        for section in sections {
            snapshot.appendItems([stepItems[section]], toSection: section)
        }
        completion(snapshot)
    }
    
    // - MARK: - Snapshot
    /// - Parameter reloading: whether to also update the rows of steps that are already shown
    private func updateList(animated: Bool = true, reloading: Bool = false) {
        self.createUpdatedSnapshot { snapshot in
            var snapshot = snapshot
            if reloading {
                snapshot.reloadItems(snapshot.itemIdentifiers)
            }
            self.dataSource.apply(snapshot, animatingDifferences: animated)
        }
    }
}

// - MARK: - Times to avoid
private extension ScheduleViewController {
    /// Shows below the schedule how many step starts and the end are in a time to avoid,
    /// if flexible durations couldn't avoid them all.
    private func updateConflictFooter() {
        guard let recipeId = recipe.id,
              let conflicts = appData.schedule(for: recipeId)?.avoidedTimeConflicts,
              conflicts > 0 else {
            tableView.tableFooterView = nil
            return
        }
        let label = UILabel()
        label.text = Strings.avoidedTimeConflictsCount(conflicts)
        label.font = .preferredFont(forTextStyle: .footnote)
        label.adjustsFontForContentSizeCategory = true
        // on the table's background, not on a cell
        label.textColor = .label
        label.textAlignment = .center
        label.numberOfLines = 0
        tableView.tableFooterView = label
        sizeConflictFooter()
    }

    /// gives the footer the height its text needs; table footers don't size themselves
    private func sizeConflictFooter() {
        guard let footer = tableView.tableFooterView as? UILabel else { return }
        let width = tableView.bounds.width
        let height = footer.sizeThatFits(CGSize(width: width - 32, height: .greatestFiniteMagnitude)).height + 24
        if footer.frame.width != width || footer.frame.height != height {
            footer.frame = CGRect(x: 0, y: 0, width: width, height: height)
            // reassigning makes the table view use the new height
            tableView.tableFooterView = footer
        }
    }
}

// - MARK: - Share text
private extension ScheduleViewController {
    @objc private func shareText(sender: UIBarButtonItem) {
        
        let textToShare = appData.text(for: recipe.id!, roomTemp: roomTemp, scaleFactor: factor, kneadingHeating: Standarts.kneadingHeating) //get the text to share
        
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
