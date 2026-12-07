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

    private func pressure(at date: Date, heartRate: Double? = nil, sleeping: Bool = false) -> PressureMeasurement {
        PressureMeasurement(hrvMS: 50, baseline: HRVBaseline(medianMS: 50, logSpread: 0.2, dayCount: 10),
                            sampledAt: date, heartRateBPM: heartRate, restingHeartRateBPM: nil,
                            restingHeartRateBaselineBPM: nil, isSleeping: sleeping)
    }

    func testHourlyStressEstimatesHoursWithoutHRVFromHeartRate() {
        let current = calendar.dateInterval(of: .hour, for: now)!.start
        let anchorHour = current.addingTimeInterval(-4 * 3600)
        let anchor = pressure(at: anchorHour.addingTimeInterval(600))
        let base = StressAnalyzer().evaluate(measurement: anchor).score
        let hearts = [
            HealthManager.HourlyHeartRate(date: anchorHour.addingTimeInterval(300), bpm: 60, isSleeping: false),
            HealthManager.HourlyHeartRate(date: anchorHour.addingTimeInterval(3600 + 300), bpm: 60, isSleeping: false),
            HealthManager.HourlyHeartRate(date: anchorHour.addingTimeInterval(7200 + 300), bpm: 75, isSleeping: false),
            HealthManager.HourlyHeartRate(date: anchorHour.addingTimeInterval(10800 + 60), bpm: 50, isSleeping: false),
        ]
        let hours = HealthManager.hourlyStress(from: [anchor], heartRates: hearts, now: now, calendar: calendar)
        XCTAssertEqual(hours.map(\.hour), (0...3).map { anchorHour.addingTimeInterval(Double($0) * 3600) })
        XCTAssertNil(hours[0].heartRateEstimated)
        XCTAssertEqual(hours[1].score, base)
        XCTAssertGreaterThan(hours[2].score, base)
        XCTAssertLessThan(hours[3].score, base)
        XCTAssertTrue(hours[1...].allSatisfy { $0.heartRateEstimated == true })
    }

    func testHourlyStressDoesNotCompareSleepingHeartRateWithAwakeReading() {
        let current = calendar.dateInterval(of: .hour, for: now)!.start
        let anchorHour = current.addingTimeInterval(-2 * 3600)
        let anchor = pressure(at: anchorHour.addingTimeInterval(600), heartRate: 70)
        let hearts = [HealthManager.HourlyHeartRate(date: anchorHour.addingTimeInterval(3600 + 300), bpm: 50, isSleeping: true)]
        let hours = HealthManager.hourlyStress(from: [anchor], heartRates: hearts, now: now, calendar: calendar)
        XCTAssertEqual(hours.count, 1)
    }

    func testHRVCalibrationBlendsDefaultReferenceDuringFirstWeek() {
        func history(days: Int, value: Double) -> [(date: Date, value: Double, isSleeping: Bool)] {
            (1...max(1, days)).prefix(days).map { (now.addingTimeInterval(-Double($0) * 86_400), value, false) }
        }
        let fallback = EnergyConfig.default.baselines.targetHRV
        let empty = HealthManager.personalHRVCalibration(from: [], asOf: now, isSleeping: false, calendar: calendar)
        XCTAssertEqual(empty?.medianMS ?? 0, fallback, accuracy: 0.001)
        XCTAssertEqual(empty?.dayCount, 0)
        XCTAssertEqual(empty?.isProvisional, true)
        let partial = HealthManager.personalHRVCalibration(from: history(days: 3, value: 30), asOf: now,
                                                           isSleeping: false, calendar: calendar)!
        XCTAssertLessThan(partial.medianMS, fallback)
        XCTAssertGreaterThan(partial.medianMS, 30)
        let full = HealthManager.personalHRVCalibration(from: history(days: 7, value: 30), asOf: now,
                                                        isSleeping: false, calendar: calendar)!
        XCTAssertEqual(full.medianMS, 30, accuracy: 0.001)
        XCTAssertFalse(full.isProvisional)
        XCTAssertNil(HealthManager.personalHRVCalibration(from: history(days: 3, value: 30), asOf: now,
                                                          isSleeping: false, calendar: calendar, metric: .rmssd))
    }

    func testHourlyStressRepeatsLastReadingDuringSleep() {
        let current = calendar.dateInterval(of: .hour, for: now)!.start
        let anchorHour = current.addingTimeInterval(-3 * 3600)
        let anchor = pressure(at: anchorHour.addingTimeInterval(600), sleeping: true)
        let hearts = [HealthManager.HourlyHeartRate(date: anchorHour.addingTimeInterval(3600 + 300), bpm: 75, isSleeping: true)]
        let hours = HealthManager.hourlyStress(from: [anchor], heartRates: hearts, now: now, calendar: calendar)
        XCTAssertEqual(hours.count, 2)
        XCTAssertEqual(hours[1].score, StressAnalyzer().evaluate(measurement: anchor).score)
        XCTAssertEqual(hours[1].heartRateEstimated, true)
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
