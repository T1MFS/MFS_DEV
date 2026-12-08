import Foundation

/// An insulin delivery record read from Apple Health, as Loop and iAPS write them.
struct HealthInsulinSample: Equatable {
    var start: Date
    var end: Date
    /// Total insulin for the interval, in units.
    var units: Double
    var isBolus: Bool
}

enum TrialMapping {
    /// A bolus is one dose at its start. Basal comes as total units over an interval and becomes a rate in units per hour.
    static func doses(from samples: [HealthInsulinSample]) -> [InsulinDose] {
        samples.compactMap { sample in
            guard sample.units > 0 else { return nil }
            if sample.isBolus {
                return InsulinDose(kind: .bolus, start: sample.start, end: sample.start, amount: sample.units)
            }
            let hours = sample.end.timeIntervalSince(sample.start) / 3600
            guard hours > 0 else { return nil }
            return InsulinDose(kind: .basal, start: sample.start, end: sample.end, amount: sample.units / hours)
        }
        .sorted { $0.start < $1.start }
    }

    /// Health's insulin delivery reason metadata: 1 is basal, 2 is bolus. Other or missing values are treated as basal.
    static func isBolus(reason: Int?) -> Bool { reason == 2 }

    /// Three days of simulated delivery up to `now`: a basal rate in one-hour steps and three meal boluses a day.
    static func simulatedDoses(now: Date, calendar: Calendar = .current, basalUnitsPerHour: Double = 0.8,
                               boluses: [(hour: Double, units: Double)] = [(8, 4), (12.5, 5), (18.5, 6)]) -> [InsulinDose] {
        var doses: [InsulinDose] = []
        let today = calendar.startOfDay(for: now)
        for dayOffset in [-2, -1, 0] {
            guard let day = calendar.date(byAdding: .day, value: dayOffset, to: today) else { continue }
            for hour in 0..<24 {
                let start = day.addingTimeInterval(Double(hour) * 3600)
                if start >= now { break }
                doses.append(InsulinDose(kind: .basal, start: start, end: min(start.addingTimeInterval(3600), now), amount: basalUnitsPerHour))
            }
            for bolus in boluses {
                let time = day.addingTimeInterval(bolus.hour * 3600)
                if time <= now { doses.append(InsulinDose(kind: .bolus, start: time, end: time, amount: bolus.units)) }
            }
        }
        return doses.sorted { $0.start < $1.start }
    }
}
