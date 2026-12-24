// SPDX-FileCopyrightText: 2024 Moritz Schaub <moritz@pfaender.net>
//
// SPDX-License-Identifier: AGPL-3.0-or-later
//
//  ThemeManager.swift
//  
//
//  Created by Moritz Schaub on 29.12.20.
//

import UIKit

/// Registers the theme on UIKit's appearance proxies and the `UIColor` theme colors,
/// so it is only used from the main actor (its only caller is `RecipeListViewController`).
@MainActor
public final class ThemeManager {
    
    public static let `default` = ThemeManager()
    
    private var currentTheme: Theme {
        didSet {
            registerAppearance()
        }
    }
    
    init() {
        self.currentTheme = Theme()
        registerAppearance()
    }
    
    private func registerAppearance() {
        UIWindow.appearance().backgroundColor = currentTheme.backgroundColor
        UIWindow.appearance().tintColor = currentTheme.baTintColor
        
        UITableView.appearance().backgroundColor = currentTheme.backgroundColor

        UITableViewCell.appearance().backgroundColor = currentTheme.backgroundColor
        
        UIColor.screenBackgroundColor = currentTheme.backgroundColor
        UIColor.cellBackgroundColor = currentTheme.cellBackgroundColor
        UIColor.selectedCellBackgroundColor = currentTheme.selectedCellBackground
        UIColor.baTintColor = currentTheme.baTintColor
        UIColor.baTintBackgroundColor = currentTheme.baTintBackgroundColor
        UIColor.primaryCellTextColor = currentTheme.primaryCellTextColor
        UIColor.secondaryCellTextColor = currentTheme.secondaryCellTextColor
        UIColor.secondaryTextColor = currentTheme.secondaryTextColor
        UIColor.secondaryCellBackgroundColor = currentTheme.secondaryCellBackgroundColor
        
        // only for versions below iOS 26
        if #unavailable(iOS 26) {
            UINavigationBar.appearance().backgroundColor = currentTheme.backgroundColor
            UINavigationBar.appearance().barTintColor = currentTheme.backgroundColor

            if let textColor = currentTheme.primaryTextColor {
                let attrs: [NSAttributedString.Key: Any] = [.foregroundColor: textColor]
                UINavigationBar.appearance().titleTextAttributes = attrs
            }

            if let largeTitleColor = currentTheme.primaryTextColor {
                UINavigationBar.appearance().largeTitleTextAttributes = [NSAttributedString.Key.foregroundColor: largeTitleColor]
            }
            UIToolbar.appearance().backgroundColor = currentTheme.backgroundColor
            UIToolbar.appearance().barTintColor = currentTheme.backgroundColor
        }
        
        UILabel.appearance(whenContainedInInstancesOf: [UIView.self]).textColor = currentTheme.primaryTextColor

    }
    
}

