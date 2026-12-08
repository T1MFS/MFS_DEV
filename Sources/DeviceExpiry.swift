import Foundation

/// User-set points at which the Manage status strip turns red or shows the insulin amount.
struct ExpirySettings: Codable, Equatable {
    var cgmRedHours: Double = 24
    /// How long a Libre sensor lasts, from its start. Abbott has changed this over the years, so it is set here.
    var libreLifespanDays: Double = 14
    var podRedHours: Double = 8
    /// The insulin row appears at or below this many units, and is red at or below `insulinRedUnits`.
    var insulinShowUnits: Double = 50
    var insulinRedUnits: Double = 20
}

final class ExpirySettingsStore: ObservableObject {
    static let shared = ExpirySettingsStore()
    @Published var settings: ExpirySettings { didSet { defaults.set(try? JSONEncoder().encode(settings), forKey: key) } }
    private let defaults: UserDefaults
    private let key = "MFS.ExpirySettings"

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        settings = defaults.data(forKey: key).flatMap { try? JSONDecoder().decode(ExpirySettings.self, from: $0) } ?? ExpirySettings()
    }
}

struct DeviceStatusRow: Equatable, Identifiable {
    let title: String
    let text: String
    let isRed: Bool
    /// Set for expiry rows; tapping the row swaps the countdown for this date and time.
    var expiresAt: Date? = nil
    var id: String { title }
}

enum DeviceExpiry {
    static func remaining(until date: Date, now: Date) -> String {
        let seconds = date.timeIntervalSince(now)
        guard seconds > 0 else { return "expired" }
        let minutes = Int(seconds / 60)
        return String(format: "%d:%02d:%02d", minutes / 1440, minutes / 60 % 24, minutes % 60)
    }

    static func rows(cgmExpiresAt: Date?, libreStartedAt: Date? = nil, podExpiresAt: Date?, reservoirUnits: Double?, settings: ExpirySettings, now: Date = Date()) -> [DeviceStatusRow] {
        var rows: [DeviceStatusRow] = []
        let libreExpiresAt = libreStartedAt.map { $0.addingTimeInterval(settings.libreLifespanDays * 86400) }
        if let cgmExpiresAt = cgmExpiresAt ?? libreExpiresAt {
            rows.append(DeviceStatusRow(title: "CGM expires in", text: remaining(until: cgmExpiresAt, now: now),
                                        isRed: cgmExpiresAt.timeIntervalSince(now) <= settings.cgmRedHours * 3600, expiresAt: cgmExpiresAt))
        }
        if let podExpiresAt {
            rows.append(DeviceStatusRow(title: "Pod expires in", text: remaining(until: podExpiresAt, now: now),
                                        isRed: podExpiresAt.timeIntervalSince(now) <= settings.podRedHours * 3600, expiresAt: podExpiresAt))
        }
        if let units = reservoirUnits, units <= settings.insulinShowUnits {
            rows.append(DeviceStatusRow(title: "Insulin left", text: "\(units.formatted(.number.precision(.fractionLength(0...1)))) u",
                                        isRed: units <= settings.insulinRedUnits))
        }
        return rows
    }
}
