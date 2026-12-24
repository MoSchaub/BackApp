// SPDX-FileCopyrightText: 2026 Moritz Schaub <moritz@pfaender.net>
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import SwiftUI
import BakingRecipeFoundation
import BakingRecipeStrings

/// Lets the user set the times of day no step should start at and the bread shouldn't be done at,
/// e.g. the night. Opened from the settings.
struct AvoidedTimesView: View {

    @StateObject private var viewModel: AvoidedTimesViewModel

    init(viewModel: @autoclosure @escaping () -> AvoidedTimesViewModel = AvoidedTimesViewModel()) {
        _viewModel = StateObject(wrappedValue: viewModel())
    }

    var body: some View {
        List {
            Section {
                ForEach(viewModel.windows) { window in
                    row(for: window)
                }
                .onDelete(perform: viewModel.deleteWindows)

                Button(action: viewModel.addWindow) {
                    Label(Strings.addAvoidedTime, systemImage: "plus.circle.fill")
                }
                .accessibilityIdentifier(AccessibilityID.addAvoidedTimeButton)
            } footer: {
                Text(Strings.avoidedTimesExplanation)
            }
        }
        .listStyle(.insetGrouped)
        .navigationTitle(Strings.avoidedTimes)
        .navigationBarTitleDisplayMode(.inline)
    }

    /// the start and end picker of a window, e.g. "22:00 – 07:00"
    private func row(for window: TimeWindow) -> some View {
        HStack {
            DatePicker(
                Strings.start,
                selection: Binding(
                    get: { viewModel.startDate(of: window) },
                    set: { viewModel.setStartDate($0, ofWindowWithId: window.id) }
                ),
                displayedComponents: .hourAndMinute
            )
            .labelsHidden()

            Text(Strings.timeRangeSeparator)
                .accessibilityHidden(true)

            DatePicker(
                Strings.end,
                selection: Binding(
                    get: { viewModel.endDate(of: window) },
                    set: { viewModel.setEndDate($0, ofWindowWithId: window.id) }
                ),
                displayedComponents: .hourAndMinute
            )
            .labelsHidden()

            Spacer()
        }
        // the dates are times of day in UTC, see `TimeWindow.referenceDate(forMinute:)`
        .environment(\.timeZone, TimeZone(identifier: "UTC")!)
    }
}

struct AvoidedTimesView_Previews: PreviewProvider {
    static var previews: some View {
        NavigationView {
            AvoidedTimesView(viewModel: AvoidedTimesViewModel(windows: [.night], save: { _ in }))
        }
    }
}
