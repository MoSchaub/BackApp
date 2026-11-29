// SPDX-FileCopyrightText: 2026 Moritz Schaub <moritz@pfaender.net>
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import Foundation
import Testing
@testable import BackAppCore
@testable import BakingRecipeFoundation

/// Storing the times to avoid in `UserDefaults` (issue #24).
/// Serialized, and every test puts back the stored data, because `UserDefaults.standard` is shared.
@Suite("Stored times to avoid", .serialized)
struct AvoidedTimeWindowsTests {

    private let key = UserDefaultsWrapper<Data>.Key.avoidedTimeWindows.rawValue

    /// runs `body` and then restores whatever was stored before
    private func withStoredData(_ body: () throws -> Void) rethrows {
        let previous = UserDefaults.standard.object(forKey: key)
        defer { UserDefaults.standard.set(previous, forKey: key) }
        try body()
    }

    @Test("Times to avoid are stored and read back")
    func roundTrip() {
        withStoredData {
            let windows = [TimeWindow.night, TimeWindow(startMinute: 12 * 60, endMinute: 13 * 60)]
            Standarts.avoidedTimeWindows = windows
            #expect(Standarts.avoidedTimeWindows == windows)

            Standarts.avoidedTimeWindows = []
            #expect(Standarts.avoidedTimeWindows.isEmpty)
        }
    }

    @Test("Without stored data there are no times to avoid")
    func nothingStored() {
        withStoredData {
            UserDefaults.standard.removeObject(forKey: key)
            #expect(Standarts.avoidedTimeWindows.isEmpty)
        }
    }

    @Test("Data that can't be read counts as no times to avoid")
    func unreadableData() {
        withStoredData {
            UserDefaults.standard.set(Data("not json".utf8), forKey: key)
            #expect(Standarts.avoidedTimeWindows.isEmpty)
        }
    }
}
