// SPDX-FileCopyrightText: 2026 Moritz Schaub <moritz@pfaender.net>
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import Foundation
import Testing
import BakingRecipeStrings
@testable import BakingRecipeFoundation

@Suite("Times to avoid")
struct TimeWindowTests {

    // minutes after midnight: 11:59, 12:00, 13:59:30, 14:00
    @Test("A window during the day contains its start but not its end", arguments: [
        (719.0, false), (720.0, true), (839.5, true), (840.0, false),
    ] as [(Double, Bool)])
    func dayWindow(minute: Double, expected: Bool) {
        let lunch = TimeWindow(startMinute: 12 * 60, endMinute: 14 * 60)
        #expect(!lunch.crossesMidnight)
        #expect(lunch.contains(minuteOfDay: minute) == expected)
    }

    // minutes after midnight: 21:59, 22:00, 0:00, 6:59, 7:00, 12:00
    @Test("A window over midnight contains the late evening and the early morning", arguments: [
        (1319.0, false), (1320.0, true), (0.0, true), (419.0, true), (420.0, false), (720.0, false),
    ] as [(Double, Bool)])
    func nightWindow(minute: Double, expected: Bool) {
        let night = TimeWindow.night
        #expect(night.crossesMidnight)
        #expect(night.durationInMinutes == 9 * 60)
        #expect(night.contains(minuteOfDay: minute) == expected)
    }

    @Test("A window that starts and ends at the same time is empty")
    func emptyWindow() {
        let window = TimeWindow(startMinute: 8 * 60, endMinute: 8 * 60)
        #expect(window.durationInMinutes == 0)
        #expect(!window.contains(minuteOfDay: 8 * 60))
    }

    @Test("Minutes outside a day are moved into it")
    func normalizing() {
        var window = TimeWindow(startMinute: -60, endMinute: 25 * 60)
        #expect(window.startMinute == 23 * 60)
        #expect(window.endMinute == 60)

        window.startMinute = 1440 + 30
        #expect(window.startMinute == 30)
        #expect(window.contains(minuteOfDay: 1440 + 45))
        #expect(window.contains(minuteOfDay: -1440 + 45))
    }

    @Test("Dates are checked in the time zone of the calendar")
    func dates() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(identifier: "Europe/Berlin"))
        let lateEvening = try #require(calendar.date(from: DateComponents(year: 2026, month: 11, day: 29, hour: 23, minute: 30)))
        let noon = try #require(calendar.date(from: DateComponents(year: 2026, month: 11, day: 29, hour: 12)))

        #expect(TimeWindow.night.contains(lateEvening, calendar: calendar))
        #expect(!TimeWindow.night.contains(noon, calendar: calendar))

        // 23:30 in Berlin is 22:30 in UTC, still at night; noon in Berlin is 11:00 in UTC
        var utc = calendar
        utc.timeZone = try #require(TimeZone(identifier: "UTC"))
        #expect(TimeWindow.night.contains(lateEvening, calendar: utc))
        #expect(!TimeWindow(startMinute: 12 * 60, endMinute: 13 * 60).contains(noon, calendar: utc))
    }

    @Test("Reference dates keep the time of day", arguments: [0, 1, 7 * 60, 22 * 60 + 15, 1439])
    func referenceDates(minute: Int) {
        let date = TimeWindow.referenceDate(forMinute: minute)
        #expect(TimeWindow.minute(ofReferenceDate: date) == minute)
        // a picker may hand back a date with seconds
        #expect(TimeWindow.minute(ofReferenceDate: date + 59) == minute)
    }

    @Test("A window is formatted with the times of the locale")
    func formatting() {
        let night = TimeWindow.night
        let german = Locale(identifier: "de_DE")
        #expect(night.formatted(locale: german) == Strings.timeWindow(
            TimeWindow.formattedTime(minute: 22 * 60, locale: german),
            TimeWindow.formattedTime(minute: 7 * 60, locale: german)
        ))
        #expect(TimeWindow.formattedTime(minute: 22 * 60, locale: german) == "22:00")
        #expect(TimeWindow.formattedTime(minute: 7 * 60 + 5, locale: german) == "07:05")
    }

    @Test("Windows survive a JSON round trip")
    func codable() throws {
        let windows = [TimeWindow.night, TimeWindow(startMinute: 12 * 60, endMinute: 13 * 60)]
        let decoded = try JSONDecoder().decode([TimeWindow].self, from: JSONEncoder().encode(windows))
        #expect(decoded == windows)
    }

    @Test("Decoded minutes outside a day are moved into it")
    func decodingNormalizes() throws {
        let json = #"{"id": "8C1D0A4E-3B0F-4C47-9C64-2E5A1C7B9D10", "startMinute": 1500, "endMinute": -30}"#
        let window = try JSONDecoder().decode(TimeWindow.self, from: Data(json.utf8))
        #expect(window.startMinute == 60)
        #expect(window.endMinute == 1410)
    }
}
