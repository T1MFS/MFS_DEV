import SwiftUI
import Combine

/// Evaluate: glucose statistics over the chart's range, in a collapsing section at the top.
struct StatsSection: View {
    let readings: [GlucoseReading]
    let hours: Int
    @ObservedObject private var store = StatsSettingsStore.shared
    @State private var expanded = false

    private var stats: GlucoseStats? {
        let since = Date().addingTimeInterval(-TimeInterval(hours) * 3600)
        return GlucoseStats.compute(readings: readings.filter { $0.date >= since },
                                    low: store.settings.lowMgdl, high: store.settings.highMgdl, method: store.settings.a1cMethod)
    }

    private func percent(_ v: Double) -> String { "\(v.formatted(.number.precision(.fractionLength(1)))) %" }

    var body: some View {
        Section {
            DisclosureGroup("Stats, last \(hours < 48 ? "\(hours) h" : "\(hours / 24) d")", isExpanded: $expanded) {
                if let s = stats {
                    LabeledContent("Predicted A1C (\(store.settings.a1cMethod == .gmi ? "GMI" : "ADAG"))", value: "\(s.predictedA1C.formatted(.number.precision(.fractionLength(1)))) %")
                    LabeledContent("Average glucose", value: "\(Int(s.averageMgdl.rounded())) mg/dl")
                    LabeledContent("Standard deviation", value: "\(Int(s.standardDeviationMgdl.rounded())) mg/dl")
                    LabeledContent("Below \(Int(store.settings.lowMgdl)) mg/dl", value: percent(s.percentBelow))
                    LabeledContent("Above \(Int(store.settings.highMgdl)) mg/dl", value: percent(s.percentAbove))
                    Text("Predicted A1C = \(store.settings.a1cMethod.formula). It estimates, and does not replace, a lab A1C; choose the method in the toolbar menu > Stats limits. \(s.count) readings. Set the limits in the toolbar menu > Stats limits. Late meal dosing stats wait for missed meal detection.")
                        .font(.footnote).foregroundStyle(.secondary)
                } else {
                    Text("No glucose readings in this range.").foregroundStyle(.secondary)
                }
            }
        }
    }
}

/// The Stats limits sheet opened from the Evaluate toolbar menu.
struct StatsSettingsView: View {
    @ObservedObject private var store = StatsSettingsStore.shared
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Stepper("Below: \(Int(store.settings.lowMgdl)) mg/dl", value: $store.settings.lowMgdl, in: 40...120, step: 5)
                    Stepper("Above: \(Int(store.settings.highMgdl)) mg/dl", value: $store.settings.highMgdl, in: 120...400, step: 5)
                } footer: {
                    Text("Time below and above these limits is shown in the stats.")
                }
                Section {
                    Picker("Method", selection: $store.settings.a1cMethod) {
                        ForEach(A1CMethod.allCases) { Text($0.title).tag($0) }
                    }
                } header: {
                    Text("Predicted A1C")
                } footer: {
                    Text("\(store.settings.a1cMethod.formula). The two methods give different numbers from the same average; see docs/A1C_ESTIMATES.md.")
                }
            }
            .navigationTitle("Stats limits")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
    }
}

/// Manage: when the CGM and pod expire and, when low, how much insulin is left. Red once past the limits set in the toolbar.
struct DeviceStatusSection: View {
    @EnvironmentObject private var actions: DeviceActions
    @ObservedObject private var store = ExpirySettingsStore.shared
    @State private var tick = 0
    @State private var showDates: Set<String> = []

    var body: some View {
        let _ = tick
        let rows = DeviceExpiry.rows(cgmExpiresAt: actions.g7?.sensorExpiresAt,
                                     libreStartedAt: actions.libre3?.sensorStartedAt,
                                     podExpiresAt: actions.omnipod?.podSummary?.expiresAt,
                                     reservoirUnits: actions.omnipod?.reservoir?.unitVolume,
                                     settings: store.settings)
        Group {
            if !rows.isEmpty {
                Section {
                    ForEach(rows) { row in
                        let asDate = row.expiresAt != nil && showDates.contains(row.id)
                        LabeledContent(asDate ? row.title.replacingOccurrences(of: " in", with: " at") : row.title) {
                            Group {
                                if asDate, let date = row.expiresAt {
                                    Text(date.formatted(date: .abbreviated, time: .shortened))
                                } else {
                                    Text(row.text)
                                }
                            }
                            .foregroundStyle(row.isRed ? Color.red : Color.primary)
                        }
                        .contentShape(Rectangle())
                        .onTapGesture {
                            guard row.expiresAt != nil else { return }
                            if showDates.contains(row.id) { showDates.remove(row.id) } else { showDates.insert(row.id) }
                        }
                    }
                }
            }
        }
        .onReceive(Timer.publish(every: 60, on: .main, in: .common).autoconnect()) { _ in tick += 1 }
        .onReceive(actions.g7?.objectWillChange.receive(on: RunLoop.main).eraseToAnyPublisher() ?? Empty().eraseToAnyPublisher()) { _ in tick += 1 }
        .onReceive(actions.libre3?.objectWillChange.receive(on: RunLoop.main).eraseToAnyPublisher() ?? Empty().eraseToAnyPublisher()) { _ in tick += 1 }
        .onReceive(actions.omnipod?.objectWillChange.receive(on: RunLoop.main).eraseToAnyPublisher() ?? Empty().eraseToAnyPublisher()) { _ in tick += 1 }
    }
}

/// The Manage toolbar's "Status limits" sheet.
struct ExpirySettingsView: View {
    @ObservedObject private var store = ExpirySettingsStore.shared
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Stepper("CGM: \(Int(store.settings.cgmRedHours)) h left", value: $store.settings.cgmRedHours, in: 1...72, step: 1)
                    Stepper("Libre sensor life: \(Int(store.settings.libreLifespanDays)) days", value: $store.settings.libreLifespanDays, in: 7...21, step: 1)
                    Stepper("Pod: \(Int(store.settings.podRedHours)) h left", value: $store.settings.podRedHours, in: 1...80, step: 1)
                } header: {
                    Text("Turn red below")
                }
                Section {
                    Stepper("Show at or below: \(Int(store.settings.insulinShowUnits)) u", value: $store.settings.insulinShowUnits, in: 10...200, step: 5)
                    Stepper("Red at or below: \(Int(store.settings.insulinRedUnits)) u", value: $store.settings.insulinRedUnits, in: 5...100, step: 5)
                } header: {
                    Text("Insulin left")
                } footer: {
                    Text("The insulin amount only appears once it is at or below the show level.")
                }
            }
            .navigationTitle("Status limits")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
    }
}
