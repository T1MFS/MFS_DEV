import Foundation

/// User-set limits for the stats panel, in mg/dl.
struct StatsSettings: Codable, Equatable {
    var lowMgdl: Double = 70
    var highMgdl: Double = 180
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
    /// Glucose management indicator, the A1C a sensor average predicts: 3.31 + 0.02392 x mean mg/dl (Bergenstal 2018).
    let predictedA1C: Double
    let percentBelow: Double
    let percentAbove: Double

    var coefficientOfVariation: Double { averageMgdl > 0 ? standardDeviationMgdl / averageMgdl * 100 : 0 }

    /// Each reading counts for the time until the next one (at most `maxGap`), so a sparse stretch is not over-weighted
    /// and a data gap adds nothing. nil when there are no readings.
    static func compute(readings: [GlucoseReading], low: Double, high: Double, maxGap: TimeInterval = 30 * 60) -> GlucoseStats? {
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
                            predictedA1C: 3.31 + 0.02392 * mean, percentBelow: below, percentAbove: above)
    }
}
