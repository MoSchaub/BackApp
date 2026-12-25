// SPDX-FileCopyrightText: 2024 Moritz Schaub <moritz@pfaender.net>
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import SwiftUI
import BakingRecipeStrings
import BakingRecipeFoundation
import BackAppCore
import BakingRecipeUIFoundation
import Combine

class SettingsViewController: UITableViewController {
    
    // MARK: Properties
    
    /// table view dataSource
    private lazy var dataSource = makeDiffableDataSource()
    
    private var roomTempPickerShown = false
    
    private var appData: BackAppData
    
    /// storage for cancellable tokens
    private var tokens = Set<AnyCancellable>()
    
    
    //MARK: Initializer
    
    init(appData: BackAppData) {
        self.appData = appData
        super.init(style: .insetGrouped)
    }
    
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }
    
    deinit {
        for token in tokens {
            token.cancel()
        }
    }
    
}

// MARK: Setup functions

extension SettingsViewController {
    override func loadView() {
        super.loadView()
        tableView.accessibilityIdentifier = AccessibilityID.settingsTable
        registerCells()
        setupNavigationBar()
    }
    
    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        updateList(animated: false) //update the tableView
    }
    
    override func tableView(_ tableView: UITableView, heightForRowAt indexPath: IndexPath) -> CGFloat {
        return UITableView.automaticDimension
    }
}

private extension SettingsViewController {
    
    // MARK: CellRegistration
    
    func registerCells() {
        tableView.register(DetailCell.self, forCellReuseIdentifier: Strings.tempCell) //tempCell
        tableView.register(TempPickerCell.self, forCellReuseIdentifier: Strings.tempPickerCell) //tempPicker

        tableView.register(SwitchCell.self, forCellReuseIdentifier: Strings.switchCell) //switchCell for kneading Heat
        tableView.register(KneadingHeatingCell.self, forCellReuseIdentifier: Strings.kneadingHeatingCell) //kneading heating textField

        tableView.register(CustomCell.self, forCellReuseIdentifier: Strings.apperanceCell) //apearance Cells
        
        tableView.register(DetailCell.self, forCellReuseIdentifier: Strings.detailCell) //about

        tableView.register(DetailCell.self, forCellReuseIdentifier: Strings.languageCell)
    }
    
    // MARK: NavigationBar
    
    func setupNavigationBar() {
        DispatchQueue.main.async { [weak self] in
            guard let self = self else { return }
            //title
            self.title = Strings.settings
            
            //large Title, only once the screen is in its navigation controller
            if let navigationController = self.navigationController {
                navigationController.navigationBar.prefersLargeTitles = true
                navigationController.navigationItem.largeTitleDisplayMode = .always
            }

            // Add Close button for modal presentation
            let closeItem = UIBarButtonItem(barButtonSystemItem: .close, target: self, action: #selector(self.dismissSelf))
            closeItem.accessibilityIdentifier = AccessibilityID.closeSettingsButton
            self.navigationItem.leftBarButtonItem = closeItem
        }
    }

    @objc private func dismissSelf() {
        self.dismiss(animated: true)
    }
    
}


//MARK: Cell Selection
extension SettingsViewController {
    
    override func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        
        guard let item = dataSource.itemIdentifier(for: indexPath), item is TextItem else {
            return
        }
        
        let section = indexPath.section
        if section == SettingsSection.language.rawValue {
            
            //language
            UIApplication.shared.open(URL(string: UIApplication.openSettingsURLString)!)
        } else if section == SettingsSection.temp.rawValue, indexPath.row == 0 {
            
            //roomTempCell
            self.roomTempPickerShown.toggle()
        } else if section == SettingsSection.avoidedTimes.rawValue {
            
            // navigate to the times to avoid
            let hostingController = UIHostingController(rootView: AvoidedTimesView())
            self.navigationController?.pushViewController(hostingController, animated: true)
        } else if section == SettingsSection.export.rawValue {
            
            // export all recipes
            exportAllRecipes(sender: tableView.cellForRow(at: indexPath)!)
        } else if section == SettingsSection.about.rawValue {
            
            // navigate to aboutView
            let hostingController = UIHostingController(rootView: AboutView())
            self.navigationController?.pushViewController(hostingController, animated: true)
        } else {
            return
        }
        
        self.deselectRow()
        self.updateList(animated: false)
    }
    
    @objc private func exportAllRecipes(sender: UIView) {
        guard let url = appData.exportAllRecipesToFile() else { return }
        let ac = UIActivityViewController(activityItems: [url], applicationActivities: nil)
        
        ac.popoverPresentationController?.sourceView = sender
        present(ac,animated: true, completion: deselectRow)
    }

}


extension SettingsViewController {
    
    // MARK: DataSource
    
    private func makeDiffableDataSource() -> SettingsDataSource {
        // weak: the data source is owned by this view controller
        SettingsDataSource(tableView: tableView) { [weak self] (tableView, indexPath, item) -> UITableViewCell? in
            guard let self = self else { return CustomCell() }
            let section = indexPath.section
            if section == SettingsSection.export.rawValue, let item = item as? TextItem,
               let cell = tableView.dequeueReusableCell(withIdentifier: Strings.apperanceCell, for: indexPath) as? CustomCell {
                
                // export Cell
                cell.chevronUpCell(text: item.text)
                return cell
            } else if section == SettingsSection.language.rawValue, let item = item as? DetailItem, let cell = tableView.dequeueReusableCell(withIdentifier: Strings.languageCell) as? DetailCell {
                
                // language section
                cell.textLabel?.text = item.text
                cell.detailTextLabel?.text = item.detailLabel
                return cell
            } else if section == SettingsSection.temp.rawValue {
                
                //temp section
                if item is DetailItem {
                    
                    // room temp or knedingTempCell
                    let item = item as! DetailItem
                    if indexPath.row == 0, let cell = tableView.dequeueReusableCell(withIdentifier: Strings.tempCell, for: indexPath) as? DetailCell {
                        
                        //roomtempCell
                        cell.textLabel?.text = item.text
                        cell.accessibilityIdentifier = AccessibilityID.roomTemperatureCell
                        
                        cell.detailTextLabel?.attributedText = NSAttributedString(string: item.detailLabel, attributes: [.foregroundColor: self.roomTempPickerShown ? UIColor.baTintColor! : UIColor.primaryCellTextColor!])
                        
                        return cell
                    } else if let cell = tableView.dequeueReusableCell(withIdentifier: Strings.switchCell) as? SwitchCell {
                        
                        // kneadingHeatingEnabled Cell
                        cell.textLabel?.text = item.text
                        cell.delegate = self
                        return cell
                    }
                } else {
                    
                    //tempPicker or kneatingHeatingCell
                    if indexPath.row > 1,
                       let cell = tableView.dequeueReusableCell(withIdentifier: Strings.kneadingHeatingCell, for: indexPath) as? KneadingHeatingCell {
                        
                        //kneading heating Cell
                        // the subscriptions live as long as the cell shows this row, providing it again replaces them
                        cell.providerTokens.removeAll()
                        Standarts.standartsChangedPublisher
                            .sink { [weak cell] key in
                                guard let cell = cell else { return }
                                switch key {
                                case .kneadingHeating(let newValue):
                                    cell.defaultValue = newValue
                                case .kneadingHeatingEnabled(true):
                                    cell.defaultValue = Standarts.kneadingHeating
                                default:
                                    _ = 1
                                }
                            }.store(in: &cell.providerTokens)
                        
                        if Standarts.kneadingHeatingEnabled {
                            cell.defaultValue = Standarts.kneadingHeating
                        }
                        
                        cell.valueChangedPublisher.sink { (kneadingCell, newValue) in
                            Standarts.kneadingHeating = newValue
                        }.store(in: &cell.providerTokens)
                        
                        return cell
                    } else if self.roomTempPickerShown, let cell = tableView.dequeueReusableCell(withIdentifier: Strings.tempPickerCell, for: indexPath) as? TempPickerCell {
                        
                        //tempPickerCell
                        cell.delegate = self
                        
                        return cell
                    }
                }
            } else if section == SettingsSection.avoidedTimes.rawValue, let cell = tableView.dequeueReusableCell(withIdentifier: Strings.detailCell, for: indexPath) as? DetailCell, let item = item as? DetailItem {
                
                // times to avoid
                cell.textLabel?.text = item.text
                cell.detailTextLabel?.text = item.detailLabel
                cell.accessibilityIdentifier = AccessibilityID.avoidedTimesCell
                return cell
            } else if section == SettingsSection.about.rawValue, let cell = tableView.dequeueReusableCell(withIdentifier: Strings.detailCell, for: indexPath) as? DetailCell, let item = item as? DetailItem {
                
                // about back app
                cell.textLabel?.text = item.text
                // the reused cell can still show the times to avoid
                cell.detailTextLabel?.text = item.detailLabel
                cell.accessibilityIdentifier = AccessibilityID.aboutCell
                return cell
            }
            return CustomCell()
        }
    }
    
}


// MARK: TempPickerCell
extension SettingsViewController: TempPickerCellDelegate {
    
    func tempPickerCell(_ cell: TempPickerCell, didChangeValue value: Double) {
        Standarts.roomTemp = value
        self.updateList(animated: false)
    }
    
    func startValue(for cell: TempPickerCell) -> Double {
        Standarts.roomTemp
    }
    
}


// MARK: SwitchCell
extension SettingsViewController: SwitchCellDelegate {
    
    func switchCell(_ cell: SwitchCell, didToggleSwitch isOn: Bool) {
        Standarts.kneadingHeatingEnabled = isOn
        self.updateList(animated: false)
    }
    
    func switchValue(in cell: SwitchCell) -> Bool {
        Standarts.kneadingHeatingEnabled
    }
    
}

// MARK: Section Header
private class SettingsDataSource: UITableViewDiffableDataSource<SettingsSection, Item> {
    
    override init(tableView: UITableView, cellProvider: @escaping UITableViewDiffableDataSource<SettingsSection, Item>.CellProvider) {
        super.init(tableView: tableView, cellProvider: cellProvider)
    }
    
    override func tableView(_ tableView: UITableView, titleForHeaderInSection section: Int) -> String? {
        return SettingsSection.allCases.map { $0.headerTitle }[section]
    }
}

extension SettingsViewController {
    // MARK: Snapshot
    
    private func updateList(animated: Bool = true) {
        DispatchQueue.main.async {
            self.dataSource.apply(self.createSnapshot(), animatingDifferences: animated)
        }
    }
    
    private func snapshotBase() -> NSDiffableDataSourceSnapshot<SettingsSection, Item> {
        
        //apearance Section
        let exportItems = [TextItem(text: Strings.exportAll)]
        
        //language Section
        let languageItems = [DetailItem(name: Strings.language, detailLabel: Bundle.main.preferredLocalizations.first!)]
        
        let aboutItems = [DetailItem(name: Strings.about)]
        
        // times to avoid, e.g. "22:00 – 07:00"
        let avoidedTimeWindows = Standarts.avoidedTimeWindows
        let avoidedTimesSummary = avoidedTimeWindows.isEmpty ? Strings.noAvoidedTimes : avoidedTimeWindows.map { $0.formatted() }.joined(separator: ", ")
        let avoidedTimesItems = [DetailItem(name: Strings.avoidedTimes, detailLabel: avoidedTimesSummary)]
        
        // create the snapshot
        var snapshot = NSDiffableDataSourceSnapshot<SettingsSection, Item>() // create the snapshot
        snapshot.appendSections(SettingsSection.allCases) //append sections
        
        snapshot.appendItems(avoidedTimesItems, toSection: .avoidedTimes)
        
        snapshot.appendItems(exportItems, toSection: .export)
        
        snapshot.appendItems(languageItems, toSection: .language)
        
        snapshot.appendItems(aboutItems, toSection: .about)
        
        return snapshot
    }
    
    private func createSnapshot() -> NSDiffableDataSourceSnapshot<SettingsSection, Item> {
        var snapshot = snapshotBase()
        
        // roomTemp
        var items: [Item] = []
        items.append(roomTempItem)
        if roomTempPickerShown {
            items.append(Item())
        }

        items.append(kneadingHeatingItem)
        if Standarts.kneadingHeatingEnabled {
            items.append(Item())
        }

        snapshot.appendItems(items, toSection: .temp)

        return snapshot
    }
    
    /// detailItem for roomTemp
    private var roomTempItem: DetailItem {
        DetailItem(name: Strings.roomTemperature, detailLabel: Measurement(value: Standarts.roomTemp, unit: .celsius).formatted)
    }
    
    /// detailItem for temp
    private var kneadingHeatingItem: DetailItem {
        DetailItem(name: Strings.kneadingHeating, detailLabel: "")
    }
    
}


extension SettingsViewController {

    /// The settings in a sheet, the same from every screen.
    static func makeSheet(appData: BackAppData) -> UINavigationController {
        let navigationController = UINavigationController(rootViewController: SettingsViewController(appData: appData))
        // a form sheet fits the short list on iPad (HIG: prefer the page or form sheet styles in iPadOS),
        // on iPhone it looks like a page sheet
        navigationController.modalPresentationStyle = .formSheet
        if let sheet = navigationController.sheetPresentationController {
            // half height shows the temperatures right away, dragging up shows the rest
            sheet.detents = [.medium(), .large()]
            // shows that the sheet can be resized, and lets VoiceOver resize it (HIG: include a grabber)
            sheet.prefersGrabberVisible = true
        }
        return navigationController
    }
}
