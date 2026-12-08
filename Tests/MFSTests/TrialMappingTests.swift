import XCTest
@testable import MFS

final class TrialMappingTests: XCTestCase {
    private let t0 = Date(timeIntervalSince1970: 1_800_000_000)

    func testBasalBecomesRateAndBolusIsOneDose() {
        let doses = TrialMapping.doses(from: [
            HealthInsulinSample(start: t0, end: t0.addingTimeInterval(1800), units: 0.4, isBolus: false),
            HealthInsulinSample(start: t0.addingTimeInterval(60), end: t0.addingTimeInterval(60), units: 3, isBolus: true),
            HealthInsulinSample(start: t0, end: t0, units: 0.5, isBolus: false),
        ])
        XCTAssertEqual(doses.count, 2)
        XCTAssertEqual(doses.first(where: { $0.kind == .basal })?.amount ?? 0, 0.8, accuracy: 1e-9)
        XCTAssertEqual(doses.first(where: { $0.kind == .bolus })?.units, 3)
    }

    func testSimulatedDosesStopAtNow() {
        let doses = TrialMapping.simulatedDoses(now: t0)
        XCTAssertFalse(doses.isEmpty)
        XCTAssertTrue(doses.allSatisfy { $0.start <= t0 && $0.end <= t0 })
    }
}
