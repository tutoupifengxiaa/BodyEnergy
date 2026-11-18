import Foundation

struct TrainingHistoryScorer {
    func assess(heartRates: [TimedHealthValue], workouts: [RecordedWorkout], now: Date,
                age: Int?, calendar: Calendar = .current) -> TrainingHistory {
        let today = calendar.startOfDay(for: now)
        var days: [(date: Date, minutes: Double)] = []
        for offset in -28..<0 {
            guard let start = calendar.date(byAdding: .day, value: offset, to: today),
                  let end = calendar.date(byAdding: .day, value: 1, to: start) else { continue }
            let hearts = heartRates.filter { $0.end >= start && $0.end < end && EnergyConfig.default.heartRateValidRange.contains($0.value) }
            let periods = workouts.map(\.interval).filter { $0.end > start && $0.start < end }
            let load = TrainingLoadScorer().assess(heartRates: hearts, workouts: periods, dayStart: start, through: end, age: age)
            if periods.isEmpty {
                // This means no recorded workout on a day with broad heart-rate
                // observations; an entirely unobserved date is not a rest day.
                guard hearts.count >= 12, let first = hearts.map(\.end).min(), let last = hearts.map(\.end).max(),
                      last.timeIntervalSince(first) >= 8 * 3600 else { continue }
            } else if !load.isReliable { continue }
            days.append((start, load.weightedMinutes))
        }
        let recentStart = calendar.date(byAdding: .day, value: -7, to: today) ?? today
        let recent = days.filter { $0.date >= recentStart }
        let earlier = days.filter { $0.date < recentStart }
        let reference = earlier.count >= 7 ? earlier : days
        let usual = reference.isEmpty ? 90 : reference.reduce(0) { $0 + $1.minutes } / Double(reference.count)
        var highDays = 0
        for offset in stride(from: -1, through: -7, by: -1) {
            guard let date = calendar.date(byAdding: .day, value: offset, to: today),
                  let day = days.first(where: { $0.date == date }), day.minutes >= max(120, usual * 1.5) else { break }
            highDays += 1
        }
        return TrainingHistory(asOf: now, recordedDays: days.count, recentRecordedDays: recent.count,
            usualDailyWeightedMinutes: usual,
            recentDailyWeightedMinutes: recent.isEmpty ? 0 : recent.reduce(0) { $0 + $1.minutes } / Double(recent.count),
            consecutiveHighDays: highDays,
            lastStrengthEnd: workouts.filter { $0.activity == .strength && $0.interval.duration >= 20 * 60 && $0.interval.end <= now }.map(\.interval.end).max())
    }
}

struct TrainingLoadScorer {
    // Product calibration of observed cardiovascular work, not a clinical limit.
    static let maximumSampleGap: TimeInterval = 120
    static let minimumCoverage = 0.7

    static func score(for weightedMinutes: Double) -> Int {
        guard weightedMinutes.isFinite else { return 0 }
        return Int((100 * (1 - exp(-max(0, weightedMinutes) / 180))).rounded()).clamped(to: 0...100)
    }

    func assess(heartRates: [TimedHealthValue], workouts: [DateInterval], dayStart: Date,
                through now: Date, age: Int?) -> TrainingLoad {
        let maximum = age.flatMap { (18...90).contains($0) ? 208 - 0.7 * Double($0) : nil } ?? 190
        let intervals = PhysiologyIntervals.union(workouts.compactMap {
            PhysiologyIntervals.clip($0, start: dayStart, end: now)
        })
        let duration = intervals.reduce(0) { $0 + $1.duration }
        let points = Dictionary(grouping: heartRates.filter {
            $0.end >= dayStart && $0.end <= now && $0.value.isFinite
                && EnergyConfig.default.heartRateValidRange.contains($0.value)
        }, by: \.end).compactMap { date, values -> (Date, Double)? in
            PhysiologyIntervals.median(Array(Set(values)).map(\.value)).map { (date, $0) }
        }.sorted { $0.0 < $1.0 }
        var observed = 0.0
        var weightedMinutes = 0.0
        for (left, right) in zip(points, points.dropFirst()) {
            let gap = right.0.timeIntervalSince(left.0)
            guard gap > 0, gap <= Self.maximumSampleGap else { continue }
            let pair = DateInterval(start: left.0, end: right.0)
            let seconds = intervals.reduce(0.0) { sum, workout in
                sum + (PhysiologyIntervals.clip(pair, start: workout.start, end: workout.end)?.duration ?? 0)
            }
            let ratio = (left.1 + right.1) / 2 / maximum
            let weight: Double
            switch ratio {
            case ..<0.5: weight = 0
            case ..<0.6: weight = 1
            case ..<0.7: weight = 2
            case ..<0.8: weight = 3
            case ..<0.9: weight = 4
            default: weight = 5
            }
            observed += seconds
            weightedMinutes += seconds / 60 * weight
        }
        let covered = duration == 0 || observed / duration >= Self.minimumCoverage
        let score = covered ? Self.score(for: weightedMinutes) : nil
        return TrainingLoad(dayStart: dayStart, measuredThrough: now, workoutSeconds: duration,
            observedSeconds: observed, weightedMinutes: weightedMinutes, score: score, referenceMaxHeartRate: maximum)
    }
}
