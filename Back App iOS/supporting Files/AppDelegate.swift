// SPDX-FileCopyrightText: 2024 Moritz Schaub <moritz@pfaender.net>
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import UIKit
import BakingRecipeStrings

@UIApplicationMain
class AppDelegate: UIResponder, UIApplicationDelegate {

    func application(_ application: UIApplication, didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?) -> Bool {
        // Override point for customization after application launch
        #if DEBUG
        // Support for UI tests: skip animations so XCUITest doesn't wait for them to settle
        if CommandLine.arguments.contains("-disableAnimations") {
            UIView.setAnimationsEnabled(false)
        }
        #endif
        return true
    }

    // MARK: Menu bar

    /// Adds the app's own settings below the system's Settings item (HIG: reserve YourAppName > Settings for the app's
    /// page in iPadOS Settings and link to your internal preferences area with a separate menu item beneath it).
    /// The system item has ⌘,, so this one gets ⌥⌘,.
    override func buildMenu(with builder: UIMenuBuilder) {
        super.buildMenu(with: builder)
        guard builder.system == .main else { return }

        let settingsCommand = UIKeyCommand(title: Strings.appSettingsMenuItem, image: UIImage(systemName: "gear"),
                                           action: #selector(showAppSettings(_:)),
                                           input: ",", modifierFlags: [.command, .alternate])
        let settingsMenu = UIMenu(options: .displayInline, children: [settingsCommand])
        if builder.menu(for: .preferences) != nil {
            builder.insertSibling(settingsMenu, afterMenu: .preferences)
        } else {
            builder.insertChild(settingsMenu, atStartOfMenu: .application)
        }
    }

    /// the coordinator of the window in front, which the menu bar's commands act on
    private var frontCoordinator: BackAppCoordinator? {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
            .filter { $0.activationState == .foregroundActive }
        let scene = scenes.first { $0.keyWindow != nil } ?? scenes.first
        return (scene?.delegate as? SceneDelegate)?.coordinator
    }

    /// opens the app's settings from the menu bar or with ⌥⌘,; the app delegate is at the end of every
    /// responder chain, the scene delegates aren't part of it
    @objc func showAppSettings(_ sender: Any?) {
        frontCoordinator?.showSettings()
    }

    override func canPerformAction(_ action: Selector, withSender sender: Any?) -> Bool {
        if action == #selector(showAppSettings(_:)) {
            return frontCoordinator?.canShowSettings ?? false
        }
        return super.canPerformAction(action, withSender: sender)
    }

    // MARK: UISceneSession Lifecycle

    func application(_ application: UIApplication, configurationForConnecting connectingSceneSession: UISceneSession, options: UIScene.ConnectionOptions) -> UISceneConfiguration {
        // Called when a new scene session is being created.
        // Use this method to select a configuration to create the new scene with.
        return UISceneConfiguration(name: "Default Configuration", sessionRole: connectingSceneSession.role)
    }

    func application(_ application: UIApplication, didDiscardSceneSessions sceneSessions: Set<UISceneSession>) {
        // Called when the user discards a scene session.
        // If any sessions were discarded while the application was not running, this will be called shortly after application:didFinishLaunchingWithOptions.
        // Use this method to release any resources that were specific to the discarded scenes, as they will not return.
    }


}

