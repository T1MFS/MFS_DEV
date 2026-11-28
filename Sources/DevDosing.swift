import Foundation
import LoopKit
import OmnipodKit

/// Build switch for sending a bolus to the paired pod. Off in every normal build.
/// To turn it on for a development build, set the user-defined build setting MFS_DOSING_FLAGS=MFS_ALLOW_DOSING
/// (Xcode: MFS target > Build Settings, or `xcodebuild ... MFS_DOSING_FLAGS=MFS_ALLOW_DOSING`).
/// This file is the only place MFS code calls a delivery command; scripts/check_no_delivery_commands.sh allows it here.
enum DosingBuild {
    static var allowsDelivery: Bool {
        #if MFS_ALLOW_DOSING
        return true
        #else
        return false
        #endif
    }

    /// Largest single dose this app will send, whatever the pod's own limit allows.
    static let maxBolusUnits = 10.0
}

enum DoseDeliveryError: LocalizedError {
    case disabled, noPod, invalidAmount(Double), overLimit(Double)

    var errorDescription: String? {
        switch self {
        case .disabled: return "Dosing is turned off in this build."
        case .noPod: return "No Omnipod DASH is paired."
        case .invalidAmount(let units): return "\(units) u is not a valid dose."
        case .overLimit(let limit): return "Doses above \(limit) u are not sent by this app."
        }
    }
}

extension OmnipodHistoryReader {
    /// Sends one bolus to the pod and returns once the pod has accepted it. Throws if dosing is not enabled in this build.
    @MainActor
    func deliverBolus(units: Double, recommended: Double?) async throws {
        #if MFS_ALLOW_DOSING
        guard let manager else { throw DoseDeliveryError.noPod }
        guard units > 0, units.isFinite else { throw DoseDeliveryError.invalidAmount(units) }
        guard units <= DosingBuild.maxBolusUnits else { throw DoseDeliveryError.overLimit(DosingBuild.maxBolusUnits) }
        let activation = BolusActivationType.activationTypeFor(recommendedAmount: recommended, bolusAmount: units)
        DiagnosticsLog.shared.record("Dosing", "Sending bolus \(units) u (recommended \(recommended.map { "\($0)" } ?? "none"))")
        do {
            try await manager.enactBolus(doseId: UUID(), units: units, activationType: activation)
            DiagnosticsLog.shared.record("Dosing", "Pod accepted bolus \(units) u")
        } catch {
            DiagnosticsLog.shared.record("Dosing", "Bolus failed: \(error)")
            throw error
        }
        #else
        throw DoseDeliveryError.disabled
        #endif
    }
}
