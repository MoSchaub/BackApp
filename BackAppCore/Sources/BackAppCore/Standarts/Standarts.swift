// SPDX-FileCopyrightText: 2024 Moritz Schaub <moritz@pfaender.net>
//
// SPDX-License-Identifier: AGPL-3.0-or-later
//
//  Standarts.swift
//  
//
//  Created by Moritz Schaub on 03.10.20.
//
import Foundation
import BakingRecipeFoundation
#if canImport(Combine)
import Combine
#endif

public struct Standarts {
    
    @UserDefaultsWrapper(key: .roomTemp, defaultValue: 20)
    public static var roomTemp: Double {
        didSet{
            #if canImport(Combine)
            if #available(iOS 13.0, *) {
                standartsChangedPublisher.send(.roomTemp(self.roomTemp))
            }
            #endif
        }
    }
    
    @UserDefaultsWrapper(key: .kneadingHeatingEnabled, defaultValue: false)
    public static var kneadingHeatingEnabled: Bool {
        didSet{
            #if canImport(Combine)
            if #available(iOS 13.0, *) {
                standartsChangedPublisher.send(.kneadingHeatingEnabled(self.kneadingHeatingEnabled))
            }
            #endif
        }
    }
    
    @UserDefaultsWrapper(key: .kneadingHeating, defaultValue: 0)
    public static var kneadingHeating: Double {
        didSet{
            #if canImport(Combine)
            if #available(iOS 13.0, *) {
                standartsChangedPublisher.send(.kneadingHeating(self.kneadingHeating))
            }
            #endif
        }
    }
    
    @UserDefaultsWrapper(key: .newUser, defaultValue: true)
    static var newUser: Bool

    /// the times of day no step should start at and the bread shouldn't be done at
    ///
    /// Stored as JSON, since `UserDefaults` can't store `TimeWindow` values directly.
    /// Data that can't be read counts as no times.
    public static var avoidedTimeWindows: [TimeWindow] {
        get {
            (try? JSONDecoder().decode([TimeWindow].self, from: avoidedTimeWindowsData)) ?? []
        }
        set {
            avoidedTimeWindowsData = (try? JSONEncoder().encode(newValue)) ?? Data()
            #if canImport(Combine)
            if #available(iOS 13.0, *) {
                standartsChangedPublisher.send(.avoidedTimeWindows(newValue))
            }
            #endif
        }
    }

    @UserDefaultsWrapper(key: .avoidedTimeWindows, defaultValue: Data())
    private static var avoidedTimeWindowsData: Data

    /// whether schedules change flexible durations to avoid `avoidedTimeWindows`
    @UserDefaultsWrapper(key: .adjustsFlexibleSteps, defaultValue: true)
    public static var adjustsFlexibleSteps: Bool {
        didSet{
            #if canImport(Combine)
            if #available(iOS 13.0, *) {
                standartsChangedPublisher.send(.adjustsFlexibleSteps(self.adjustsFlexibleSteps))
            }
            #endif
        }
    }
    
    #if canImport(Combine)
    @available(iOS 13.0, *)
    public static var standartsChangedPublisher = PassthroughSubject<standartsChangedKey, Never>()
    #endif
    
    public enum standartsChangedKey: Equatable {
        case roomTemp(Double)
        case kneadingHeatingEnabled(Bool)
        case kneadingHeating(Double)
        case avoidedTimeWindows([TimeWindow])
        case adjustsFlexibleSteps(Bool)
    }
}

