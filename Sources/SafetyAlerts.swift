import Foundation
import UserNotifications

/// Glucose thresholds and alert switch. No defaults: a threshold stays off until the user enters one (mg/dl).
/// Maximum bolus and maximum basal live on the main insulin profile.
struct GlucoseAlertSettings: Codable, Equatable {
    var urgentLowMgdl: Double?
    var lowMgdl: Double?
    var highMgdl: Double?
    var alertsEnabled = false
    /// Minutes before the same alert may fire again while glucose stays out of range.
    var repeatMinutes = 30

    var problem: String? {
        if let urgentLowMgdl, let lowMgdl, urgentLowMgdl >= lowMgdl { return "Urgent low must be below low." }
        if let lowMgdl, let highMgdl, lowMgdl >= highMgdl { return "Low must be below high." }
        if let urgentLowMgdl, let highMgdl, urgentLowMgdl >= highMgdl { return "Urgent low must be below high." }
        return nil
    }
}

enum GlucoseAlertKind: String, Equatable {
    case urgentLow, low, high

    var title: String {
        switch self {
        case .urgentLow: return "Urgent low glucose"
        case .low: return "Low glucose"
        case .high: return "High glucose"
        }
    }
}

enum GlucoseAlertEvaluator {
    /// The most serious alert this reading triggers, or nil when it is in range or the settings are invalid.
    static func alert(for mgdl: Double, settings: GlucoseAlertSettings) -> GlucoseAlertKind? {
        guard settings.alertsEnabled, settings.problem == nil else { return nil }
        if let urgent = settings.urgentLowMgdl, mgdl <= urgent { return .urgentLow }
        if let low = settings.lowMgdl, mgdl <= low { return .low }
        if let high = settings.highMgdl, mgdl >= high { return .high }
        return nil
    }

    /// Whether to notify: a new kind always does; the same kind waits out the repeat interval.
    static func shouldNotify(_ kind: GlucoseAlertKind, last: (kind: GlucoseAlertKind, date: Date)?, now: Date, repeatMinutes: Int) -> Bool {
        guard let last, last.kind == kind else { return true }
        return now.timeIntervalSince(last.date) >= Double(repeatMinutes) * 60
    }
}

@MainActor
final class SafetyAlertsStore: ObservableObject {
    static let shared = SafetyAlertsStore()

    @Published var settings: GlucoseAlertSettings { didSet { save() } }
    /// Alert currently showing for the latest reading, for an in-app banner.
    @Published private(set) var active: GlucoseAlertKind?

    private let defaults: UserDefaults
    private let key = "MFS.GlucoseAlertSettings"
    private var last: (kind: GlucoseAlertKind, date: Date)?

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        settings = defaults.data(forKey: key).flatMap { try? JSONDecoder().decode(GlucoseAlertSettings.self, from: $0) } ?? GlucoseAlertSettings()
    }

    private func save() { defaults.set(try? JSONEncoder().encode(settings), forKey: key) }

    func requestPermission() {
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge]) { granted, error in
            DiagnosticsLog.shared.record("Alerts", "Notification permission \(granted ? "granted" : "denied")\(error.map { ": \($0)" } ?? "")")
        }
    }

    /// Call when a new reading arrives.
    func check(_ reading: GlucoseReading, now: Date = Date()) {
        let kind = GlucoseAlertEvaluator.alert(for: reading.milligramsPerDeciliter, settings: settings)
        active = kind
        guard let kind else { last = nil; return }
        guard GlucoseAlertEvaluator.shouldNotify(kind, last: last, now: now, repeatMinutes: settings.repeatMinutes) else { return }
        last = (kind, now)
        let value = Int(reading.milligramsPerDeciliter.rounded())
        trace("Alert", "\(kind.rawValue) at \(value) mg/dl")
        let content = UNMutableNotificationContent()
        content.title = kind.title
        content.body = "\(value) mg/dl"
        content.sound = kind == .high ? .default : .defaultCritical
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: "glucose-alert", content: content, trigger: nil))
    }
}
