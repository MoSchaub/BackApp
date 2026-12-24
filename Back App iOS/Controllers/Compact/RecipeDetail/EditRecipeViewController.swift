// SPDX-FileCopyrightText: 2024 Moritz Schaub <moritz@pfaender.net>
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import SwiftUI
import BakingRecipeFoundation
import BakingRecipeStrings
import BackAppCore

class EditRecipeViewController: BackAppVC {

    // MARK: Properties

    // class for managing table creation and updates
    private(set) lazy var dataSource = makeDataSource()

    // queue for performing image compression, serial so an older photo can't finish after and replace a newer one
    private lazy var compressionQueue: OperationQueue = {
        let queue = OperationQueue()
        queue.maxConcurrentOperationCount = 1
        return queue
    }()

    // for picking images
    private var imagePickerController: UIImagePickerController?

    // id of the recipe for pulling the recipe from the database
    private let recipeId: RecordID

    // recipe pulled from teh database, updates the database on set
    private var recipe: Recipe {
        get {
            self.appData.record(with: recipeId) ?? Recipe.example.recipe
        }
        set {
            // after the recipe was deleted the getter returns the example, a cell can still report a change then
            guard newValue.id == recipeId else { return }
            if newValue != self.recipe {
                // `update` writes synchronously, so the completion runs right here on the caller, which is the main queue
                appData.update(newValue) { [weak self] error in
                    guard let self = self else { return }
                    self.updateNavBar()
                    // nothing was saved, e.g. the recipe was deleted while a cell still reported a change
                    guard error == nil else { return }
                    // the first input builds the recipe's detail screen, do that after the setter returned
                    DispatchQueue.main.async { [weak self] in self?.registerUserInput() }
                }
            }
        }
    }

    // wether swipe delete action is in progress
    private lazy var singleRowDeleteMode = false

    /// whether the user changed the recipe or added a step in this editor
    private(set) var hasUserInput = false

    /// called once, on the first change by the user, e.g. to keep a new recipe that is no longer blank
    var didReceiveFirstInput: (() -> Void)?

    // func for dissmissing after pressing delete button
    private var dismissDetail: (() -> ())?

    //initializer
    init(recipeId: RecordID, appData: BackAppData, dismissDetail: (() -> ())? = nil ) {
        self.recipeId = recipeId
        self.dismissDetail = dismissDetail
        super.init(appData: appData)
    }

    /// remembers that the user changed something and reports the first change
    func registerUserInput() {
        guard !hasUserInput else { return }
        hasUserInput = true
        didReceiveFirstInput?()
        didReceiveFirstInput = nil
    }

    required init?(coder: NSCoder) {
        fatalError(Strings.init_coder_not_implemented)
    }

    /// whether the recipe is still in the database; after it was deleted the getter returns the example,
    /// whose steps aren't stored, so the rows can't be built from it and the screen keeps showing the old ones
    private var recipeExists: Bool {
        appData.record(with: recipeId, of: Recipe.self) != nil
    }

    override func updateDataSource(animated: Bool) {
        guard recipeExists else { return }
        var snapshot = NSDiffableDataSourceSnapshot<RecipeDetailSection, Item>()
        snapshot.appendSections(RecipeDetailSection.allCases)
        snapshot.appendItems([recipe.nameItem()], toSection: .name)
        snapshot.appendItems([recipe.imageItem(appData: appData), recipe.infoStripItem(appData: appData)], toSection: .imageControlStrip)
        snapshot.appendItems([recipe.amountItem()], toSection: .times)
        snapshot.appendItems(recipe.stepItems(appData: appData), toSection: .steps)
        snapshot.appendItems([RoleDetailItem(role: EditRecipeRow.addStep, name: Strings.addStep)],toSection: .steps)
        snapshot.appendItems([recipe.infoItem], toSection: .info)
        dataSource.apply(snapshot, animatingDifferences: animated)
    }

    /// replaces the step rows with the stored order, without animation
    ///
    /// The other rows get new random ids on every `updateDataSource(animated:)`, so rebuilding the whole
    /// snapshot would delete and insert them and make the table jump while the user reorders steps.
    ///
    /// After a drag the table already shows the new order, but the data source's snapshot still has the old one.
    /// Applying a diff would move the rows a second time and show the old order again, so this reloads
    /// the table from the snapshot instead.
    func updateStepSection() {
        guard recipeExists else { return }
        var snapshot = dataSource.snapshot()
        let rows = snapshot.itemIdentifiers(inSection: .steps)
        snapshot.deleteItems(rows.filter { $0 is StepItem })

        let stepItems = recipe.stepItems(appData: appData)
        if let addStepItem = rows.first(where: { !($0 is StepItem) }) {
            snapshot.insertItems(stepItems, beforeItem: addStepItem)
        } else {
            snapshot.appendItems(stepItems, toSection: .steps)
        }
        keepingStepsHeaderInPlace {
            dataSource.applySnapshotUsingReloadData(snapshot)
        }

        // stay in edit mode after the update
        if isEditing, !tableView.isEditing {
            tableView.setEditing(true, animated: false)
        }
    }

    /// Reloads the table without moving the steps section on the screen.
    ///
    /// Reloading re-estimates the heights of the self-sizing rows, also of those scrolled off above the steps
    /// (e.g. on an iPhone Pro Max), so the same content offset can show another part of the table afterwards.
    private func keepingStepsHeaderInPlace(_ reload: () -> Void) {
        guard let section = dataSource.snapshot().indexOfSection(.steps) else { return reload() }
        let contentOffset = tableView.contentOffset
        let headerPosition = tableView.rectForHeader(inSection: section).minY - contentOffset.y

        reload()
        tableView.layoutIfNeeded()

        // scrolling there can lay out and measure further rows above the steps, which moves the header once more
        for _ in 0..<2 {
            let offset = tableView.rectForHeader(inSection: section).minY - headerPosition
            tableView.setContentOffset(CGPoint(x: contentOffset.x, y: offset), animated: false)
            tableView.layoutIfNeeded()
        }
    }

    // MARK: - NavigationBar

    /// share item to share the recipe as a file
    func shareItem() -> UIBarButtonItem {
        UIBarButtonItem(barButtonSystemItem: .action, target: self, action: #selector(shareRecipeFile))
    }

    /// favourite item to add  the recipe to the favorites
    private func favouriteItem() -> UIBarButtonItem {
        let item = UIBarButtonItem(image: UIImage(systemName: recipe.isFavorite ? "star.fill" : "star"), style: .plain, target: self, action: #selector(favouriteRecipe))
        item.title = recipe.isFavorite ? Strings.removeFavorite : Strings.addFavorite
        return item
    }

    /// delete item; deletes the recipe and dissmisses
    private func deleteItem() -> UIBarButtonItem {
        UIBarButtonItem(barButtonSystemItem: .trash, target: self, action: #selector(deletePressed))
    }

    override func setRightBarButtonItems() {
        // keep the items `setupToolbar` put in the navigation bar:
        // share, favourite and delete on iPad and large iPhones in landscape, the settings button otherwise
    }

    override func setupToolbar() {
        // the handler is stored on this controller, so it mustn't keep it alive
        self.setUpItemToolbar(item1: shareItem(), item2: favouriteItem(), item3: deleteItem(), openSettings: { [weak self] in
            guard let self else { return }
            self.present(SettingsViewController.makeSheet(appData: self.appData), animated: true)
        })
    }

    override func updateNavBarTitle() {
        self.title = self.recipe.formattedName
    }

    // MARK: - Cell Registration
    override func registerCells() {
        tableView.register(DetailCell.self, forCellReuseIdentifier: Strings.detailCell)
        tableView.register(ImageCell.self, forCellReuseIdentifier: Strings.imageCell)
        tableView.register(StepCell.self, forCellReuseIdentifier: Strings.stepCell)
        tableView.register(InfoStripCell.self, forCellReuseIdentifier: Strings.infoStripCell)
        tableView.register(AmountCell.self, forCellReuseIdentifier: Strings.amountCell)
        tableView.register(TextViewCell.self, forCellReuseIdentifier: Strings.infoCell)
    }

    override func attachPublishers() {
        super.attachPublishers()
        // only react to this table's data source, other edit screens may show different recipes
        NotificationCenter.default.publisher(for: .editRecipeShouldUpdate, object: dataSource)
            .sink { [weak self] _ in
                guard let self = self else { return }
                self.updateStepSection()
            }
            .store(in: &tokens)
        NotificationCenter.default.publisher(for: .horizontalSizeClassDidChange)
            .sink { [weak self] _ in
                guard let self = self else { return }
                self.updateNavBar()
            }
            .store(in: &tokens)
        Standarts.standartsChangedPublisher
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                guard let self = self else { return }
                var snapshot = self.dataSource.snapshot()
                snapshot.reloadSections([.steps])
                self.dataSource.apply(snapshot)
            }
            .store(in: &tokens)
    }

}

// MARK: - DataSource

private extension EditRecipeViewController {
    /// create the dataSource for this VC and provide the recipe and various update fuctions
    private func makeDataSource() -> EditRecipeDataSource {
        let dataSource = EditRecipeDataSource(tableView: self.tableView) { [weak self] tableView, indexPath, item in
            guard let self else { return nil }
            if let textFieldItem = item as? TextFieldItem {

                //name text field
                let cell = TextFieldCell(text: textFieldItem.text, placeholder: Strings.name, reuseIdentifier: Strings.nameCell, textChanded: { [weak self] in self?.recipe.name = $0 })
                cell.textField.accessibilityIdentifier = AccessibilityID.nameField
                return cell
            } else if let imageItem = item as? ImageItem {

                //imageCell
                return ImageCell(reuseIdentifier: Strings.imageCell, data: imageItem.imageData)
            } else if let amountItem = item as? AmountItem {

                //amount cell
                return AmountCell(text: amountItem.text, reuseIdentifier: Strings.amountCell) { [weak self] timesText in
                    // the screen is gone, there is no recipe to update, leave the text as it is
                    guard let self else { return timesText }
                    guard Double(timesText.trimmingCharacters(in: .letters).trimmingCharacters(in: .whitespacesAndNewlines)) != nil else { return self.recipe.timesText}
                    self.recipe.times = Decimal(floatLiteral: Double(timesText.trimmingCharacters(in: .letters).trimmingCharacters(in: .whitespacesAndNewlines)) ?? 0)
                    return self.recipe.timesText
                }
            } else if item is InfoItem{

                //info cell
                return TextViewCell(textContent: Binding(get: { [weak self] in self?.recipe.info ?? "" }, set: { [weak self] newInfo in
                    guard let self else { return }
                    self.recipe.info = newInfo
                    self.updateInfo(indexPath: indexPath)
                }), placeholder: Strings.info, reuseIdentifier: Strings.infoCell, isEditable: true)
            } else if let infoStripItem = item as? InfoStripItem {

                //infostrip
                return InfoStripCell(infoStripItem: infoStripItem, reuseIdentifier: Strings.infoStripCell)
            } else if let stepItem = item as? StepItem {

                // steps
                return StepCell(vstack: stepItem.step.vstack(editing: self.isEditing), reuseIdentifier: Strings.stepCell)
            } else if let detailItem = item as? DetailItem, let cell = tableView.dequeueReusableCell(withIdentifier: Strings.detailCell, for: indexPath) as? DetailCell {

                // add step cell
                cell.textLabel?.text = detailItem.text
                cell.accessibilityIdentifier = (detailItem as? RoleDetailItem<EditRecipeRow>)?.role == .addStep ? AccessibilityID.addStepCell : nil
                // rows can't be selected in edit mode, so don't show the chevron there.
                // `editingAccessoryType` doesn't apply, the row itself isn't editable (`canEditRowAt`),
                // so the section is reloaded in `setEditing` and the accessory set here.
                cell.accessoryType = self.isEditing ? .none : .disclosureIndicator

                // gray out the text if editMode enabled
                if self.isEditing {
                    cell.textLabel?.textColor = UIColor.secondaryCellTextColor
                    cell.accessibilityTraits.insert(.notEnabled)
                } else {
                    cell.textLabel?.textColor = UIColor.primaryCellTextColor
                    cell.accessibilityTraits.remove(.notEnabled)
                }
                return cell
            }
            return UITableViewCell()
        }
        dataSource.defaultRowAnimation = .none
        dataSource.recipeId = self.recipeId
        dataSource.appData = self.appData

        return dataSource
    }

    private func updateInfo(indexPath: IndexPath) {
        DispatchQueue.main.async {
            self.tableView.beginUpdates()
            self.tableView.endUpdates()
        }
    }

}

// MARK: - Reload Steps when entering editMode
extension EditRecipeViewController {

    override func setEditing(_ editing: Bool, animated: Bool) {
        super.setEditing(editing, animated: animated)
        if self.singleRowDeleteMode { return }
        reloadStepSection()
    }

    override func tableView(_ tableView: UITableView, willBeginEditingRowAt indexPath: IndexPath) {
        self.singleRowDeleteMode = true;
    }

    override func tableView(_ tableView: UITableView, didEndEditingRowAt indexPath: IndexPath?) {
        self.singleRowDeleteMode = false;
    }

    /// reloads the step rows and the header with its Edit/Done button
    private func reloadStepSection() {
        var snapshot = dataSource.snapshot()
        snapshot.reloadSections([.steps])
        dataSource.apply(snapshot, animatingDifferences: false)
    }

    /// edit mode only lasts while the screen is shown
    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        if isEditing {
            setEditing(false, animated: false)
        }
    }

    /// only offers step rows as drop targets, never the add step row or other sections
    override func tableView(_ tableView: UITableView, targetIndexPathForMoveFromRowAt sourceIndexPath: IndexPath, toProposedIndexPath proposedDestinationIndexPath: IndexPath) -> IndexPath {
        guard let stepsSection = RecipeDetailSection.allCases.firstIndex(of: .steps) else { return sourceIndexPath }
        let lastStepRow = dataSource.snapshot().itemIdentifiers(inSection: .steps).filter { $0 is StepItem }.count - 1
        guard lastStepRow >= 0 else { return sourceIndexPath }

        if proposedDestinationIndexPath.section < stepsSection {
            return IndexPath(row: 0, section: stepsSection)
        } else if proposedDestinationIndexPath.section > stepsSection {
            return IndexPath(row: lastStepRow, section: stepsSection)
        }
        return IndexPath(row: min(proposedDestinationIndexPath.row, lastStepRow), section: stepsSection)
    }
}


// MARK: helpers for navbarItems

private extension EditRecipeViewController {

    @objc private func favouriteRecipe(_ sender: UIBarButtonItem) {
        recipe.isFavorite.toggle()
    }

    @objc private func shareRecipeFile(sender: UIBarButtonItem) {
        // after the recipe was deleted self.recipe is the example, which isn't stored, so no recipe is exported
        guard let url = appData.exportRecipesToFile(recipes: [self.recipe]) else { return }
        let vc = UIActivityViewController(activityItems: [url], applicationActivities: nil)
        vc.popoverPresentationController?.barButtonItem = sender
        present(vc, animated: true)
    }

    @objc private func deletePressed(sender: UIBarButtonItem) {
        let sheet = UIAlertController(preferredStyle: .actionSheet)

        sheet.addAction(UIAlertAction(title: Strings.Alert_ActionDelete, style: .destructive, handler: { _ in
            sheet.dismiss(animated: true) {
                self.appData.delete(self.recipe)
                self.dismissDetail?()
            }
        }))

        sheet.addAction(UIAlertAction(title: Strings.Alert_ActionCancel, style: .cancel, handler: { (_) in
            sheet.dismiss(animated: true)
        }))

        sheet.popoverPresentationController?.barButtonItem = sender

        present(sheet, animated: true)
    }
}

extension EditRecipeViewController {
    override func tableView(_ tableView: UITableView, viewForHeaderInSection section: Int) -> UIView? {
        guard RecipeDetailSection.allCases[section] == .steps else { return nil }
        // recipeId, not recipe.id: after the recipe was deleted the getter returns the example
        let steps = appData.steps(with: recipeId)
        return customHeader(enabled: !steps.isEmpty, title: Strings.steps, frame: tableView.frame, editButtonIdentifier: AccessibilityID.editStepsButton)
    }

}

/// fixed rows of the edit recipe screen that are not backed by recipe data
enum EditRecipeRow {
    case addStep
}

// MARK: - Cell Selection

extension EditRecipeViewController {
    override func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        if let item = dataSource.itemIdentifier(for: indexPath) {
            if item is ImageItem {
                imageTapped(sender: indexPath)
            } else if let stepItem = item as? StepItem {
                showStepDetail(id: stepItem.step.id)
            } else if let rowItem = item as? RoleDetailItem<EditRecipeRow>, rowItem.role == .addStep {
                showStepDetail(id: nil)
            }
        }
    }
}

private extension EditRecipeViewController {
    private func imageTapped(sender: IndexPath) {
        if imagePickerController != nil {
            imagePickerController?.delegate = nil
            imagePickerController = nil
        }
        imagePickerController = UIImagePickerController()

        let alert = UIAlertController(title: Strings.image_alert_title, message: nil, preferredStyle: .actionSheet)

        if UIImagePickerController.isSourceTypeAvailable(.camera) {
            alert.addAction(UIAlertAction(title: Strings.take_picture, style: .default, handler: { (_) in
                self.presentImagePicker(controller: self.imagePickerController!, for: .camera)
            }))
        }

        if UIImagePickerController.isSourceTypeAvailable(.photoLibrary) {
            alert.addAction(UIAlertAction(title: Strings.select_image, style: .default, handler: { (_) in
                self.presentImagePicker(controller: self.imagePickerController!, for: .photoLibrary)
            }))
        }

        alert.addAction(UIAlertAction(title: Strings.Alert_ActionRemove, style: .destructive, handler: { (_) in
            self.changeRecipeImage(to: nil)
        }))

        alert.addAction(UIAlertAction(title: Strings.Alert_ActionCancel, style: .cancel, handler: { (_) in
            if let indexPath = self.tableView.indexPathForSelectedRow {
                self.tableView.cellForRow(at: indexPath)?.isSelected = false
            }
        }))

        alert.popoverPresentationController?.sourceView = tableView.cellForRow(at: sender)

        present(alert, animated: true)

    }

    // changes the image of an recipe
    private func changeRecipeImage(to image: UIImage?) {
        compressionQueue.cancelAllOperations()
        compressionQueue.addOperation { [weak self] in
            do {
                // only the compression runs in the background, the recipe is read and saved on the main queue
                let imageData = try image?.fixOrientation().compressedDataToKb(value: 100)
                DispatchQueue.main.async {
                    guard let self = self else { return }
                    // also deselects the row, whether the image changes or not
                    defer { self.updateDataSource(animated: false) }
                    // removing the image of a recipe without one is no input
                    guard imageData != self.appData.imageData(for: self.recipeId) else { return }
                    // nothing is saved if the recipe was deleted in the meantime
                    guard self.appData.setImageData(imageData, for: self.recipeId) else { return }
                    self.registerUserInput()
                }
            } catch {
                print(error.localizedDescription)
            }
        }
    }

    private func showStepDetail(id: RecordID?) {
        var step: Step
        if let id {
            // the row can still show a step that was just deleted
            guard let existing = appData.record(with: id, of: Step.self) else {
                updateDataSource(animated: false)
                return
            }
            step = existing
        } else {
            step = Step(recipeId: recipeId, number: 0)
            step.number = (appData.notSubsteps(for: self.recipeId).last?.number ?? -1) + 1

            // insert it, nothing is saved if e.g. the recipe was deleted in the meantime
            guard appData.insert(&step) else { return }

            registerUserInput()
        }

        let stepDetailVC = StepDetailViewController(stepId: step.id, appData: appData)

        //navigate to the conroller
        navigationController?.pushViewController(stepDetailVC, animated: true)
    }
}

extension EditRecipeViewController: UIImagePickerControllerDelegate, UINavigationControllerDelegate {
    private func presentImagePicker(controller: UIImagePickerController, for source: UIImagePickerController.SourceType) {
        controller.delegate = self
        controller.sourceType = source

        present(controller, animated: true)
    }

    func imagePickerControllerDidCancel(_ picker: UIImagePickerController) { //cant be private
        picker.dismiss(animated: true, completion: {
            self.terminate(picker)
        })
    }

    private func terminate(_ picker: UIImagePickerController) {
        picker.delegate = nil
        imagePickerController = nil
    }

    func imagePickerController(_ picker: UIImagePickerController, didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey : Any]) { // can't be private
        if let uiImage = info[.originalImage] as? UIImage {
            changeRecipeImage(to: uiImage)

            picker.dismiss(animated: true) {
                self.terminate(picker)
            }
        } else {
            imagePickerControllerDidCancel(picker)
        }
    }
}

