// SPDX-FileCopyrightText: 2024 Moritz Schaub <moritz@pfaender.net>
//
// SPDX-License-Identifier: AGPL-3.0-or-later
//
//  TimePickerCell.swift
//  
//
//  Created by Moritz Schaub on 22.01.21.
//

import UIKit
import BakingRecipeFoundation
import BackAppCore
import BakingRecipeStrings
import BakingRecipeUIFoundation

public class TimePickerCell: CustomCell {
    
    ///currently selected duration
    private var time: TimeInterval {
        get {
            // the step can be deleted while the picker is still visible
            return appData.record(with: stepId, of: Step.self)?.duration(kind) ?? 0
        }
        set {
            guard var newStep = appData.record(with: stepId, of: Step.self) else { return }
            // also moves the other durations of a flexible step, so shortest ≤ preferred ≤ longest
            durationEditor.set(newValue, kind, of: &newStep)
            self.appData.update(newStep) { _ in
                NotificationCenter.default.post(Notification(name: .stepChanged))
            }
        }
    }
    
    /// rows of the hours wheel (0 to 72 hours), an imported step can take longer
    private static let numberOfHours = 73

    private var hours: UInt {
        get {
            UInt(self.time.wholeMinutes.hours)
        }
        set {
            
            self.time = Double(newValue * 3600 + minutes * 60)
        }
    }
    private var minutes: UInt {
        get {
            UInt(self.time.wholeMinutes.minutes)
        }
        set {
            self.time = Double(hours * 3600 + newValue * 60)
        }
    }
    
    private func setDatePickerWheels() {
        self.datePicker.selectRow(min(Int(hours), Self.numberOfHours - 1), inComponent: 0, animated: false)
        self.datePicker.selectRow(Int(minutes), inComponent: 1, animated: false)
    }
    
    ///the id of the step whose duration is modified
    private var stepId: Int64

    /// which of the step's durations the picker edits
    private var kind: Step.DurationKind
    
    private var appData: BackAppData

    /// shared by the pickers of a step, since the cell is replaced after every change
    private let durationEditor: DurationEditor
    
    /// the datePicker displayed in the cell
    internal lazy var datePicker = UIPickerView(backgroundColor: UIColor.cellBackgroundColor!)
    
    public init(stepId: Int64, kind: Step.DurationKind = .preferred, appData: BackAppData, durationEditor: DurationEditor = DurationEditor(), reuseIdentifier: String?) {
        self.stepId = stepId
        self.kind = kind
        self.appData = appData
        self.durationEditor = durationEditor
        super.init(style: .default, reuseIdentifier: reuseIdentifier)
        setup()
    }
    
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }
    
    override func setup() {
        super.setup()
        
        addSubview(datePicker)
        switch kind {
        case .preferred: datePicker.accessibilityIdentifier = AccessibilityID.stepDurationPicker
        case .shortest: datePicker.accessibilityIdentifier = AccessibilityID.shortestDurationPicker
        case .longest: datePicker.accessibilityIdentifier = AccessibilityID.longestDurationPicker
        }
        self.configureDatePicker()
    }
    
}

private extension TimePickerCell {
    
    /// sets the date picker up
    func configureDatePicker() {
        datePicker.delegate = self
        datePicker.dataSource = self

        setUpDatePickerConstraints()
        
        setPicker()
    }
    
    //sets constraints for picker
    private func setUpDatePickerConstraints() {
        datePicker.fillSuperview()
    }
    
    private func setPicker() {
        self.datePicker.selectRow(min(Int(hours), Self.numberOfHours - 1), inComponent: 0, animated: false)
        self.datePicker.selectRow(Int(minutes), inComponent: 1, animated: true)
    }
    
}

extension TimePickerCell: UIPickerViewDelegate, UIPickerViewDataSource {
    
    public func numberOfComponents(in pickerView: UIPickerView) -> Int {
        return 2
    }
    
    public func pickerView(_ pickerView: UIPickerView, numberOfRowsInComponent component: Int) -> Int {
        var returnValue = 0
        doSomething(component: component) {
            returnValue = Self.numberOfHours
        } and: {
            returnValue = 60
        }
        return returnValue
    }
    
    private func doSomething(component: Int, for component0: @escaping () -> (), and component1: @escaping (() -> ()) ) {
        if component == 0 {
            
            //hours
            component0()
        } else {
            
            //minutes
            component1()
        }
    }
    
    public func pickerView(_ pickerView: UIPickerView, didSelectRow row: Int, inComponent component: Int) {
        doSomething(component: component) {
            self.hours = UInt(row)
        } and: {
            self.minutes = UInt(row)
        }
    }
    
    public func pickerView(_ pickerView: UIPickerView, attributedTitleForRow row: Int, forComponent component: Int) -> NSAttributedString? {
        var returnValue: NSAttributedString?
        doSomething(component: component) {
            let hourString = Strings.hoursCount(row)
            
            returnValue =  NSAttributedString(string: hourString, attributes: [NSAttributedString.Key.foregroundColor:UIColor.primaryCellTextColor!])
        } and: {
            let minuteString = Strings.minutesCount(row)
            
            returnValue = NSAttributedString(string: minuteString, attributes: [NSAttributedString.Key.foregroundColor:UIColor.primaryCellTextColor!])
        }
        return returnValue!
    }
    
}


