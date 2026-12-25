// SPDX-FileCopyrightText: 2026 Moritz Schaub <moritz@pfaender.net>
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import Foundation
import BakingRecipeStrings

/// A time of day the user doesn't want a step to start or the bread to be done, e.g. 22:00 to 07:00.
///
/// The window repeats every day. If it starts later than it ends, it runs over midnight.
public struct TimeWindow: Codable, Hashable, Identifiable, Sendable {

    public static let minutesPerDay = 24 * 60

    /// the window most people want to avoid: the night from 22:00 to 07:00
    public static var night: TimeWindow {
        TimeWindow(startMinute: 22 * 60, endMinute: 7 * 60)
    }

    public var id: UUID

    /// when the window starts, in minutes after midnight (0..<1440)
    public var startMinute: Int {
        didSet { startMinute = Self.normalized(startMinute) }
    }

    /// when the window ends, in minutes after midnight (0..<1440). The end itself isn't part of the window.
    public var endMinute: Int {
        didSet { endMinute = Self.normalized(endMinute) }
    }

    public init(id: UUID = UUID(), startMinute: Int, endMinute: Int) {
        self.id = id
        self.startMinute = Self.normalized(startMinute)
        self.endMinute = Self.normalized(endMinute)
    }

    private enum CodingKeys: String, CodingKey {
        case id, startMinute, endMinute
    }

    // decoded by hand, because the synthesized initializer would skip the normalizing `didSet`
    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            id: try container.decode(UUID.self, forKey: .id),
            startMinute: try container.decode(Int.self, forKey: .startMinute),
            endMinute: try container.decode(Int.self, forKey: .endMinute)
        )
    }

    /// whether the window starts on one day and ends on the next
    public var crossesMidnight: Bool {
        startMinute > endMinute
    }

    /// how long the window is, in minutes. A window that starts and ends at the same time is empty.
    public var durationInMinutes: Int {
        Self.normalized(endMinute - startMinute)
    }

    /// whether the given time of day, in minutes after midnight, is in the window
    public func contains(minuteOfDay: Double) -> Bool {
        let minute = minuteOfDay.truncatingRemainder(dividingBy: Double(Self.minutesPerDay))
        let time = minute < 0 ? minute + Double(Self.minutesPerDay) : minute
        let start = Double(startMinute), end = Double(endMinute)
        if crossesMidnight {
            return time >= start || time < end
        } else {
            return time >= start && time < end
        }
    }

    /// whether `date` is in the window, with the time of day read in the time zone of `calendar`
    public func contains(_ date: Date, calendar: Calendar = .current) -> Bool {
        let components = calendar.dateComponents([.hour, .minute, .second], from: date)
        let minuteOfDay = Double(components.hour ?? 0) * 60 + Double(components.minute ?? 0) + Double(components.second ?? 0) / 60
        return contains(minuteOfDay: minuteOfDay)
    }

    /// the window as text, e.g. "22:00 – 07:00", with the times in the format of `locale`
    public func formatted(locale: Locale = .current) -> String {
        Strings.timeWindow(Self.formattedTime(minute: startMinute, locale: locale), Self.formattedTime(minute: endMinute, locale: locale))
    }

    // MARK: Times as dates

    /// A date whose time of day is `minute` after midnight in UTC.
    ///
    /// Pickers that show this date in UTC show that time of day, without any daylight saving shifts.
    public static func referenceDate(forMinute minute: Int) -> Date {
        Date(timeIntervalSinceReferenceDate: TimeInterval(normalized(minute) * 60))
    }

    /// the time of day of `date` in UTC, in minutes after midnight. The opposite of `referenceDate(forMinute:)`.
    public static func minute(ofReferenceDate date: Date) -> Int {
        normalized(Int((date.timeIntervalSinceReferenceDate / 60).rounded(.down)))
    }

    /// the time of day `minute` after midnight, formatted like "22:00" or "10:00 PM"
    static func formattedTime(minute: Int, locale: Locale) -> String {
        let formatter = DateFormatter()
        formatter.locale = locale
        formatter.timeZone = TimeZone(identifier: "UTC")
        formatter.dateStyle = .none
        formatter.timeStyle = .short
        return formatter.string(from: referenceDate(forMinute: minute))
    }

    /// `minute` moved into 0..<1440
    private static func normalized(_ minute: Int) -> Int {
        ((minute % minutesPerDay) + minutesPerDay) % minutesPerDay
    }
}
