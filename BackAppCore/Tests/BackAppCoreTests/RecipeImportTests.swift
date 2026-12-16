// SPDX-FileCopyrightText: 2026 Moritz Schaub <moritz@pfaender.net>
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import Foundation
import Testing
@testable import BackAppCore
@testable import BakingRecipeFoundation
import BakingRecipeStrings

/// Regression tests for importing recipe files (issue #35).
///
/// `open(_:)` reports its outcome through the `.alertShouldBePresented` notification,
/// with the alert's title and message in its `userInfo`, so the
/// user has to be told about every import, including ones that fail.
@Suite(.serialized)
struct RecipeImportTests {

    let appData = BackAppData.empty()

    @Test("Opening a valid recipe file imports it and reports success")
    func openingValidFileReportsSuccess() async throws {
        let url = try writeTemporaryFile(contents: """
        {"recipes": [{"name": "Imported Bread", "number": 0, "steps": [
            {"name": "Mix", "duration": 600, "number": 0,
             "ingredients": [{"name": "Flour", "mass": 500, "number": 0, "type": 0}]}
        ]}]}
        """)

        let alert = await openAndWaitForAlert(url)

        #expect(appData.allRecipes.map(\.name) == ["Imported Bread"])
        #expect(appData.allIngredients.map(\.name) == ["Flour"])
        #expect(alert.title == Strings.success)
        #expect(alert.message == Strings.recipesImported(1))
    }

    @Test("The difficulty is imported from its own key, not from the info text")
    func importingTheDifficulty() async throws {
        let url = try writeTemporaryFile(contents: """
        {"recipes": [
            {"name": "Hard Bread", "info": "A hearty rye bread", "difficulty": 2, "number": 0},
            {"name": "Easy Bread", "info": "1", "difficulty": 0, "number": 1}
        ]}
        """)

        _ = await openAndWaitForAlert(url)

        let difficulties = Dictionary(uniqueKeysWithValues: appData.allRecipes.map { ($0.name, $0.difficulty) })
        #expect(difficulties["Hard Bread"] == .hard)
        // the info text was read as the difficulty, so "1" made this recipe medium
        #expect(difficulties["Easy Bread"] == .easy)
    }

    @Test("Opening a file that cannot be read reports an error")
    func openingUnreadableFileReportsError() async {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("missing-\(UUID().uuidString).bakingAppRecipe")

        let alert = await openAndWaitForAlert(url)

        #expect(appData.allRecipes.isEmpty)
        #expect(alert.title == Strings.Alert_Error)
        #expect(alert.message.isEmpty == false, "The user should be told why nothing was imported")
    }

    @Test("Opening a file without recipes reports an error")
    func openingFileWithoutRecipesReportsError() async throws {
        let url = try writeTemporaryFile(contents: #"{"something": "else"}"#)

        let alert = await openAndWaitForAlert(url)

        #expect(appData.allRecipes.isEmpty)
        #expect(alert.title == Strings.Alert_Error)
        #expect(alert.message.isEmpty == false, "The user should be told why nothing was imported")
    }

    // MARK: Helpers

    private func writeTemporaryFile(contents: String) throws -> URL {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("\(UUID().uuidString).bakingAppRecipe")
        try Data(contents.utf8).write(to: url)
        return url
    }

    /// Opens `url` and waits until the import posts `.alertShouldBePresented` for it,
    /// then returns the alert it asked the UI to show.
    private func openAndWaitForAlert(_ url: URL) async -> (title: String, message: String) {
        await withCheckedContinuation { continuation in
            let observation = SingleNotificationObservation()
            observation.start(forName: .alertShouldBePresented) { notification in
                // other suites may import concurrently, so ignore alerts for other files
                if let openedURL = notification.object as? URL, openedURL != url { return false }
                let title = notification.userInfo?[BackAppData.AlertUserInfoKey.title] as? String ?? ""
                let message = notification.userInfo?[BackAppData.AlertUserInfoKey.message] as? String ?? ""
                continuation.resume(returning: (title, message))
                return true
            }
            appData.open(url)
        }
    }
}

/// Observes a notification until `handler` returns true for one of them, then stops observing.
/// The handler runs on the posting thread, so the observer token is guarded by a lock,
/// and once one call has returned true it is never called again.
private final class SingleNotificationObservation: @unchecked Sendable {
    private let lock = NSLock()
    private var token: NSObjectProtocol?
    private var isFinished = false

    func start(forName name: Notification.Name, handler: @escaping @Sendable (Notification) -> Bool) {
        let token = NotificationCenter.default.addObserver(forName: name, object: nil, queue: nil) { [self] notification in
            lock.lock()
            defer { lock.unlock() }
            guard isFinished == false, handler(notification) else { return }
            isFinished = true
            stop()
        }
        lock.lock()
        defer { lock.unlock() }
        if isFinished {
            NotificationCenter.default.removeObserver(token)
        } else {
            self.token = token
        }
    }

    /// must be called with `lock` held
    private func stop() {
        if let token {
            NotificationCenter.default.removeObserver(token)
            self.token = nil
        }
    }
}
