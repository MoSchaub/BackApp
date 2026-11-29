// SPDX-FileCopyrightText: 2024 Moritz Schaub <moritz@pfaender.net>
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import Foundation

public enum ScheduleFormSection: String, CaseIterable {
    case times
    case datepicker
    /// the switch that adjusts flexible steps to avoid the times to avoid; only shown if there are any
    case avoidTimes
}
