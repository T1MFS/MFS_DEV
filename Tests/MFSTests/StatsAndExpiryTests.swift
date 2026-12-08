import XCTest
@testable import MFS

final class StatsAndExpiryTests: XCTestCase {
    private let t0 = Date(timeIntervalSince1970: 1_800_000_000)

    private func readings(_ v: [Double]) -> [GlucoseReading] {
        v.enumerated().map { GlucoseReading(date: t0.addingTimeInterval(Double($0.offset) * 300), milligramsPerDeciliter: $0.element) }
    }

    func testStatsAverageDeviationA1CAndTimeOutsideLimits() throws {
        let s = try XCTUnwrap(GlucoseStats.compute(readings: readings([60, 100, 100, 200, 200]), low: 70, high: 180))
        XCTAssertEqual(s.averageMgdl, 115, accuracy: 1e-9)
        XCTAssertEqual(s.predictedA1C, 3.31 + 0.02392 * 115, accuracy: 1e-9)
        XCTAssertEqual(s.percentBelow, 25, accuracy: 1e-9)
        XCTAssertEqual(s.percentAbove, 25, accuracy: 1e-9)
        XCTAssertGreaterThan(s.standardDeviationMgdl, 0)
        XCTAssertNil(GlucoseStats.compute(readings: [], low: 70, high: 180))
    }

    func testA1CMethodsDiffer() throws {
        XCTAssertEqual(A1CMethod.gmi.a1c(averageMgdl: 154), 3.31 + 0.02392 * 154, accuracy: 1e-9)
        XCTAssertEqual(A1CMethod.adag.a1c(averageMgdl: 154), 7.0, accuracy: 0.01)
        let s = try XCTUnwrap(GlucoseStats.compute(readings: readings([154, 154]), low: 70, high: 180, method: .adag))
        XCTAssertEqual(s.predictedA1C, 7.0, accuracy: 0.01)
    }

    func testDataGapAddsNoWeight() throws {
        let gap = [GlucoseReading(date: t0, milligramsPerDeciliter: 100),
                   GlucoseReading(date: t0.addingTimeInterval(300), milligramsPerDeciliter: 100),
                   GlucoseReading(date: t0.addingTimeInterval(36000), milligramsPerDeciliter: 300)]
        let s = try XCTUnwrap(GlucoseStats.compute(readings: gap, low: 70, high: 180))
        XCTAssertEqual(s.percentAbove, 0, accuracy: 1e-9)
    }

    func testExpiryRowsTurnRedAndInsulinShowsOnlyWhenLow() {
        let now = t0
        var settings = ExpirySettings()
        let rows = DeviceExpiry.rows(cgmExpiresAt: now.addingTimeInterval(3 * 3600), podExpiresAt: now.addingTimeInterval(30 * 3600),
                                     reservoirUnits: 80, settings: settings, now: now)
        XCTAssertEqual(rows.map(\.title), ["CGM expires in", "Pod expires in"])
        XCTAssertEqual(rows.map(\.isRed), [true, false])
        settings.insulinRedUnits = 20
        let low = DeviceExpiry.rows(cgmExpiresAt: nil, podExpiresAt: nil, reservoirUnits: 12.5, settings: settings, now: now)
        XCTAssertEqual(low, [DeviceStatusRow(title: "Insulin left", text: "12.5 u", isRed: true)])
    }

    func testLibreExpiresAfterItsLifespanFromStart() {
        let settings = ExpirySettings()
        let rows = DeviceExpiry.rows(cgmExpiresAt: nil, libreStartedAt: t0.addingTimeInterval(-13 * 86400), podExpiresAt: nil,
                                     reservoirUnits: nil, settings: settings, now: t0)
        XCTAssertEqual(rows.first?.text, "1:00:00")
        XCTAssertEqual(rows.first?.isRed, false)
        XCTAssertEqual(DeviceExpiry.remaining(until: t0.addingTimeInterval(-1), now: t0), "expired")
        XCTAssertEqual(DeviceExpiry.remaining(until: t0.addingTimeInterval(2 * 86400 + 5 * 3600 + 7 * 60 + 30), now: t0), "2:05:07")
    }
}
