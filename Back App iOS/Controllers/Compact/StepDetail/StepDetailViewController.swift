// SPDX-FileCopyrightText: 2024 Moritz Schaub <moritz@pfaender.net>
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import SwiftUI
import BakingRecipeFoundation
import BakingRecipeStrings
import BackAppCore
import BakingRecipeUIFoundation

class StepDetailViewController: BackAppVC {
    
    
    // MARK: - Properties
    
    private let stepId: Int64
    
    /// the step as last read from the database, still shown after the step was deleted
    /// while this screen is visible, e.g. when a discarded new step is removed
    private var lastKnownStep: Step

    /// the step whose details are shown
    private var step: Step {
        get {
            if let step = appData.record(with: stepId, of: Step.self) {
                lastKnownStep = step
            }
            return lastKnownStep
        }
        
        set {
            // after the step was deleted a cell can still report a change, there is nothing to save then
            guard appData.record(with: stepId, of: Step.self) != nil else { return }
            self.appData.update(newValue) { _ in
                self.updateNavBarTitle()
            }
        }
    }
    
    /// table view dataSource
    private lazy var dataSource = makeDiffableDataSource()
    
    ///wether the datePickerCell is shown
    private var datePickerShown: Bool {
        !(self.dataSource.itemIdentifier(for: IndexPath(row: 1, section: StepDetailSection.durationTemp.rawValue)) is DetailItem)
    }
    
    ///wether the tempPicker is shown
    private var tempPickerShown: Bool {
        !(self.dataSource.itemIdentifier(for: IndexPath(row: datePickerShown ? 3 : 2, section: StepDetailSection.durationTemp.rawValue)) is DetailItem)
    }
    
    //wether the endTempPicker is shown
    private var endTempPickerShown: Bool {
        !(self.dataSource.itemIdentifier(for: IndexPath(row: dataSource.snapshot().numberOfItems(inSection: .durationTemp) - 2, section: StepDetailSection.durationTemp.rawValue)) is DetailItem)
    }
    
    // MARK: - Initalizers
    
    init(stepId: Int64, appData: BackAppData) {
        self.stepId = stepId
        var step = appData.record(with: stepId, of: Step.self) ?? Step(recipeId: 0, number: 0)
        step.id = stepId
        self.lastKnownStep = step
        super.init(appData: appData)
    }
    
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }
    
    override func attachPublishers() {
        super.attachPublishers()
        NotificationCenter.default.publisher(for: .listShouldUpdate)
            .sink { [weak self] _ in
                guard let self = self else { return }
                self.updateDataSource(animated: false)
            }
            .store(in: &tokens)
        NotificationCenter.default.publisher(for: .stepChanged)
            .sink { [weak self] _ in
                guard let self = self else { return }
                self.updateDataSource(animated: false)
            }
            .store(in: &tokens)
    }
    
    // MARK: - NavigationBar
    override func updateNavBarTitle() {
        DispatchQueue.main.async {
            self.title = self.step.formattedName
            
            self.navigationController?.navigationBar.prefersLargeTitles = true
        }
    }
    
    override func setupToolbar() {
        self.navigationController?.setToolbarHidden(true, animated: true)
    }
    
    // MARK: - Cell Registraiton
    override func registerCells() {
        super.registerCells()
        
        tableView.register(TextViewCell.self, forCellReuseIdentifier: Strings.notesCell) // notes
        
        tableView.register(DetailCell.self, forCellReuseIdentifier: Strings.durationCell) //durationCell
        tableView.register(TimePickerCell.self, forCellReuseIdentifier: Strings.timePickerCell) //expanded duration
        tableView.register(DetailCell.self, forCellReuseIdentifier: Strings.tempCell) //tempCell
        tableView.register(TempPickerCell.self, forCellReuseIdentifier: Strings.tempPickerCell) //tempPicker
        
        tableView.register(DetailCell.self, forCellReuseIdentifier: Strings.addIngredientCell) // add ingredient
        tableView.register(SubtitleCell.self, forCellReuseIdentifier: Strings.substepCell) // substep
        tableView.register(SubtitleCell.self, forCellReuseIdentifier: Strings.ingredientCell) // ingredients
        tableView.register(SwitchCell.self, forCellReuseIdentifier: Strings.kneadingStepCell) // isKneadingStep
        tableView.register(TempPickerCell.self, forCellReuseIdentifier: Strings.endTempCell) //endTemp
    }
    
    // MARK: - Apply updated Data source
    override func updateDataSource(animated: Bool = true) {
        self.dataSource.apply(createUpdatedSnapshot(), animatingDifferences: animated, completion: self.setupToolbar)
        //self.setupToolbar()
    }
}

// MARK: - Startup functions
extension StepDetailViewController {
    override func viewDidLoad() {
        super.viewDidLoad()
        applyInitialSnapshot()
    }
    
    // MARK:  Header
    
    override func tableView(_ tableView: UITableView, viewForHeaderInSection section: Int) -> UIView? {
        if section == StepDetailSection.ingredients.rawValue {
            return super.customHeader(enabled: self.editButtonEnabled(), title: Strings.ingredients, frame: tableView.frame)
        } else {
            return nil
        }
    }
    
    private func editButtonEnabled() -> Bool {
        !appData.ingredients(with: step.id!).isEmpty || !appData.sortedSubsteps(for: step.id!).isEmpty
    }
    
}

private extension StepDetailViewController {
    
    /// adds the step and pops the top view controller on the navigation stack
    @objc private func addStep(_ sender: UIBarButtonItem) {
        navigationController?.popViewController(animated: true)
    }
    
}


enum StepDetailSection: Int, CaseIterable{
    case name
    case notes
    case durationTemp
    case ingredients
    
    var headerTitle: String? {
        switch self {
        case .name: return Strings.name
        case .notes: return Strings.notes
        case .durationTemp: return nil
        case .ingredients: return nil // it uses a custom view
        }
    }
}

// MARK: - Cell Selection
extension StepDetailViewController {
    override func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        guard let item = dataSource.itemIdentifier(for: indexPath) as? DetailItem else { return }
        
        if let ingredientItem = item as? IngredientItem {
            
            // navigate to existing ingredient
            navigateToIngredientDetail(id: ingredientItem.ingredientId)
        } else if StepDetailSection.allCases[indexPath.section] == .ingredients, !(item is SubstepItem) { //add ingredient pressed
            
            //add ingredient or substep
            if appData.stepsWithIngredientsOrSupersteps(in: self.step.recipeId, without: self.stepId).count > 0{
                
                //action sheet let the user pick
                presentSubstepIngredientDecisionSheet(possibleSubsteps: appData.stepsWithIngredientsOrSupersteps(in: self.step.recipeId, without: self.stepId))
                
            } else {
                
                //no possible substeps so create new ingredient
                navigateToIngredientDetail(id: nil)
            }
            
        } else if StepDetailSection.allCases[indexPath.section] == .durationTemp, let rowItem = item as? RoleDetailItem<StepDetailRow> {
            
            if rowItem.role == .duration {
                
                //duration cell tapped now expand the datePickerCell
                self.datePickerShown ? collapseDatePicker() : expandDatePicker()
            } else if rowItem.role == .temperature {
                
                // temp cell tapped expand tempPicker Cell
                self.tempPickerShown ? collapseTempPicker() : expandTempPicker()
            } else if rowItem.role == .endTemp, self.step.endTempEnabled {
                
                // end temp cell tapped expand or collapse the endTempPicker
                // nothing happens if endTemp is not enabled
                self.endTempPickerShown ? collapseEndTempPicker() : expandEndTempPicker()
            }
        } else if let substepItem = item as? SubstepItem {
            
            let stepDetailVC = StepDetailViewController(stepId: substepItem.stepId, appData: appData)
            
            //navigate to the controller
            navigationController?.pushViewController(stepDetailVC, animated: true)
        }
    }
    
    /// presents an actionsheet asking the user if he wants to add a substep or a new ingredient
    private func presentSubstepIngredientDecisionSheet(possibleSubsteps: [Step]) {
        let alert = UIAlertController(title: Strings.ingredientOrStep, message: nil, preferredStyle: .actionSheet)
        
        //option 1 create new ingredient
        alert.addAction(UIAlertAction(title: Strings.newIngredient, style: .default, handler: { _ in
            self.navigateToIngredientDetail(id: nil)
        }))
        
        //option 2 add substep
        alert.addAction(UIAlertAction(title: Strings.step, style: .default, handler: { _ in
            self.showSubstepsActionSheet(possibleSubsteps: possibleSubsteps)
        }))
        
        //cancel
        alert.addAction(UIAlertAction(title: Strings.Alert_ActionCancel, style: .cancel, handler: nil))
        
        alert.popoverPresentationController?.sourceView = self.tableView.cellForRow(at: IndexPath(row: self.dataSource.snapshot().numberOfItems(inSection: .ingredients) - 1, section: StepDetailSection.ingredients.rawValue))
        present(alert, animated: true)
    }
    
    /// shows a selection for different substeps and adds it to the current step
    private func showSubstepsActionSheet(possibleSubsteps: [Step]) {
        let actionSheet = UIAlertController(title: Strings.selectStep, message: nil, preferredStyle: .actionSheet)
        
        for possibleSubstep in possibleSubsteps {
            actionSheet.addAction(UIAlertAction(title: possibleSubstep.formattedName, style: .default, handler: { _ in
                var newSubstep = possibleSubstep
                newSubstep.superStepId = self.step.id
                
                self.appData.update(newSubstep) { _ in
                    self.updateDataSource(animated: false)
                }
            }))
        }
        
        actionSheet.addAction(UIAlertAction(title: Strings.Alert_ActionCancel, style: .cancel, handler: nil))
        
        actionSheet.popoverPresentationController?.sourceView = self.tableView.cellForRow(at: IndexPath(row: self.dataSource.snapshot().numberOfItems(inSection: .ingredients) - 1, section: StepDetailSection.ingredients.rawValue))
        
        present(actionSheet, animated: true)
    }
}

private extension StepDetailViewController {
    
    /// navigate to an ingredient with a given id
    /// - Note: if id is nil it creates a new one
    private func navigateToIngredientDetail(id: Int64?) {
        
        let newNumber = (appData.ingredients(with: self.stepId).last?.number ?? -1) + 1
        
        var ingredient: Ingredient
        if let id {
            // the row can still show an ingredient that was just deleted
            guard let existing = appData.record(with: id, of: Ingredient.self) else {
                updateDataSource(animated: false)
                return
            }
            ingredient = existing
        } else {
            ingredient = Ingredient(stepId: self.stepId, name: "", amount: 0, type: .other, number: newNumber)
            appData.insert(&ingredient)
            // nothing was saved, e.g. the step was deleted in the meantime
            guard ingredient.id != nil else { return }
        }
        let vc = IngredientDetailViewController(ingredient: ingredient, appData: appData, startsEditingName: id == nil) { newValue in
            self.appData.update(newValue)
            DispatchQueue.main.async {
                self.updateDataSource(animated: false)
            }
        }
        navigationController?.pushViewController(vc, animated: true)
    }
    
}

// MARK: - Expanding Cells
private extension StepDetailViewController {
    
    // MARK: DatePicker
    
    private func collapseDatePicker() {
        if datePickerShown {
            
            var snapshot = dataSource.snapshot()
            guard let pickerItem = snapshot.itemIdentifiers(inSection: .durationTemp).first(where: { !($0 is DetailItem) }) else { return }
            snapshot.deleteItems([pickerItem])
            self.dataSource.apply(snapshot, animatingDifferences: false)
            
            reloadDurationTempSection()
            
        }
    }
    
    private func expandDatePicker() {
        if !datePickerShown {
            
            dataSource.apply(createUpdatedSnapshot(shouldShowDatePicker: true), animatingDifferences: false)
            
            reloadDurationTempSection()
        }
    }
    
    
    // MARK: TempPicker
    
    private func collapseTempPicker() {
        if tempPickerShown {
            
            var snapshot = dataSource.snapshot()
            
            let indexOfItemToDelete = datePickerShown ? 3 : 2
            snapshot.deleteItems([snapshot.itemIdentifiers(inSection: .durationTemp)[indexOfItemToDelete]])
            self.dataSource.apply(snapshot, animatingDifferences: false)
            
            reloadDurationTempSection()
            
        }
    }
    
    private func expandTempPicker() {
        if !tempPickerShown {
            
            dataSource.apply(createUpdatedSnapshot(shouldShowTempPicker: true), animatingDifferences: false)
            
            reloadDurationTempSection()
        }
    }
    
    
    // MARK: EndTempPicker
    
    private func collapseEndTempPicker() {
        if endTempPickerShown {
            
            var snapshot = dataSource.snapshot()
            
            let indexOfItemToDelete = snapshot.numberOfItems(inSection: .durationTemp) - 2
            snapshot.deleteItems([snapshot.itemIdentifiers(inSection: .durationTemp)[indexOfItemToDelete]])
            self.dataSource.apply(snapshot, animatingDifferences: false)
            
            reloadDurationTempSection()
        }
    }
    
    private func expandEndTempPicker() {
        if !endTempPickerShown {
            
            dataSource.apply(createUpdatedSnapshot(shouldShowEndTempPicker: true), animatingDifferences: false)
            
            reloadDurationTempSection()
        }
    }
    
    private func reloadDurationTempSection() {
        DispatchQueue.main.async {
            var snapshot = self.dataSource.snapshot()
            
            snapshot.reloadSections([.durationTemp])
            self.dataSource.apply(snapshot, animatingDifferences: false)
        }
    }
    
}

// MARK: - DataSource and Snapshot
private extension StepDetailViewController {
    
    ///create the diffableDataSource
    func makeDiffableDataSource() -> StepDetailDataSource {

        // the data source only reads the step's id, which never changes; once this screen is gone
        // the binding returns the last step read from the database and the setter doesn't save anything
        let fallbackStep = self.lastKnownStep

        // MARK: Creating Cells

        return StepDetailDataSource(tableView: tableView, appData: appData,
                                    step: Binding(get: { [weak self] in
            self?.step ?? fallbackStep
        }, set: { [weak self] newStep in
            self?.step = newStep
        }),
                                    cellProvider: { [weak self] (tableView, indexPath, item) -> UITableViewCell? in
            guard let self else { return nil }

            // uses the closure's `tableView` parameter, so it doesn't capture self
            func dequeueAndSetupDetailCell<Cell: CustomCell>(at indexPath: IndexPath, withIdentifier: String, with detailItem: DetailItem) -> Cell {
                let cell = tableView.dequeueReusableCell(withIdentifier: withIdentifier, for: indexPath) as! Cell
                cell.textLabel?.text = detailItem.text
                cell.detailTextLabel?.text = detailItem.detailLabel
                return cell
            }

            if let textFieldItem = item as? TextFieldItem {
                // notes or name
                
                if indexPath.section == StepDetailSection.name.rawValue, let cell = tableView.dequeueReusableCell(withIdentifier: Strings.nameCell, for: indexPath) as? TextFieldCell{
                    //name
                    cell.textField.text = textFieldItem.text
                    cell.textField.placeholder = Strings.name
                    cell.textField.accessibilityIdentifier = AccessibilityID.nameField
                    cell.textChanged = { [weak self] text in
                        self?.step.name = text
                    }
                    return cell
                } else {
                    // notes
                    return TextViewCell(
                        textContent: Binding(get: { [weak self] in self?.step.notes ?? "" }, set: { [weak self] newText in
                            guard let self else { return }
                            self.step.notes = newText
                            self.updateNotes()
                        }),
                        placeholder: Strings.notes,
                        reuseIdentifier: Strings.notesCell
                    )
                }
            } else if let detailItem = item as? DetailItem {
                if indexPath.section == StepDetailSection.durationTemp.rawValue {
                    //duration or temp
                    let row = (detailItem as? RoleDetailItem<StepDetailRow>)?.role
                    if row == .duration {
                        //duration
                        let cell = dequeueAndSetupDetailCell(at: indexPath, withIdentifier: Strings.durationCell, with: detailItem)
                        cell.accessibilityIdentifier = AccessibilityID.stepDurationCell
                        cell.detailTextLabel?.textColor = self.datePickerShown ? .baTintBackgroundColor : .secondaryCellTextColor
                        return cell
                    } else if row == .temperature {
                        //temp
                        let cell = dequeueAndSetupDetailCell(at: indexPath, withIdentifier: Strings.tempCell, with: detailItem)
                        cell.detailTextLabel?.textColor = self.tempPickerShown ? .baTintBackgroundColor : .secondaryCellTextColor
                        return cell
                    } else {
                        // isKneadingStep switch cell or endTemp switch cell
                        if let cell = tableView.dequeueReusableCell(withIdentifier: Strings.kneadingStepCell, for: indexPath) as? SwitchCell {
                            cell.textLabel?.text = detailItem.text
                            cell.detailTextLabel?.text = detailItem.detailLabel
                            if row == .endTemp {
                                cell.detailTextLabel?.textColor = self.endTempPickerShown ? .baTintBackgroundColor : .secondaryCellTextColor
                            }
                            // the delegate reads the row from the tag, so set it first
                            cell.tag = row?.rawValue ?? 0
                            cell.delegate = self
                            return cell
                        }
                    }
                } else if indexPath.section == StepDetailSection.ingredients.rawValue {
                    if detailItem is IngredientItem{
                        //ingredient
                        return dequeueAndSetupDetailCell(at: indexPath, withIdentifier: Strings.ingredientCell, with: detailItem)
                    } else if detailItem is SubstepItem {
                        // substep
                        return dequeueAndSetupDetailCell(at: indexPath, withIdentifier: Strings.substepCell, with: detailItem)
                    } else  {
                        // add ingredient
                        let cell = dequeueAndSetupDetailCell(at: indexPath, withIdentifier: Strings.addIngredientCell, with: detailItem)
                        cell.accessibilityIdentifier = AccessibilityID.addIngredientCell
                        return cell
                    }
                }
            } else if self.datePickerShown, indexPath.row == 1{
                return TimePickerCell(stepId: self.stepId, appData: self.appData, reuseIdentifier: Strings.timePickerCell)
            } else if self.tempPickerShown, indexPath.row == (self.datePickerShown ? 3 : 2), let cell = tableView.dequeueReusableCell(withIdentifier: Strings.tempPickerCell, for: indexPath) as? TempPickerCell {
                cell.id = "rt"
                cell.delegate = self
                return cell
            } else if indexPath.row >= 3, let cell = tableView.dequeueReusableCell(withIdentifier: Strings.endTempCell, for: indexPath) as? TempPickerCell {
                cell.id = "et"
                cell.delegate = self
                return cell
            }
            return CustomCell()
        })
    }
}

/// rows of the duration and temperature section; raw values are stored in the cell's tag (0 means none)
enum StepDetailRow: Int {
    case duration = 1, temperature, kneadingStep, endTemp
}

extension StepDetailViewController: SwitchCellDelegate {
    func switchCell(_ cell: SwitchCell, didToggleSwitch isOn: Bool) {
        if StepDetailRow(rawValue: cell.tag) == .endTemp {
            self.step.endTempEnabled = isOn
            if isOn {
                expandEndTempPicker()
            }
        } else {
            self.step.isKneadingStep = isOn
        }
        self.updateDataSource(animated: false)
    }
    
    func switchValue(in cell: SwitchCell) -> Bool {
        if StepDetailRow(rawValue: cell.tag) == .endTemp {
            return self.step.endTempEnabled
        } else {
            return self.step.isKneadingStep
        }
    }
    
    
}

extension StepDetailViewController: TempPickerCellDelegate {
    func startValue(for cell: TempPickerCell) -> Double {
        if cell.id == "rt" {
            return self.step.temperature ?? Standarts.roomTemp
        } else {
            return self.step.endTemp ?? self.step.temperature ?? Standarts.roomTemp
        }
    }
    
    func tempPickerCell(_ cell: TempPickerCell, didChangeValue value: Double) {
        if cell.id == "rt" {
            self.step.temperature = value
        } else if cell.id == "et" {
            self.step.endTemp = value
        }
        self.updateDataSource(animated: false)
    }
    
    
}


private extension StepDetailViewController {
    // MARK: Snapshot
    
    ///updates notes textFieldSize
    private func updateNotes() {
        DispatchQueue.main.async {
            self.tableView.beginUpdates()
            self.tableView.endUpdates()
        }
    }
    
    /// creates the initial list
    private func applyInitialSnapshot(animated: Bool = true) {
        self.dataSource.apply(createInitialSnapshot(), animatingDifferences: animated)
    }
    
    private func snapshotBase() -> NSDiffableDataSourceSnapshot<StepDetailSection, Item> {
        
        // textfieldItem
        let nameItem = TextFieldItem(text: step.name)
        
        // notesTextFieldItem
        let notesItem = TextFieldItem(text: step.notes)
        
        let ingredientItems = appData.ingredients(with: step.id!).map{ IngredientItem(ingredientId: $0.id!, name: $0.formattedName, detailLabel: $0.detailLabel(for: step, appData: appData)) }
        let substepItems = appData.sortedSubsteps(for: step.id!).map { SubstepItem(stepId: $0.id!, name: $0.formattedName, detailLabel: Strings.substepDetail(mass: appData.totalFormattedMass(for: $0.id!), temperature: $0.formattedTemp(roomTemp: Standarts.roomTemp)))}
        let addIngredientItem = DetailItem(name: Strings.addIngredient)
        
        // create the snapshot
        var snapshot = NSDiffableDataSourceSnapshot<StepDetailSection, Item>() // create the snapshot
        snapshot.appendSections(StepDetailSection.allCases) //append sections
        
        // name Section
        snapshot.appendItems([nameItem], toSection: .name)
        
        // notes Seciton
        snapshot.appendItems([notesItem], toSection: .notes)
        
        // ingredients
        snapshot.appendItems(substepItems, toSection: .ingredients)
        snapshot.appendItems(ingredientItems, toSection: .ingredients)
        snapshot.appendItems([addIngredientItem], toSection: .ingredients)
        
        return snapshot
    }
    
    private func createUpdatedSnapshot(shouldShowDatePicker: Bool = false, shouldShowTempPicker: Bool = false, shouldShowEndTempPicker: Bool = false) -> NSDiffableDataSourceSnapshot<StepDetailSection, Item> {
        var snapshot = snapshotBase()
        
        // durationTemp
        var items: [Item] = [durationItem]
        if datePickerShown || shouldShowDatePicker {
            items.append(Item())
        }
        
        items.append(tempItem)
        if tempPickerShown || shouldShowTempPicker {
            items.append(Item())
        }
        
        items.append(endTempSwitchItem)
        if step.endTempEnabled && endTempPickerShown || shouldShowEndTempPicker {
            items.append(Item())
        }
        
        items.append(kneadingStepSwitchItem)
        
        snapshot.appendItems(items, toSection: .durationTemp)
        return snapshot
    }
    
    /// detailItem for duration
    private var durationItem: DetailItem {
        RoleDetailItem(role: StepDetailRow.duration, name: Strings.duration, detailLabel: step.formattedDuration)
    }
    
    /// detailItem for temp
    private var tempItem: DetailItem {
        RoleDetailItem(role: StepDetailRow.temperature, name: Strings.temperature, detailLabel: step.formattedTemp(roomTemp: Standarts.roomTemp))
    }
    
    private var kneadingStepSwitchItem: DetailItem {
        RoleDetailItem(role: StepDetailRow.kneadingStep, name: Strings.isKneadingStep)
    }
    
    private var endTempSwitchItem: DetailItem {
        RoleDetailItem(role: StepDetailRow.endTemp, name: Strings.endTemp, detailLabel: step.formattedEndTemp)
    }
    
    private func createInitialSnapshot() -> NSDiffableDataSourceSnapshot<StepDetailSection, Item> {
        
        var snapshot = snapshotBase()
        
        // durationTemp
        snapshot.appendItems([durationItem, tempItem, endTempSwitchItem, kneadingStepSwitchItem], toSection: .durationTemp)
        
        if step.endTempEnabled {
            snapshot.appendItems([Item()], toSection: .durationTemp)
        }
        
        return snapshot
    }
    
}

fileprivate extension Ingredient {
    func detailLabel(for step: Step, appData: BackAppData) -> String {
        self.formattedAmount + " " + (self.type == .bulkLiquid ? self.tempText(in: step) : "")
    }
}

fileprivate class StepDetailDataSource: UITableViewDiffableDataSource<StepDetailSection, Item> {
    
    @Binding var step: Step
    
    private var appData: BackAppData
    
    init(tableView: UITableView, appData: BackAppData, step: Binding<Step>,
         cellProvider: @escaping UITableViewDiffableDataSource<StepDetailSection, Item>.CellProvider) {
        self._step = step
        self.appData = appData
        super.init(tableView: tableView, cellProvider: cellProvider)
    }
    
    // MARK: section title
    
    override func tableView(_ tableView: UITableView, titleForHeaderInSection section: Int) -> String? {
        StepDetailSection.allCases.map { $0.headerTitle }[section]
    }
    
    // MARK: Deleting Ingredients and removing substeps
    
    override func tableView(_ tableView: UITableView, commit editingStyle: UITableViewCell.EditingStyle, forRowAt indexPath: IndexPath) {
        guard editingStyle == .delete else { return }
        guard let item = itemIdentifier(for: indexPath) else { return }
        if let ingredientItem = item as? IngredientItem {
            
            //delete ingredient
            var snapshot = self.snapshot()
            snapshot.deleteItems([item])
            
            apply(snapshot, animatingDifferences: true) {
                if let ingredient = self.appData.record(with: ingredientItem.ingredientId, of: Ingredient.self) {
                    self.appData.delete(ingredient)
                }
            }
        } else if let substepItem = item as? SubstepItem {
            
            //delete substep
            var snapshot = self.snapshot()
            snapshot.deleteItems([item])
            
            apply(snapshot, animatingDifferences: true) {
                if var substep = self.appData.record(with: substepItem.stepId, of: Step.self) {
                    substep.superStepId = nil
                    self.appData.update(substep)
                }
            }
        }
    }
    
    override func tableView(_ tableView: UITableView, canEditRowAt indexPath: IndexPath) -> Bool {
        self.itemIdentifier(for: indexPath) is IngredientItem || self.itemIdentifier(for: indexPath) is SubstepItem
    }
    
    // MARK: Moving Ingredients
    
    override func tableView(_ tableView: UITableView, canMoveRowAt indexPath: IndexPath) -> Bool {
        self.itemIdentifier(for: indexPath) is IngredientItem
    }
    
    override func tableView(_ tableView: UITableView, moveRowAt sourceIndexPath: IndexPath, to destinationIndexPath: IndexPath) {
        guard (itemIdentifier(for: sourceIndexPath) as? IngredientItem) != nil else { updateList(); return }
        guard StepDetailSection.allCases[destinationIndexPath.section] == .ingredients else { updateList(); return }
        let ingredients = appData.ingredients(with: step.id!)
        let subCount = appData.sortedSubsteps(for: step.id!).count
        let destination = destinationIndexPath.row - subCount
        let source = sourceIndexPath.row - subCount
        guard destination < ingredients.count else { updateList(); return }
        guard ingredients.count > source else { updateList(); return }
        
        appData.moveIngredient(with: step.id!, from: source, to: destination)
    }
    
    private func updateList() {
        NotificationCenter.default.post(name: .listShouldUpdate, object: nil)
    }
}

public extension Notification.Name {
    static var listShouldUpdate: Notification.Name {
        Notification.Name.init("listShouldUpdate")
    }
    static var stepChanged = Notification.Name.init(rawValue: "stepChanged")
}
