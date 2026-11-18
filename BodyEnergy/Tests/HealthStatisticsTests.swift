import XCTest
@testable import BodyEnergy

final class HealthStatisticsTests: XCTestCase {
    private var calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        return calendar
    }()
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    private func interval(_ startHour: Double, _ endHour: Double) -> DateInterval {
        DateInterval(start: Date(timeIntervalSince1970: startHour * 3600),
                     end: Date(timeIntervalSince1970: endHour * 3600))
    }

    func testMedian() {
        XCTAssertNil(HealthManager.median([]))
        XCTAssertEqual(HealthManager.median([3, 1, 2]), 2)
        XCTAssertEqual(HealthManager.median([4, 1, 3, 2]), 2.5)
    }

    func testSleepDurationMergesOverlapsAndIgnoresEmptyIntervals() {
        let intervals = [interval(0, 2), interval(1, 3), interval(5, 6), interval(8, 8)]
        XCTAssertEqual(HealthManager.sleepDuration(intervals), 4 * 3600)
        XCTAssertEqual(HealthManager.sleepDuration([]), 0)
    }

    func testPhysiologyUnionMergesTouchingAndOverlappingIntervals() {
        let merged = PhysiologyIntervals.union([interval(4, 6), interval(0, 2), interval(2, 3), interval(5, 5)])
        XCTAssertEqual(merged, [interval(0, 3), interval(4, 6)])
    }

    private func restingHistory(days: Int, values: [Double]) -> [(date: Date, value: Double)] {
        let today = calendar.startOfDay(for: now)
        return (1...days).flatMap { offset -> [(date: Date, value: Double)] in
            let day = calendar.date(byAdding: .day, value: -offset, to: today)!
            return values.enumerated().map { (day.addingTimeInterval(Double($0.offset + 1) * 3600), $0.element) }
        }
    }

    func testRestingBaselineNeedsSevenDaysOfHistory() {
        let six = restingHistory(days: 6, values: [60, 64])
        XCTAssertNil(HealthManager.personalRestingHeartRateBaseline(from: six, asOf: now, calendar: calendar))
        let seven = restingHistory(days: 7, values: [60, 64])
        XCTAssertEqual(HealthManager.personalRestingHeartRateBaseline(from: seven, asOf: now, calendar: calendar), 62)
    }

    func testRestingBaselineIgnoresTodayAndOutOfRangeValues() {
        var history = restingHistory(days: 7, values: [60, 64])
        history.append((calendar.startOfDay(for: now).addingTimeInterval(3600), 100))
        history.append((calendar.date(byAdding: .day, value: -2, to: calendar.startOfDay(for: now))!.addingTimeInterval(9 * 3600), 500))
        XCTAssertEqual(HealthManager.personalRestingHeartRateBaseline(from: history, asOf: now, calendar: calendar), 62)
    }

    func testEligibleHRVRejectsManualActiveAndExcludedSamples() {
        let sample = interval(10, 10.5)
        XCTAssertTrue(HealthManager.isEligibleHRV(value: 50, interval: sample, userEntered: false, active: false, exclusions: []))
        XCTAssertFalse(HealthManager.isEligibleHRV(value: 50, interval: sample, userEntered: true, active: false, exclusions: []))
        XCTAssertFalse(HealthManager.isEligibleHRV(value: 50, interval: sample, userEntered: false, active: true, exclusions: []))
        XCTAssertFalse(HealthManager.isEligibleHRV(value: 50, interval: sample, userEntered: false, active: false,
                                                   exclusions: [interval(10.25, 11)]))
        XCTAssertTrue(HealthManager.isEligibleHRV(value: 50, interval: sample, userEntered: false, active: false,
                                                  exclusions: [interval(12, 13)]))
    }
}
