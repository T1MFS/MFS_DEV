import Foundation

/// Glucose readings shown by the UI, fed by whichever CGM host is active.
/// Every reading is kept on the device across launches and new builds.
///
/// `readings` are the sensor readings with fingerstick corrections applied (see `GlucoseCorrection`); the sensor history on disk is
/// never altered. Fingersticks are kept separately and appear in `manual`, `withManual` and `latest`.
final class GlucoseFeed: ObservableObject {
    @Published private(set) var readings: [GlucoseReading]
    @Published private(set) var manual: [ManualGlucose]
    private var raw: [GlucoseReading]
    /// Readings from trial sources (Apple Health, simulators), by source. Never saved, and shown only while a source is on.
    private var trial: [String: [GlucoseReading]] = [:]
    private let store: HistoryStore<GlucoseReading>?
    private let manualStore: HistoryStore<ManualGlucose>?

    init(store: HistoryStore<GlucoseReading>? = HistoryStore(filename: "glucose-history.json"),
         manualStore: HistoryStore<ManualGlucose>? = HistoryStore(filename: "manual-glucose-history.json")) {
        self.store = store
        self.manualStore = manualStore
        let loaded = (store?.load() ?? []).sorted { $0.date < $1.date }
        let fingersticks = (manualStore?.load() ?? []).sorted { $0.date < $1.date }
        raw = loaded
        manual = fingersticks
        let corrected = GlucoseCorrection.corrected(cgm: loaded, manual: fingersticks)
        readings = corrected
        withManual = GlucoseCorrection.withManual(corrected: corrected, manual: fingersticks)
    }

    /// Sensor readings as the sensor reported them, plus any trial readings that fall at other times.
    var sensorReadings: [GlucoseReading] {
        guard trial.values.contains(where: { !$0.isEmpty }) else { return raw }
        let known = Set(raw.map(\.date))
        let extra = trial.values.flatMap { $0 }.filter { !known.contains($0.date) }
        return Dictionary(grouping: raw + extra, by: \.date).compactMap { $0.value.first }.sorted { $0.date < $1.date }
    }

    /// Corrected sensor readings with the fingersticks included, for models and dosing.
    private(set) var withManual: [GlucoseReading]

    /// The newest glucose, whether from the sensor or a fingerstick.
    var latest: GlucoseReading? { withManual.last }

    func merge(_ new: [GlucoseReading]) {
        let known = Set(raw.map(\.date))
        let added = new.filter { !known.contains($0.date) }
        guard !added.isEmpty else { return }
        raw = (raw + added).sorted { $0.date < $1.date }
        store?.save(raw)
        recompute()
    }

    /// Replaces what one trial source has supplied. An empty list switches that source off.
    func setTrial(source: String, _ readings: [GlucoseReading]) {
        trial[source] = readings
        recompute()
    }

    /// Adds to what one trial source has supplied, skipping times it already has.
    func mergeTrial(source: String, _ readings: [GlucoseReading]) {
        let have = Set((trial[source] ?? []).map(\.date))
        let added = readings.filter { !have.contains($0.date) }
        guard !added.isEmpty else { return }
        setTrial(source: source, (trial[source] ?? []) + added)
    }

    @discardableResult
    func addManual(milligramsPerDeciliter: Double, at date: Date) -> ManualGlucose? {
        guard ManualGlucose.validRange.contains(milligramsPerDeciliter) else { return nil }
        let entry = ManualGlucose(date: date, milligramsPerDeciliter: milligramsPerDeciliter)
        manual = (manual + [entry]).sorted { $0.date < $1.date }
        manualStore?.save(manual)
        recompute()
        return entry
    }

    func removeManual(id: UUID) {
        guard manual.contains(where: { $0.id == id }) else { return }
        manual.removeAll { $0.id == id }
        manualStore?.save(manual)
        recompute()
    }

    private func recompute() {
        let corrected = GlucoseCorrection.corrected(cgm: sensorReadings, manual: manual)
        withManual = GlucoseCorrection.withManual(corrected: corrected, manual: manual)
        readings = corrected
    }
}
