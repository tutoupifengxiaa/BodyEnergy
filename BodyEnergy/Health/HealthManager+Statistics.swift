import Foundation
import HealthKit

extension HealthManager {
    static func hourlyStress(from measurements: [PressureMeasurement], now: Date,
                             calendar: Calendar) -> [HourlyStress] {
        let analyzer = StressAnalyzer()
        let start = calendar.startOfDay(for: now)
        let valid = measurements.filter {
            $0.sampledAt >= start && $0.sampledAt <= now && analyzer.isValid(measurement: $0)
        }
        let metric = valid.max { $0.sampledAt < $1.sampledAt }?.metric
        let grouped = Dictionary(grouping: valid.filter { $0.metric == metric }) {
            calendar.dateInterval(of: .hour, for: $0.sampledAt)?.start ?? $0.sampledAt
        }
        return grouped.compactMap { hour, samples in
            guard let score = median(samples.map { Double(analyzer.evaluate(measurement: $0).score) }) else { return nil }
            return HourlyStress(hour: hour, score: Int(score.rounded()), hrvMetric: samples.first?.metric)
        }.sorted { $0.hour < $1.hour }
    }

    static func referenceHRVCalibration(_ reference: PressureMeasurement?, asOf date: Date,
                                       metric: HRVMetric, sourceIdentifier: String, isSleeping: Bool,
                                       duration: TimeInterval?, calendar: Calendar) -> HRVBaseline? {
        // Watch HealthKit history can be shorter than the phone's. Reuse only an
        // already calibrated, comparable phone baseline; never invent extra days.
        guard let reference, StressAnalyzer().isValid(measurement: reference),
              reference.metric == metric, reference.sourceIdentifier == sourceIdentifier,
              !sourceIdentifier.isEmpty, reference.isSleeping == isSleeping,
              reference.sampledAt <= date.addingTimeInterval(300),
              let expiry = calendar.date(byAdding: .day, value: 30, to: reference.sampledAt), expiry >= date else { return nil }
        let target = calendar.component(.hour, from: date) * 60 + calendar.component(.minute, from: date)
        let origin = calendar.component(.hour, from: reference.sampledAt) * 60
            + calendar.component(.minute, from: reference.sampledAt)
        let distance = abs(target - origin)
        guard min(distance, 24 * 60 - distance) <= 3 * 60 else { return nil }
        if metric == .rmssd {
            guard let duration, let original = reference.effectiveDurationSeconds,
                  duration.isFinite, abs(duration - original) <= 15 else { return nil }
        }
        return reference.baseline
    }

    static func isEligibleHRV(value: Double, interval: DateInterval, userEntered: Bool,
                              active: Bool, exclusions: [DateInterval]) -> Bool {
        StressAnalyzer().validHRV(value) && !userEntered && !active
            && !exclusions.contains { $0.start <= interval.end && $0.end >= interval.start }
    }

    static func personalRestingHeartRateBaseline(from history: [(date: Date, value: Double)], asOf date: Date,
                                                calendar: Calendar) -> Double? {
        let end = calendar.startOfDay(for: date)
        guard let start = calendar.date(byAdding: .day, value: -30, to: end) else { return nil }
        let daily = Dictionary(grouping: history.filter {
            $0.date >= start && $0.date < end && $0.value.isFinite
                && EnergyConfig.default.restingHeartRateValidRange.contains($0.value)
        }) { calendar.startOfDay(for: $0.date) }.values.compactMap { median($0.map(\.value)) }
        guard daily.count >= 7 else { return nil }
        return median(daily)
    }

    static func personalHRVBaseline(from history: [(date: Date, value: Double)], asOf date: Date,
                                    calendar: Calendar) -> Double? {
        personalHRVCalibration(from: history.map { ($0.date, $0.value, false) },
            asOf: date, isSleeping: false, calendar: calendar)?.medianMS
    }

    static func personalHRVCalibration(from history: [(date: Date, value: Double, isSleeping: Bool)],
                                       asOf date: Date, isSleeping: Bool, calendar: Calendar,
                                       metric: HRVMetric = .sdnn) -> HRVBaseline? {
        let end = calendar.startOfDay(for: date)
        guard let start = calendar.date(byAdding: .day, value: -30, to: end) else { return nil }
        let targetMinute = calendar.component(.hour, from: date) * 60 + calendar.component(.minute, from: date)
        let comparable = history.filter { sample in
            guard sample.date >= start, sample.date < end,
                  sample.isSleeping == isSleeping,
                  StressAnalyzer().validHRV(sample.value, metric: metric) else { return false }
            let minute = calendar.component(.hour, from: sample.date) * 60 + calendar.component(.minute, from: sample.date)
            let distance = abs(minute - targetMinute)
            return min(distance, 24 * 60 - distance) <= 3 * 60
        }
        let days = Dictionary(grouping: comparable) {
            calendar.startOfDay(for: $0.date)
        }
        let daily = days.values.compactMap { Self.median($0.map(\.value)) }
        guard daily.count >= 7, let center = Self.median(daily) else { return nil }
        // Each day has equal influence, including its ordinary within-day variation.
        let deviations = days.values.compactMap { day in
            Self.median(day.map { abs(log($0.value / center)) })
        }
        let spread = max(StressAnalyzer.minimumLogSpread, (Self.median(deviations) ?? 0) * 1.4826)
        return HRVBaseline(medianMS: center, logSpread: spread, dayCount: daily.count, hrvMetric: metric)
    }

    static func personalHRVTrend(from history: [(date: Date, value: Double, isSleeping: Bool)],
                                asOf date: Date, isSleeping: Bool, calendar: Calendar,
                                metric: HRVMetric = .sdnn) -> HRVTrend? {
        let end = calendar.startOfDay(for: date)
        guard let start = calendar.date(byAdding: .day, value: -60, to: end),
              let recentStart = calendar.date(byAdding: .day, value: -7, to: end) else { return nil }
        let target = calendar.component(.hour, from: date) * 60 + calendar.component(.minute, from: date)
        let samples = history.filter {
            guard $0.date >= start, $0.date < end, $0.isSleeping == isSleeping,
                  StressAnalyzer().validHRV($0.value, metric: metric) else { return false }
            let minute = calendar.component(.hour, from: $0.date) * 60 + calendar.component(.minute, from: $0.date)
            let distance = abs(minute - target)
            return min(distance, 24 * 60 - distance) <= 3 * 60
        }
        let daily = Dictionary(grouping: samples) { calendar.startOfDay(for: $0.date) }
            .compactMap { day, values -> (date: Date, value: Double)? in
                median(values.map(\.value)).map { (day, $0) }
            }
        let recent = daily.filter { $0.date >= recentStart }.map(\.value)
        let reference = daily.filter { $0.date < recentStart }.map(\.value)
        guard recent.count >= 3, reference.count >= 14,
              let recentMedian = median(recent), let referenceMedian = median(reference) else { return nil }
        return HRVTrend(recentMedianMS: recentMedian, referenceMedianMS: referenceMedian)
    }

    static func median(_ values: [Double]) -> Double? {
        guard !values.isEmpty else { return nil }
        let sorted = values.sorted()
        let middle = sorted.count / 2
        return sorted.count.isMultiple(of: 2) ? (sorted[middle - 1] + sorted[middle]) / 2 : sorted[middle]
    }
}
