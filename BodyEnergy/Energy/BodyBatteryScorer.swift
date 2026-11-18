import Foundation

struct BatteryAssessment: Codable, Equatable, Sendable {
    var level: Double
    var previousLevel: Double?
    var sleepCharge: Double
    var restCharge: Double
    var activityDrain: Double
    var awakeDrain: Double
    var stressDrain: Double
    var resetReason: String?
    var anchorDate: Date? = nil
    var algorithmVersion: Int? = nil

    var limitAdjustment: Double {
        guard let previousLevel, resetReason == nil else { return 0 }
        return level - previousLevel - sleepCharge - restCharge + activityDrain + awakeDrain + stressDrain
    }

    var isValid: Bool {
        level.isFinite && (0...100).contains(level)
            && (previousLevel.map { $0.isFinite && (0...100).contains($0) } ?? true)
            && [sleepCharge, restCharge, activityDrain, awakeDrain, stressDrain].allSatisfy { $0.isFinite && $0 >= 0 }
    }
}

struct BodyBatteryScorer {
    static let algorithmVersion = 5
    // A spot observation supports only this short interval, never hours before it.
    static let pressureSupportSeconds: TimeInterval = 15 * 60

    func level(previous: HealthRecord?, health: HealthSnapshot, recoveryScore: Int,
               initialScore: Int, pressure: StressSnapshot?, now: Date) -> Double {
        assessment(previous: previous, health: health, recoveryScore: recoveryScore,
                   initialScore: initialScore, pressure: pressure, now: now).level
    }

    func assessment(previous: HealthRecord?, health: HealthSnapshot, recoveryScore: Int,
                    initialScore: Int, pressure: StressSnapshot?, now: Date) -> BatteryAssessment {
        if health.scoringVersion == Self.algorithmVersion, health.morningRecovery?.isValid(at: now) == true,
           let result = health.cycleBattery, result.algorithmVersion == Self.algorithmVersion,
           result.isValid { return result }
        // Old snapshots can still be displayed, but never resume the old delta ledger.
        return BatteryAssessment(level: previous?.batteryLevel ?? Double(initialScore), previousLevel: nil,
            sleepCharge: 0, restCharge: 0, activityDrain: 0, awakeDrain: 0, stressDrain: 0,
            resetReason: "等待完整主睡眠与区间数据后，建立新的晨间电量起点。")
    }

    func replay(morning: MorningRecovery, sleep: [DateInterval], activeEnergy: [TimedHealthValue],
                pressures: [PressureMeasurement], through end: Date,
                calibration: BatteryCalibration = .reference) -> BatteryAssessment {
        let start = morning.sleepEnd
        let initial = Double(morning.score.clamped(to: 0...100))
        let kcalPerPoint = calibration.activityKcalPerPoint.isFinite
            ? calibration.activityKcalPerPoint.clamped(to: 20...30) : BatteryCalibration.reference.activityKcalPerPoint
        guard end >= start, end.timeIntervalSince(start) <= 36 * 3600 else {
            return BatteryAssessment(level: initial, previousLevel: nil, sleepCharge: 0, restCharge: 0,
                activityDrain: 0, awakeDrain: 0, stressDrain: 0, resetReason: "晨间恢复记录已过期，等待新的主睡眠。")
        }
        let sleeping = PhysiologyIntervals.union(sleep).compactMap { PhysiologyIntervals.clip($0, start: start, end: end) }
        let energy = Array(Set(activeEnergy.filter {
            $0.value.isFinite && $0.value >= 0 && $0.start < $0.end && $0.start < end && $0.end > start
        })).sorted { $0.start == $1.start ? $0.end < $1.end : $0.start < $1.start }
        let analyzer = StressAnalyzer()
        let observations = pressures.filter {
            analyzer.isValid(measurement: $0) && !$0.isSleeping && $0.sampledAt <= end
                && $0.sampledAt.addingTimeInterval(Self.pressureSupportSeconds) > start
        }
        // Collapse duplicate timestamps deterministically before assigning support windows.
        let points = Dictionary(grouping: observations, by: \.sampledAt).values.compactMap { group in
            group.max {
                let left = analyzer.evaluate(measurement: $0).score
                let right = analyzer.evaluate(measurement: $1).score
                return left == right ? ($0.heartRateBPM == nil && $1.heartRateBPM != nil) : left < right
            }
        }.sorted { $0.sampledAt < $1.sampledAt }
        let pressureWindows = points.enumerated().compactMap { index, point -> (DateInterval, Int, Bool)? in
            let next = index + 1 < points.count ? points[index + 1].sampledAt : end
            let until = min(next, point.sampledAt.addingTimeInterval(Self.pressureSupportSeconds), end)
            guard let interval = PhysiologyIntervals.clip(DateInterval(start: point.sampledAt, end: max(point.sampledAt, until)),
                                                          start: start, end: end) else { return nil }
            return (interval, analyzer.evaluate(measurement: point).score, point.heartRateBPM != nil)
        }
        var boundaries = Set([start, end])
        for interval in sleeping { boundaries.formUnion([interval.start, interval.end]) }
        for sample in energy { boundaries.formUnion([max(start, sample.start), min(end, sample.end)]) }
        for point in pressureWindows { boundaries.formUnion([point.0.start, point.0.end]) }
        let times = boundaries.sorted()
        var result = BatteryAssessment(level: initial, previousLevel: initial, sleepCharge: 0, restCharge: 0,
                                       activityDrain: 0, awakeDrain: 0, stressDrain: 0, resetReason: nil,
                                       anchorDate: start, algorithmVersion: Self.algorithmVersion)
        for (beginning, ending) in zip(times, times.dropFirst()) where ending > beginning {
            let seconds = ending.timeIntervalSince(beginning)
            let hours = seconds / 3600
            let midpoint = beginning.addingTimeInterval(seconds / 2)
            let asleep = sleeping.contains { $0.start <= midpoint && midpoint < $0.end }
            let kcal = energy.reduce(0.0) { sum, sample in
                let overlap = max(0, min(ending, sample.end).timeIntervalSince(max(beginning, sample.start)))
                return sum + sample.value * overlap / sample.end.timeIntervalSince(sample.start)
            }
            let sleepCharge = asleep ? hours * 7 * (0.35 + 0.65 * initial / 100) : 0
            let awakeDrain = asleep ? 0 : hours * 0.35
            var stressDrain = 0.0
            var restCharge = 0.0
            if !asleep, let point = pressureWindows.first(where: { $0.0.start <= midpoint && midpoint < $0.0.end }) {
                if point.1 > 55 {
                    stressDrain = Double(point.1 - 55) / 45 * hours * 1.5
                } else if point.1 < 30 && point.2 && kcal <= hours * 30 {
                    restCharge = Double(30 - point.1) / 30 * hours * 1.5
                }
            }
            let ceiling = asleep ? max(result.level, min(100, initial + 10)) : 100
            result.level = (result.level + sleepCharge + restCharge - kcal / kcalPerPoint - awakeDrain - stressDrain)
                .clamped(to: 0...ceiling)
            result.sleepCharge += sleepCharge
            result.restCharge += restCharge
            result.activityDrain += kcal / kcalPerPoint
            result.awakeDrain += awakeDrain
            result.stressDrain += stressDrain
        }
        return result
    }
}

struct BatteryFeedbackSummary {
    struct Group {
        var count: Int
        var averageScore: Double?

        init(_ scores: [Double]) {
            count = scores.count
            averageScore = scores.isEmpty ? nil : scores.reduce(0, +) / Double(scores.count)
        }
    }

    var feedbackCount: Int
    var energyFeedbackCount: Int
    var pressureFeedbackCount: Int
    var energyRecordedDays: Int
    var pressureRecordedDays: Int
    var tired: Group
    var okay: Group
    var tense: Group
    var relaxed: Group

    var energyPairedCount: Int { tired.count + okay.count }
    var pressurePairedCount: Int { tense.count + relaxed.count }

    static func assess(checkIns: [ActivityRecord], levels: [BatteryTimelinePoint], pressures: [EnergyPressureSample],
                       pressureMetric: HRVMetric, sleepingPressureDates: Set<Date> = [],
                       now: Date, calendar: Calendar = .current) -> Self {
        // These are product matching windows, not validated clinical thresholds.
        // Keep feelings as separate labels; a non-tired response is not proof of high energy.
        let start = calendar.date(byAdding: .day, value: -28, to: now) ?? now.addingTimeInterval(-28 * 86400)
        var identifiers = Set<UUID>()
        let recent = checkIns.filter {
            $0.kind == .checkIn && $0.isValid(at: now) && $0.completedAt >= start && $0.completedAt <= now
        }.sorted {
            $0.completedAt == $1.completedAt ? $0.id.uuidString < $1.id.uuidString : $0.completedAt < $1.completedAt
        }.filter { identifiers.insert($0.id).inserted }
        let validLevels = levels.filter {
            $0.date.timeIntervalSince1970.isFinite && $0.date >= start.addingTimeInterval(-30 * 60) && $0.date <= now
                && $0.level.isFinite && (0...100).contains($0.level)
                && $0.assessment?.algorithmVersion == BodyBatteryScorer.algorithmVersion
                && $0.assessment?.isValid == true && $0.assessment?.level == $0.level
        }
        // Ignore ambiguous duplicate timestamps instead of selecting an arbitrary score.
        let uniqueLevels = Dictionary(grouping: validLevels, by: \.date).values.compactMap { group -> BatteryTimelinePoint? in
            guard let first = group.first, group.allSatisfy({ $0.level == first.level }) else { return nil }
            return first
        }
        let validPressures = pressures.filter {
            $0.algorithmVersion == StressSnapshot.algorithmVersion && $0.metric == pressureMetric
                && $0.date.timeIntervalSince1970.isFinite && $0.date >= start.addingTimeInterval(-15 * 60)
                && $0.date <= now && (0...100).contains($0.score) && !sleepingPressureDates.contains($0.date)
        }
        let uniquePressures = Dictionary(grouping: validPressures, by: \.date).values.compactMap { group -> EnergyPressureSample? in
            guard let first = group.first, group.allSatisfy({ $0.score == first.score }) else { return nil }
            return first
        }
        var energyDates = Set<Date>()
        var pressureDates = Set<Date>()
        var usedEnergy = Set<Date>()
        var usedPressure = Set<Date>()
        var tired: [Double] = []
        var okay: [Double] = []
        var tense: [Double] = []
        var relaxed: [Double] = []
        for checkIn in recent {
            let date = checkIn.completedAt
            switch checkIn.feeling {
            case .tired, .okay:
                guard let point = uniqueLevels.filter({
                    $0.date <= date && date.timeIntervalSince($0.date) <= 30 * 60
                }).max(by: { $0.date < $1.date }), usedEnergy.insert(point.date).inserted else { continue }
                energyDates.insert(calendar.startOfDay(for: date))
                if checkIn.feeling == .tired { tired.append(point.level) } else { okay.append(point.level) }
            case .tense, .relaxed:
                // Stored samples retain measurement time, not ingestion time. This is a
                // retrospective comparison, never evidence of a prediction shown beforehand.
                guard let point = uniquePressures.filter({
                    $0.date <= date && date.timeIntervalSince($0.date) <= 15 * 60
                }).max(by: { $0.date < $1.date }), usedPressure.insert(point.date).inserted else { continue }
                pressureDates.insert(calendar.startOfDay(for: date))
                if checkIn.feeling == .tense { tense.append(Double(point.score)) } else { relaxed.append(Double(point.score)) }
            case nil: break
            }
        }
        return Self(feedbackCount: recent.count,
            energyFeedbackCount: recent.filter { $0.feeling == .tired || $0.feeling == .okay }.count,
            pressureFeedbackCount: recent.filter { $0.feeling == .tense || $0.feeling == .relaxed }.count,
            energyRecordedDays: energyDates.count, pressureRecordedDays: pressureDates.count,
            tired: Group(tired), okay: Group(okay), tense: Group(tense), relaxed: Group(relaxed))
    }
}

struct BatteryCalibrationScorer {
    func dailyHistory(energy: [TimedHealthValue], now: Date, calendar: Calendar = .current) -> [ActivityEnergyDay] {
        let today = calendar.startOfDay(for: now)
        let start = calendar.date(byAdding: .day, value: -28, to: today) ?? today
        let samples = Array(Set(energy.filter { $0.start < $0.end && $0.end >= start && $0.end < today && $0.value.isFinite && $0.value >= 0 }))
        var daily: [ActivityEnergyDay] = []
        for offset in -28..<0 {
            guard let day = calendar.date(byAdding: .day, value: offset, to: today),
                  let next = calendar.date(byAdding: .day, value: 1, to: day) else { continue }
            let records = samples.filter { $0.start < next && $0.end > day }
            guard records.count >= 12, let first = records.map(\.start).min(), let last = records.map(\.end).max(),
                  min(last, next).timeIntervalSince(max(first, day)) >= 8 * 3600 else { continue }
            let total = records.reduce(0.0) { result, sample in
                let duration = PhysiologyIntervals.clip(DateInterval(start: sample.start, end: sample.end), start: day, end: next)?.duration ?? 0
                return result + sample.value * duration / sample.end.timeIntervalSince(sample.start)
            }
            if (50...4000).contains(total) { daily.append(ActivityEnergyDay(day: day, kcal: total)) }
        }
        return daily
    }

    func assess(energy: [TimedHealthValue], now: Date, calendar: Calendar = .current,
                history: ScoringHistory? = nil) -> BatteryCalibration {
        let today = calendar.startOfDay(for: now)
        let start = calendar.date(byAdding: .day, value: -28, to: today) ?? today
        var byDay = Dictionary(uniqueKeysWithValues: dailyHistory(energy: energy, now: now, calendar: calendar).map { ($0.day, $0.kcal) })
        if let history, history.isUsable(at: now, calendar: calendar) {
            for record in history.activityDays where record.day >= start && record.day < today {
                byDay[calendar.startOfDay(for: record.day)] = record.kcal
            }
        }
        let daily = Array(byDay.values)
        guard daily.count >= 7, let usual = PhysiologyIntervals.median(daily) else { return .reference }
        // Bounded relative-activity calibration; it does not infer physiological
        // energy or learn a fatigue model from a handful of subjective check-ins.
        let weight = (Double(daily.count - 7) / 14).clamped(to: 0...1)
        let relative = (usual / 650).clamped(to: 0.8...1.2)
        return BatteryCalibration(recordedDays: daily.count, usualActiveEnergyKcal: usual,
            activityKcalPerPoint: 25 * (1 + weight * (relative - 1)))
    }
}
