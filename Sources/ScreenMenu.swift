import SwiftUI

/// The toolbar menu every tab shares. Each screen passes its own items; screens with a chart also get Appearance.
struct ScreenMenu<Items: View>: View {
    let name: String
    var chart: ChartScreen?
    var settingsTitle: String?
    var settings: AnyView?
    @ViewBuilder var items: () -> Items
    @State private var showAppearance = false
    @State private var showSettings = false

    var body: some View {
        Menu {
            items()
            if let settingsTitle, settings != nil {
                Button(settingsTitle) { trace("Menu", "\(name) \(settingsTitle)"); showSettings = true }
            }
            if chart != nil {
                Button("Appearance") { trace("Menu", "\(name) appearance"); showAppearance = true }
            }
        } label: {
            Image(systemName: "ellipsis.circle")
        }
        .sheet(isPresented: $showSettings) { settings }
        .sheet(isPresented: $showAppearance) {
            if let chart { AppearanceView(screen: chart) }
        }
    }
}

/// Chart options for one screen. Manage and Evaluate keep separate settings.
struct AppearanceView: View {
    let screen: ChartScreen
    @ObservedObject private var store = ChartAppearanceStore.shared
    @Environment(\.dismiss) private var dismiss

    private var binding: Binding<ChartAppearance> {
        screen == .manage ? $store.manage : $store.evaluate
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Stepper(value: binding.futureHours, in: 0...ChartAppearance.maxFutureHours, step: 0.5) {
                        Text("Future margin: \(binding.wrappedValue.futureHours.formatted(.number.precision(.fractionLength(0...1)))) h")
                    }
                    Toggle("Show now marker", isOn: binding.showNowMarker)
                } header: {
                    Text("Time axis")
                } footer: {
                    Text("How far past now the chart extends, up to 6 h. The prediction fills this space.")
                }
                Section("Glucose axis (mg/dl)") {
                    Stepper("Bottom: \(Int(binding.wrappedValue.yMin))", value: binding.yMin, in: 0...400, step: 10)
                    Stepper("Top: \(Int(binding.wrappedValue.yMax))", value: binding.yMax, in: 50...600, step: 10)
                    Stepper("Tick step: \(Int(binding.wrappedValue.yStep))", value: binding.yStep, in: 5...200, step: 5)
                }
                Section {
                    Picker("Lines", selection: binding.gridMode) {
                        ForEach(ChartGridMode.allCases) { Text($0.title).tag($0) }
                    }
                    VStack(alignment: .leading) {
                        Text("Opacity \(Int(binding.wrappedValue.gridOpacity * 100))%")
                        Slider(value: binding.gridOpacity, in: 0...1)
                    }
                } header: {
                    Text("Grid")
                }
                Section {
                    Button("Reset to defaults", role: .destructive) { binding.wrappedValue = ChartAppearance() }
                }
            }
            .navigationTitle(screen == .manage ? "Manage chart" : "Evaluate chart")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
    }
}
