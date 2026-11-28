import SwiftUI
import UIKit
import CoreBluetooth
import LoopKit
import LoopKitUI
import OmnipodKit

/// Pod activation is the one place MFS lets OmnipodKit command the pump (pair, prime, insert cannula).
/// It runs only through OmnipodKit's own setup screens; MFS never calls a delivery command itself
/// (see scripts/check_no_delivery_commands.sh). The pod then delivers the basal entered below on its own.

/// Therapy values the pod is programmed with, taken from the main insulin profile so they are entered once.
struct PodSetupValues {
    var profileName = ""
    var basalItems: [ScheduleItem] = []
    var maxBasal: Double?
    var maxBolusUnits: Double?
    var confirmed = false

    init() {}

    init(profile: InsulinProfile) {
        profileName = profile.name
        basalItems = profile.scheduleItems { $0.basalUnitsPerHour } ?? []
        maxBasal = profile.maxBasalUnitsPerHour
        maxBolusUnits = profile.maxBolusUnits
    }

    private func isSupported(_ value: Double, in values: [Double]) -> Bool {
        values.contains { abs($0 - value) < 1e-6 }
    }

    var problem: String? {
        var missing: [String] = []
        if basalItems.isEmpty { missing.append("basal") }
        if maxBasal == nil { missing.append("maximum basal") }
        if maxBolusUnits == nil { missing.append("maximum bolus") }
        if !missing.isEmpty {
            return "Enter \(missing.joined(separator: ", ")) in Manage > Insulin profiles, then pair again."
        }
        let rates = OmniPumpManager.onboardingSupportedBasalRates
        if let bad = basalItems.first(where: { !isSupported($0.value, in: rates) }) {
            return "Basal \(bad.value) U/h is not a rate the pod supports (multiples of 0.05). Fix it in Insulin profiles."
        }
        if let maxBasal, !isSupported(maxBasal, in: rates) { return "Maximum basal must be a multiple of 0.05 U/h." }
        if let maxBolusUnits, !isSupported(maxBolusUnits, in: OmniPumpManager.onboardingSupportedMaximumBolusVolumes) {
            return "Maximum bolus must be a multiple of 0.05 U, within what the pod supports."
        }
        if let maxBasal, let highest = basalItems.map(\.value).max(), highest > maxBasal {
            return "Basal cannot be higher than the maximum basal."
        }
        return nil
    }

    var setupSettings: PumpManagerSetupSettings? {
        guard problem == nil, confirmed, let maxBasal, let maxBolusUnits,
              let schedule = BasalRateSchedule(
                dailyItems: basalItems.map { RepeatingScheduleValue(startTime: $0.startTime, value: $0.value) },
                timeZone: .current)
        else { return nil }
        return PumpManagerSetupSettings(maxBasalRateUnitsPerHour: maxBasal, maxBolusUnits: maxBolusUnits, basalSchedule: schedule)
    }
}

@MainActor
final class MFSBluetoothProvider: NSObject, BluetoothProvider, CBCentralManagerDelegate {
    private var central: CBCentralManager?
    private var observers: [BluetoothObserver] = []
    private var authorizationCompletions: [(BluetoothAuthorization) -> Void] = []

    var bluetoothAuthorization: BluetoothAuthorization {
        switch CBCentralManager.authorization {
        case .allowedAlways: return .authorized
        case .denied: return .denied
        case .restricted: return .restricted
        default: return .notDetermined
        }
    }

    var bluetoothState: BluetoothState {
        guard bluetoothAuthorization == .authorized, let central else { return .unknown }
        switch central.state {
        case .resetting: return .resetting
        case .unsupported: return .unsupported
        case .unauthorized: return .unauthorized
        case .poweredOff: return .poweredOff
        case .poweredOn: return .poweredOn
        default: return .unknown
        }
    }

    func authorizeBluetooth(_ completion: @escaping (BluetoothAuthorization) -> Void) {
        authorizationCompletions.append(completion)
        if central == nil { central = CBCentralManager(delegate: self, queue: .main) }
    }

    func addBluetoothObserver(_ observer: BluetoothObserver, queue: DispatchQueue) {
        observers.append(observer)
        if central == nil, bluetoothAuthorization == .authorized {
            central = CBCentralManager(delegate: self, queue: .main)
        }
    }

    func removeBluetoothObserver(_ observer: BluetoothObserver) {
        observers.removeAll { $0 === observer }
    }

    // The central manager is created on the main queue, so its callbacks arrive on the main thread.
    nonisolated func centralManagerDidUpdateState(_ central: CBCentralManager) {
        MainActor.assumeIsolated {
            let authorization = bluetoothAuthorization
            let state = bluetoothState
            authorizationCompletions.forEach { $0(authorization) }
            authorizationCompletions.removeAll()
            observers.forEach { $0.bluetoothDidUpdateState(state) }
        }
    }
}

@MainActor
enum OmnipodSetup {
    static let bluetooth = MFSBluetoothProvider()

    static let palette = LoopUIColorPalette(
        guidanceColors: GuidanceColors(acceptable: .green, warning: .orange, critical: .red),
        carbTintColor: .green,
        glucoseTintColor: .blue,
        insulinTintColor: .orange,
        loopStatusColorPalette: StateColorPalette(unknown: .gray, normal: .green, warning: .orange, error: .red),
        chartColorPalette: ChartColorPalette(axisLine: .gray, axisLabel: .darkGray, grid: .lightGray, presetTint: .purple, glucoseTint: .blue, insulinTint: .orange, carbTint: .green)
    )

    static let insulinTypes: [InsulinType] = [.novolog, .humalog, .apidra, .fiasp, .lyumjev]
}

/// Hosts OmnipodKit's own setup or settings screens.
struct OmnipodFlowView: UIViewControllerRepresentable {
    enum Mode {
        case setup(PumpManagerSetupSettings)
        case settings(OmniPumpManager)
    }

    let mode: Mode
    @ObservedObject var reader: OmnipodHistoryReader
    let onFinish: () -> Void

    func makeCoordinator() -> Coordinator { Coordinator(onFinish: onFinish) }

    func makeUIViewController(context: Context) -> UIViewController {
        var flow: PumpManagerViewController
        switch mode {
        case .setup(let settings):
            let result = OmniPumpManager.setupViewController(
                initialSettings: settings,
                bluetoothProvider: OmnipodSetup.bluetooth,
                colorPalette: OmnipodSetup.palette,
                allowDebugFeatures: false,
                prefersToSkipUserInteraction: false,
                allowedInsulinTypes: OmnipodSetup.insulinTypes)
            switch result {
            case .userInteractionRequired(let vc):
                flow = vc
            case .createdAndOnboarded(let created):
                if let manager = created as? OmniPumpManager { reader.adopt(manager) }
                DispatchQueue.main.async(execute: onFinish)
                return UIViewController()
            }
        case .settings(let manager):
            flow = manager.settingsViewController(
                bluetoothProvider: OmnipodSetup.bluetooth,
                colorPalette: OmnipodSetup.palette,
                allowDebugFeatures: false,
                allowedInsulinTypes: OmnipodSetup.insulinTypes)
        }
        var onboarding = flow
        onboarding.pumpManagerOnboardingDelegate = reader
        flow.completionDelegate = context.coordinator
        return flow
    }

    func updateUIViewController(_ uiViewController: UIViewController, context: Context) {}

    final class Coordinator: NSObject, CompletionDelegate {
        let onFinish: () -> Void
        init(onFinish: @escaping () -> Void) { self.onFinish = onFinish }

        func completionNotifyingDidComplete(_ object: CompletionNotifying) {
            DispatchQueue.main.async(execute: onFinish)
        }
    }
}

/// Like Loop, therapy settings come first and the pump's own setup screens follow. Both live in one
/// full-screen presentation, so nothing has to be dismissed and re-presented between the two steps.
private struct PodPairingContainer: View {
    @ObservedObject var reader: OmnipodHistoryReader
    @Binding var values: PodSetupValues
    let onFinish: () -> Void
    @State private var settings: PumpManagerSetupSettings?

    var body: some View {
        if let settings {
            OmnipodFlowView(mode: .setup(settings), reader: reader, onFinish: onFinish)
                .ignoresSafeArea()
        } else {
            PodSetupForm(values: $values, cancel: onFinish) { chosen in
                DiagnosticsLog.shared.record("Omnipod", "Pairing started: therapy settings confirmed, opening pod setup")
                reader.connectNew()
                settings = chosen
            }
        }
    }
}

/// Presentation state for the pod screens. It lives above the list so the full-screen covers outlive the rows
/// that start them: adopting the new pod replaces the "Pair a new pod" row mid-flow, which would otherwise dismiss the cover.
@MainActor
final class OmnipodPresenter: ObservableObject {
    @Published var values = PodSetupValues()
    @Published var pairing = false
    @Published var settingsFlow: OmniPumpManager?
}

extension View {
    func omnipodFlows(_ presenter: OmnipodPresenter, reader: OmnipodHistoryReader?) -> some View {
        modifier(OmnipodFlowsModifier(presenter: presenter, reader: reader))
    }
}

private struct OmnipodFlowsModifier: ViewModifier {
    @ObservedObject var presenter: OmnipodPresenter
    let reader: OmnipodHistoryReader?

    func body(content: Content) -> some View {
        content
            .fullScreenCover(isPresented: $presenter.pairing) {
                if let reader { PodPairingContainer(reader: reader, values: $presenter.values) { presenter.pairing = false } }
            }
            .fullScreenCover(item: Binding(get: { presenter.settingsFlow.map(IdentifiedManager.init) },
                                           set: { if $0 == nil { presenter.settingsFlow = nil } })) { item in
                if let reader {
                    OmnipodFlowView(mode: .settings(item.manager), reader: reader) { presenter.settingsFlow = nil }
                        .ignoresSafeArea()
                }
            }
    }

    private struct IdentifiedManager: Identifiable {
        let manager: OmniPumpManager
        var id: ObjectIdentifier { ObjectIdentifier(manager) }
    }
}

struct OmnipodSection: View {
    @ObservedObject var reader: OmnipodHistoryReader
    @EnvironmentObject private var profiles: InsulinProfileStore
    let presenter: OmnipodPresenter

    var body: some View {
        Section("Status") {
            if let summary = reader.podSummary {
                LabeledContent("Status", value: summary.status)
                if let expires = summary.expiresAt {
                    LabeledContent("Pod expires", value: expires.formatted(date: .abbreviated, time: .shortened))
                }
                if let units = reader.reservoir?.unitVolume {
                    LabeledContent("Reservoir", value: "\(units.formatted(.number.precision(.fractionLength(0...1)))) U")
                }
                if let manager = reader.manager {
                    Button("Pod settings and deactivation") { presenter.settingsFlow = manager }
                }
            } else {
                LabeledContent("Status", value: "No pod")
                Text("Pairing activates a new pod from this app: pair, prime, then insert the cannula. The pod then answers only to MFS, not to the Omnipod app or Loop, and it starts delivering the basal you enter. Have a new pod and your insulin ready.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                Button("Pair a new pod") {
                    DiagnosticsLog.shared.record("Omnipod", "Pair a new pod tapped")
                    presenter.values = PodSetupValues(profile: profiles.main)
                    presenter.pairing = true
                }
            }
            if let error = reader.lastError {
                Text(error).font(.footnote).foregroundStyle(.red)
            }
            NavigationLink("Troubleshooting") { OmnipodTroubleshootingView() }
        }
    }
}

private struct OmnipodTroubleshootingView: View {
    @ObservedObject private var log = DiagnosticsLog.shared

    var body: some View {
        List {
            Section {
                ShareLink("Share log", item: log.lines.filter { $0.contains("[Omnipod]") }.joined(separator: "\n"))
            } footer: {
                Text("Pod pairing messages, including pod communication logged by the pump kit, with the error that stopped a step.")
            }
            Section("Omnipod log") {
                let lines = log.lines.filter { $0.contains("[Omnipod]") }
                if lines.isEmpty { Text("Nothing logged yet.").font(.footnote).foregroundStyle(.secondary) }
                ForEach(Array(lines.suffix(150).reversed().enumerated()), id: \.offset) { _, line in
                    Text(line).font(.system(size: 10, design: .monospaced)).textSelection(.enabled)
                }
            }
        }
        .navigationTitle("Troubleshooting")
        .navigationBarTitleDisplayMode(.inline)
    }
}

private struct PodSetupForm: View {
    @Binding var values: PodSetupValues
    let cancel: () -> Void
    let start: (PumpManagerSetupSettings) -> Void

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    LabeledContent("Profile", value: values.profileName)
                    ForEach(Array(values.basalItems.enumerated()), id: \.offset) { _, item in
                        LabeledContent("Basal from \(clock(item.startTime))", value: "\(item.value.formatted(.number.precision(.fractionLength(0...3)))) u/h")
                    }
                    LabeledContent("Maximum basal", value: values.maxBasal.map { "\($0.formatted()) u/h" } ?? "Not set")
                    LabeledContent("Maximum bolus", value: values.maxBolusUnits.map { "\($0.formatted()) u" } ?? "Not set")
                } header: {
                    Text("Pod settings")
                } footer: {
                    Text("Taken from your main insulin profile (Manage > Insulin profiles). Change them there; they are remembered.")
                }
                if let problem = values.problem {
                    Text(problem).font(.footnote).foregroundStyle(.red)
                }
                Section {
                    Toggle("These match my prescribed therapy settings", isOn: $values.confirmed)
                    Button("Continue to pod setup") {
                        trace("Tapped", "Continue to pod setup")
                        if let settings = values.setupSettings { start(settings) }
                    }
                    .disabled(values.setupSettings == nil)
                }
            }
            .navigationTitle("Pair a new pod")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel", action: cancel) } }
        }
    }

    private func clock(_ seconds: TimeInterval) -> String {
        String(format: "%02d:%02d", Int(seconds) / 3600, Int(seconds) / 60 % 60)
    }
}
