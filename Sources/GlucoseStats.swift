import Foundation

/// Ways to turn an average sensor glucose into an A1C estimate. They differ, so the user picks; see docs/A1C_ESTIMATES.md.
enum A1CMethod: String, Codable, CaseIterable, Identifiable {
    /// Glucose management indicator, from sensor data (Bergenstal 2018).
    case gmi
    /// Estimated average glucose relation, from the ADAG study of meter and sensor data (Nathan 2008), inverted.
    case adag

    var id: String { rawValue }
    var title: String { self == .gmi ? "GMI (CGM-based)" : "ADAG (eAG)" }
    var formula: String { self == .gmi ? "3.31 + 0.02392 × average mg/dl" : "(average mg/dl + 46.7) / 28.7" }

    func a1c(averageMgdl: Double) -> Double {
        switch self {
        case .gmi: return 3.31 + 0.02392 * averageMgdl
        case .adag: return (averageMgdl + 46.7) / 28.7
        }
    }
}

/// User-set limits for the stats panel, in mg/dl.
struct StatsSettings: Codable, Equatable {
    var lowMgdl: Double = 70
    var highMgdl: Double = 180
    var a1cMethod: A1CMethod = .gmi
}

final class StatsSettingsStore: ObservableObject {
    static let shared = StatsSettingsStore()
    @Published var settings: StatsSettings { didSet { defaults.set(try? JSONEncoder().encode(settings), forKey: key) } }
    private let defaults: UserDefaults
    private let key = "MFS.StatsSettings"

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        settings = defaults.data(forKey: key).flatMap { try? JSONDecoder().decode(StatsSettings.self, from: $0) } ?? StatsSettings()
    }
}

struct GlucoseStats: Equatable {
    let count: Int
    let averageMgdl: Double
    let standardDeviationMgdl: Double
    let predictedA1C: Double
    let percentBelow: Double
    let percentAbove: Double

    var coefficientOfVariation: Double { averageMgdl > 0 ? standardDeviationMgdl / averageMgdl * 100 : 0 }

    /// Each reading counts for the time until the next one (at most `maxGap`), so a sparse stretch is not over-weighted
    /// and a data gap adds nothing. nil when there are no readings.
    static func compute(readings: [GlucoseReading], low: Double, high: Double, method: A1CMethod = .gmi, maxGap: TimeInterval = 30 * 60) -> GlucoseStats? {
        let sorted = readings.sorted { $0.date < $1.date }
        guard !sorted.isEmpty else { return nil }
        var weights: [Double] = []
        for (i, r) in sorted.enumerated() {
            let next = i + 1 < sorted.count ? sorted[i + 1].date.timeIntervalSince(r.date) : 0
            weights.append(next > 0 && next <= maxGap ? next : 0)
        }
        if weights.reduce(0, +) == 0 { weights = Array(repeating: 1, count: sorted.count) }
        let total = weights.reduce(0, +)
        let values = sorted.map(\.milligramsPerDeciliter)
        let mean = zip(values, weights).map { $0 * $1 }.reduce(0, +) / total
        let variance = zip(values, weights).map { $1 * ($0 - mean) * ($0 - mean) }.reduce(0, +) / total
        let below = zip(values, weights).filter { $0.0 < low }.map(\.1).reduce(0, +) / total * 100
        let above = zip(values, weights).filter { $0.0 > high }.map(\.1).reduce(0, +) / total * 100
        return GlucoseStats(count: sorted.count, averageMgdl: mean, standardDeviationMgdl: variance.squareRoot(),
                            predictedA1C: method.a1c(averageMgdl: mean), percentBelow: below, percentAbove: above)
    }
}
