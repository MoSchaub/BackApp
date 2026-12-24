// SPDX-FileCopyrightText: 2024 Moritz Schaub <moritz@pfaender.net>
//
// SPDX-License-Identifier: AGPL-3.0-or-later
//
//  TextFieldCell.swift
//  
//
//  Created by Moritz Schaub on 05.10.20.
//

import UIKit
import BakingRecipeStrings
import CombineCocoa
import Combine

public class TextFieldCell: CustomCell {
    
    /// The textField of the cell
    public var textField = UITextField(frame: .zero)
    
    private var placeholder = "Placeholder"
    
    internal var tokens = Set<AnyCancellable>()
    
    /// method called when text changed
    public var textChanged: ((String) -> Void)?
    
    override func setup() {
        super.setup()
        addSubview(textField)
        configureTextField()
    }
    
    /// sets the behavior for updating: only calls update Text when editingDidEnd
    /// - Note: internal because its needs to be overwritten in a subclass
    internal func setTextFieldBehavior() {
        textField.controlEventPublisher(for: .editingDidEnd)
            .sink { [weak self] _ in
                guard let self = self else { return }
                self.updateText()
                NotificationCenter.default.post(name: .fieldDoneButtonItemShouldBeRemoved, object: nil)
            }
            .store(in: &tokens)
        textField.controlEventPublisher(for: .editingChanged).sink { [weak self] _ in self?.updateText() }.store(in: &tokens)
        textField.controlEventPublisher(for: .editingDidBegin).sink { [weak self] _ in
            guard let self = self else { return }
            NotificationCenter.default.post(name: .fieldDoneButtonItemShouldBeDisplayed, object: self.textField)
        }.store(in: &tokens)
    }

    init(text: String, placeholder: String, reuseIdentifier: String, textChanded: ((String) -> Void)?) {
        self.textField.text = text
        self.placeholder = placeholder
        self.textChanged = textChanded
        super.init(style: .default, reuseIdentifier: reuseIdentifier)
    }

    override init(style: UITableViewCell.CellStyle, reuseIdentifier: String?) {
        super.init(style: style, reuseIdentifier: reuseIdentifier)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }
    
    deinit {
        
        // cancel listening to control event publishers
        for token in tokens {
            token.cancel()
        }
    }
    
}

private extension TextFieldCell {
    
    /// set up the textfield
    func configureTextField() {
        textField.delegate = self
        
        setTextFieldBehavior()
        
        textField.textColor = .primaryCellTextColor
        textField.tintColor = .primaryCellTextColor
        textField.placeholder = placeholder
        textField.attributedPlaceholder = NSAttributedString(string: placeholder, attributes: [.foregroundColor : UIColor.secondaryCellTextColor!])
        
        setTextFieldConstraints()
    }
    
    /// set up the constraints
    func setTextFieldConstraints() {
        textField.translatesAutoresizingMaskIntoConstraints = false
        textField.centerYAnchor.constraint(equalTo: centerYAnchor).isActive = true
        textField.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 16).isActive = true
        textField.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -16).isActive = true
    }

}

extension TextFieldCell: UITextFieldDelegate {
    
    /// Serial, so text changes are saved in the order they were typed.
    /// A concurrent queue let an older value (e.g. "Mis") overwrite a newer one ("Mischen").
    /// Internal, so tests can hold it to simulate a slow save.
    static let updateQueue = DispatchQueue(label: "TextFieldCell.updateText", qos: .userInitiated)

    /// Runs `work` on the main queue once the text of every field that already ended editing is saved,
    /// including changes the fields pass on to the main queue.
    ///
    /// `updateText` saves on the main queue, and a field can queue its save there once more (e.g. `AmountCell`),
    /// so `work` is queued a second time from the main queue to run after both.
    static func afterPendingUpdates(_ work: @escaping () -> Void) {
        updateQueue.async {
            DispatchQueue.main.async {
                DispatchQueue.main.async(execute: work)
            }
        }
    }

    /// Saves the text on the main queue, in the order the changes happened.
    ///
    /// `textChanged` mutates view controller state and writes to the database, so it must not run on a background
    /// queue: that raced with edits on the main queue and lost changes. The serial `updateQueue` is only used to
    /// order the saves and to let `afterPendingUpdates` (and tests) wait for them.
    @objc internal func updateText(completion: (() -> ())? = nil ) {
        guard let textChanged = textChanged, let text = textField.text else { return }
        Self.updateQueue.async {
            DispatchQueue.main.async {
                textChanged(text)
                completion?()
            }
        }
    }
    
    public func textFieldShouldReturn(_ textField: UITextField) -> Bool {
        self.textField.endEditing(true)
        return false
    }
    
}
