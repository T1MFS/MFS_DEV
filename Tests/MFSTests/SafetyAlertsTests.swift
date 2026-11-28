import XCTest
@testable import MFS

final class SafetyAlertsTests: XCTestCase {
    private let settings = GlucoseAlertSettings(urgentLowMgdl: 55, lowMgdl: 70, highMgdl: 180, alertsEnabled: true)

    func testThresholdsPickMostSeriousAlert() {
        XCTAssertEqual(GlucoseAlertEvaluator.alert(for: 50, settings: settings), .urgentLow)
        XCTAssertEqual(GlucoseAlertEvaluator.alert(for: 65, settings: settings), .low)
        XCTAssertNil(GlucoseAlertEvaluator.alert(for: 120, settings: settings))
        XCTAssertEqual(GlucoseAlertEvaluator.alert(for: 200, settings: settings), .high)
    }

    func testDisabledOrInvalidSettingsNeverAlert() {
        var off = settings; off.alertsEnabled = false
        XCTAssertNil(GlucoseAlertEvaluator.alert(for: 40, settings: off))
        var bad = settings; bad.lowMgdl = 50
        XCTAssertNil(GlucoseAlertEvaluator.alert(for: 40, settings: bad))
        XCTAssertNil(GlucoseAlertEvaluator.alert(for: 40, settings: GlucoseAlertSettings(alertsEnabled: true)))
    }

    func testSameAlertWaitsForRepeatInterval() {
        let now = Date()
        let last = (kind: GlucoseAlertKind.low, date: now.addingTimeInterval(-10 * 60))
        XCTAssertFalse(GlucoseAlertEvaluator.shouldNotify(.low, last: last, now: now, repeatMinutes: 30))
        XCTAssertTrue(GlucoseAlertEvaluator.shouldNotify(.urgentLow, last: last, now: now, repeatMinutes: 30))
        XCTAssertTrue(GlucoseAlertEvaluator.shouldNotify(.low, last: last, now: now.addingTimeInterval(30 * 60), repeatMinutes: 30))
    }
}
