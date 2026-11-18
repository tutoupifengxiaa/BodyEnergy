import Foundation

enum PhysiologyIntervals {
    static func clip(_ interval: DateInterval, start: Date, end: Date) -> DateInterval? {
        let beginning = max(interval.start, start)
        let ending = min(interval.end, end)
        return ending > beginning ? DateInterval(start: beginning, end: ending) : nil
    }

    static func union(_ intervals: [DateInterval]) -> [DateInterval] {
        let sorted = intervals.filter {
            $0.start.timeIntervalSince1970.isFinite && $0.end.timeIntervalSince1970.isFinite && $0.duration > 0
        }.sorted { $0.start == $1.start ? $0.end < $1.end : $0.start < $1.start }
        var result: [DateInterval] = []
        for interval in sorted {
            if let last = result.last, interval.start <= last.end {
                result[result.count - 1] = DateInterval(start: last.start, end: max(last.end, interval.end))
            } else { result.append(interval) }
        }
        return result
    }

    static func median(_ values: [Double]) -> Double? {
        let sorted = values.filter(\.isFinite).sorted()
        guard !sorted.isEmpty else { return nil }
        let middle = sorted.count / 2
        return sorted.count.isMultiple(of: 2) ? (sorted[middle - 1] + sorted[middle]) / 2 : sorted[middle]
    }

    static func sleepEpisodes(_ intervals: [DateInterval]) -> [MainSleep] {
        var episodes: [MainSleep] = []
        for interval in union(intervals) {
            if let last = episodes.last, interval.start.timeIntervalSince(last.end) <= 90 * 60 {
                episodes[episodes.count - 1].intervals.append(interval)
            } else { episodes.append(MainSleep(intervals: [interval])) }
        }
        return episodes
    }

    static func mainSleeps(_ intervals: [DateInterval], through now: Date) -> [MainSleep] {
        // Allow daytime main sleep. Wait for the episode's 90-minute merge window
        // to close, so a brief awakening cannot prematurely create a new morning.
        var mains: [MainSleep] = []
        for episode in sleepEpisodes(intervals) where (0.5...16).contains(episode.hours) && episode.end.addingTimeInterval(90 * 60) <= now {
            if let previous = mains.last, episode.start.timeIntervalSince(previous.end) < 12 * 3600,
               episode.hours < 6 { continue }
            mains.append(episode)
        }
        return mains
    }

    static func currentMainSleep(_ intervals: [DateInterval], through now: Date) -> MainSleep? {
        let episodes = sleepEpisodes(intervals.filter { $0.end <= now })
        guard let main = mainSleeps(intervals, through: now).last,
              main.end.addingTimeInterval(36 * 3600) >= now else { return nil }
        // A new sleep opportunity (even a short or unfinished one) retires the
        // previous recovery. Daytime naps close to the previous wake do not.
        guard !episodes.contains(where: {
            $0.end > main.end && $0.start.timeIntervalSince(main.end) >= 12 * 3600
        }) else { return nil }
        return main
    }
}

struct SleepHistoryScorer {
    var config: EnergyConfig = .default

    func assess(sleep: [DateInterval], now: Date, calendar: Calendar = .current) -> SleepHistorySummary? {
        let mains = PhysiologyIntervals.mainSleeps(sleep, through: now)
        guard let latest = PhysiologyIntervals.currentMainSleep(sleep, through: now) else { return nil }
        let settings = config.sleepHistory
        let windowDays = max(1, settings.windowDays)
        let lastDay = calendar.startOfDay(for: latest.end)
        guard let firstDay = calendar.date(byAdding: .day, value: 1 - windowDays, to: lastDay) else { return nil }
        // A day without a completed main sleep is unknown, never zero hours.
        // Attribute whole episodes to their wake date, including prior days' naps.
        let dailyMains = Dictionary(grouping: mains.filter {
            $0.end >= firstDay && $0.end <= latest.end
        }, by: { calendar.startOfDay(for: $0.end) })
        let totals = Dictionary(grouping: PhysiologyIntervals.sleepEpisodes(sleep).filter {
            $0.end >= firstDay && $0.end <= latest.end && $0.hours <= config.sleepValidRange.upperBound
        }, by: { calendar.startOfDay(for: $0.end) }).mapValues { $0.reduce(0) { $0 + $1.hours } }
        let days = dailyMains.keys.sorted()
        let target = config.baselines.targetSleepHours
        let debtLimit = max(1, settings.maximumDebtHours)
        var debt = 0.0
        var carriedDebt = 0.0
        for day in days {
            let hours = totals[day] ?? 0
            let repayment = min(max(0, hours - target) * settings.surplusRepaymentFraction.clamped(to: 0...1),
                                max(0, settings.maximumDailyRepaymentHours))
            debt = max(0, debt - repayment)
            if day == lastDay { carriedDebt = debt }
            debt = min(debtLimit, debt + max(0, target - hours))
        }

        func clockMinutes(_ date: Date) -> Double {
            let parts = calendar.dateComponents([.hour, .minute, .second], from: date)
            return Double((parts.hour ?? 0) * 60 + (parts.minute ?? 0)) + Double(parts.second ?? 0) / 60
        }
        func circularShift(_ a: Date, _ b: Date) -> Double {
            let delta = abs(clockMinutes(a) - clockMinutes(b))
            return min(delta, 24 * 60 - delta)
        }
        // Compare the longest main sleep on adjacent recorded dates. Do not bridge
        // missing dates or penalize a stable daytime schedule for its clock time.
        let representatives = days.compactMap { day -> (Date, MainSleep)? in
            guard let main = dailyMains[day]?.max(by: {
                $0.hours == $1.hours ? $0.end < $1.end : $0.hours < $1.hours
            }) else { return nil }
            return (day, main)
        }
        let shifts = zip(representatives, representatives.dropFirst()).compactMap { previous, current -> Double? in
            guard calendar.date(byAdding: .day, value: 1, to: previous.0) == current.0 else { return nil }
            return (circularShift(previous.1.start, current.1.start) + circularShift(previous.1.end, current.1.end)) / 2
        }
        let meanShift = shifts.count >= max(1, settings.minimumTimingPairs)
            ? shifts.reduce(0, +) / Double(shifts.count) : nil
        let regularity = meanShift.map { Int((100 * (1 - $0 / max(1, settings.irregularityFullScaleMinutes))).rounded()).clamped(to: 0...100) }
        let sufficient = days.count >= max(1, settings.minimumRecordedDays)
        // Today's shortage already affects the duration score. Only carried debt
        // adds a penalty; excess sleep repays part of debt and cannot be banked.
        let debtPenalty = sufficient ? max(0, settings.maximumDebtPenalty) * carriedDebt / debtLimit : 0
        let timingPenalty = regularity.map { max(0, settings.maximumRegularityPenalty) * Double(100 - $0) / 100 } ?? 0
        return SleepHistorySummary(windowStart: firstDay, asOf: latest.end, targetSleepHours: target,
            windowDays: windowDays, recordedDays: days.count, debtHours: sufficient ? debt : nil,
            carriedDebtHours: sufficient ? carriedDebt : nil, regularityScore: regularity,
            timingShiftMinutes: meanShift, recoveryPenalty: debtPenalty + timingPenalty)
    }
}

struct SleepQualityScorer {
    func assess(main: MainSleep, awake: [DateInterval], inBed: [DateInterval]) -> SleepQuality? {
        let asleep = PhysiologyIntervals.union(main.intervals)
        let window = DateInterval(start: main.start, end: main.end)
        let waking = PhysiologyIntervals.union(awake.compactMap {
            PhysiologyIntervals.clip($0, start: window.start, end: window.end)
        })
        let awakeSeconds = waking.reduce(0.0) { total, interval in
            let overlap = asleep.reduce(0.0) { $0 + (PhysiologyIntervals.clip($1, start: interval.start, end: interval.end)?.duration ?? 0) }
            return total + max(0, interval.duration - overlap)
        }
        let bed = PhysiologyIntervals.union(inBed.filter {
            $0.start <= main.start && $0.end >= main.end && $0.duration <= 18 * 3600
        })
        guard !waking.isEmpty || !bed.isEmpty else { return nil }
        let coverage = ((main.hours * 3600 + awakeSeconds) / max(1, window.duration)).clamped(to: 0...1)
        let efficiency = bed.first.map { (main.hours * 3600 / $0.duration).clamped(to: 0...1) }
        // Missing intervals are never interpreted as wake time. Only explicitly
        // recorded awakenings in a well-covered episode affect recovery.
        let wakeFraction = awakeSeconds / max(1, main.hours * 3600 + awakeSeconds)
        let penalty = coverage >= 0.9 ? (max(0, wakeFraction - 0.1) / 0.2).clamped(to: 0...1) * 4 : 0
        let awakenings = waking.filter { interval in
            asleep.reduce(0.0) { $0 + (PhysiologyIntervals.clip($1, start: interval.start, end: interval.end)?.duration ?? 0) } < interval.duration
        }.count
        return SleepQuality(awakeMinutes: awakeSeconds / 60, awakeningCount: awakenings,
            recordingCoverage: coverage, efficiency: efficiency, recoveryPenalty: penalty)
    }
}

struct MorningRecoveryScorer {
    var config: EnergyConfig = .default

    func assess(sleep: [DateInterval], hrv: [TimedHealthValue], heartRates: [TimedHealthValue],
                now: Date, calendar: Calendar = .current,
                awake: [DateInterval] = [], inBed: [DateInterval] = [],
                history: ScoringHistory? = nil) -> MorningRecovery? {
        let reference = history.flatMap { $0.isUsable(at: now, calendar: calendar) ? $0 : nil }
        let sleep = reference.map { PhysiologyIntervals.union(sleep + $0.sleep) } ?? sleep
        guard let main = PhysiologyIntervals.currentMainSleep(sleep, through: now) else { return nil }
        // Morning recovery is a shared anchor for this sleep cycle, not a frozen
        // battery level. New activity and pressure still drive local replay.
        if let shared = reference?.morningRecovery, shared.isValid(at: now),
           shared.sleepStart == main.start, shared.sleepEnd == main.end,
           abs(shared.sleepHours - main.hours) < 0.000001,
           shared.sleepHistory?.targetSleepHours == config.baselines.targetSleepHours { return shared }
        guard let current = markers(for: main, hrv: hrv, heartRates: heartRates),
              let historyStart = calendar.date(byAdding: .day, value: -30, to: main.start) else { return nil }
        func eligible(_ night: RecoveryNight) -> Bool {
            night.isValid && night.end < main.start && night.start >= historyStart
        }
        var byDay = Dictionary(grouping: nightlyHistory(sleep: sleep, hrv: hrv, heartRates: heartRates, now: now).filter(eligible),
                               by: { calendar.startOfDay(for: $0.end) })
        // Replace overlapping dates instead of counting the same night twice.
        for (day, nights) in Dictionary(grouping: (reference?.nights ?? []).filter(eligible),
                                       by: { calendar.startOfDay(for: $0.end) }) { byDay[day] = nights }
        let days = byDay.values
        let nightlyHRV = days.compactMap { PhysiologyIntervals.median($0.map(\.hrvMS)) }
        let nightlyHR = days.compactMap { PhysiologyIntervals.median($0.map(\.heartRateBPM)) }
        let hrvBaseline = PhysiologyIntervals.median(nightlyHRV)
        let heartBaseline = PhysiologyIntervals.median(nightlyHR)
        let weight = (Double(days.count) / Double(max(1, config.recoveryBaselineNights))).clamped(to: 0...1)
        let effectiveHRV = exp((1 - weight) * log(config.baselines.targetHRV) + weight * log(hrvBaseline ?? config.baselines.targetHRV))
        let effectiveHeart = (1 - weight) * config.baselines.targetRestingHeartRate + weight * (heartBaseline ?? config.baselines.targetRestingHeartRate)
        var input = EnergyInput(heartRateBPM: current.heartRate, heartRateVariabilityMS: current.hrv,
            restingHeartRateBPM: current.heartRate, sleepHours: main.hours, activeEnergyKcal: 0,
            hrvBaselineMS: effectiveHRV, restingHeartRateBaselineBPM: effectiveHeart)
        let logSpread = max(0.15, (PhysiologyIntervals.median(nightlyHRV.map { abs(log($0 / (hrvBaseline ?? effectiveHRV))) }) ?? 0) * 1.4826)
        let heartSpread = max(3, (PhysiologyIntervals.median(nightlyHR.map { abs($0 - (heartBaseline ?? effectiveHeart)) }) ?? 0) * 1.4826)
        input.recoveryHRVLogSpread = (1 - weight) * 0.25 + weight * logSpread
        input.recoveryHeartRateSpread = (1 - weight) * 5 + weight * heartSpread
        let sleepHistory = SleepHistoryScorer(config: config).assess(sleep: sleep, now: now, calendar: calendar)
        let sleepQuality = SleepQualityScorer().assess(main: main, awake: awake, inBed: inBed)
        var quality = current.quality
        quality.baselineWeight = weight
        let baseScore = EnergyScorer(config: config).computeScores(input: input).recoveryScore
        return MorningRecovery(sleepStart: main.start, sleepEnd: main.end, sleepHours: main.hours,
            hrvMS: current.hrv, sleepingHeartRateBPM: current.heartRate, hrvBaselineMS: hrvBaseline,
            heartRateBaselineBPM: heartBaseline, baselineNightCount: days.count,
            score: Int((Double(baseScore) - (sleepHistory?.recoveryPenalty ?? 0) - (sleepQuality?.recoveryPenalty ?? 0)).rounded()).clamped(to: 0...100),
            sleepHistory: sleepHistory, quality: quality, sleepQuality: sleepQuality)
    }

    func nightlyHistory(sleep: [DateInterval], hrv: [TimedHealthValue], heartRates: [TimedHealthValue],
                        now: Date) -> [RecoveryNight] {
        PhysiologyIntervals.mainSleeps(sleep, through: now).filter { $0.hours >= 3 }.compactMap { episode in
            guard let values = markers(for: episode, hrv: hrv, heartRates: heartRates) else { return nil }
            return RecoveryNight(start: episode.start, end: episode.end, hours: episode.hours,
                                 hrvMS: values.hrv, heartRateBPM: values.heartRate)
        }
    }

    private struct NightMarkers {
        var hrv: Double
        var heartRate: Double
        var quality: RecoveryQuality
    }

    private func markers(for episode: MainSleep, hrv: [TimedHealthValue],
                         heartRates: [TimedHealthValue]) -> NightMarkers? {
        func asleep(_ value: TimedHealthValue) -> Bool {
            episode.intervals.contains { $0.start <= value.end && value.end <= $0.end }
        }
        let variability = Array(Set(hrv.filter {
            $0.value.isFinite && EnergyConfig.default.hrvValidRange.contains($0.value) && asleep($0)
        })).sorted { $0.end < $1.end }
        let hearts = Array(Set(heartRates.filter {
            $0.value.isFinite && EnergyConfig.default.restingHeartRateValidRange.contains($0.value) && asleep($0)
        })).sorted { $0.end < $1.end }
        func coverage(_ samples: [TimedHealthValue]) -> Double {
            guard let first = samples.first, let last = samples.last else { return 0 }
            let duration = max(1, episode.end.timeIntervalSince(episode.start))
            let quarters = Set(samples.map { Int(($0.end.timeIntervalSince(episode.start) / duration * 4).clamped(to: 0...3)) })
            return min(Double(quarters.count) / 4, last.end.timeIntervalSince(first.end) / duration)
        }
        let hrvCoverage = coverage(variability)
        let heartCoverage = coverage(hearts)
        // Give each observed quarter of the sleep window one contribution.
        // A burst of measurements must not outweigh the rest of the night.
        // Four quarters reuse our coverage definition; this is an aggregation
        // choice, not a validated physiological recovery model (evidence S01).
        func timeBalancedMedian(_ samples: [TimedHealthValue]) -> Double? {
            let duration = max(1, episode.end.timeIntervalSince(episode.start))
            let quarters = Dictionary(grouping: samples) {
                Int(($0.end.timeIntervalSince(episode.start) / duration * 4).clamped(to: 0...3))
            }
            return PhysiologyIntervals.median(quarters.values.compactMap {
                PhysiologyIntervals.median($0.map(\.value))
            })
        }
        guard variability.count >= 2, hearts.count >= 6,
              hrvCoverage >= config.minimumNightCoverage, heartCoverage >= config.minimumNightCoverage,
              let hrvValue = timeBalancedMedian(variability),
              let heartValue = timeBalancedMedian(hearts) else { return nil }
        return NightMarkers(hrv: hrvValue, heartRate: heartValue,
            quality: RecoveryQuality(hrvSampleCount: variability.count, heartRateSampleCount: hearts.count,
                hrvCoverage: hrvCoverage, heartRateCoverage: heartCoverage, baselineWeight: 0))
    }
}

struct SleepPlanScorer {
    func context(sleep: [DateInterval], now: Date, calendar: Calendar = .current) -> SleepPlanningContext? {
        guard let main = PhysiologyIntervals.currentMainSleep(sleep, through: now) else { return nil }
        let naps = PhysiologyIntervals.union(sleep).compactMap { PhysiologyIntervals.clip($0, start: main.end, end: now) }
        let mains = PhysiologyIntervals.mainSleeps(sleep, through: now).filter { $0.end >= now.addingTimeInterval(-7 * 86400) }
        func minutes(_ date: Date) -> Int { calendar.component(.hour, from: date) * 60 + calendar.component(.minute, from: date) }
        let reference = minutes(main.end)
        let offsets = mains.map { Double((minutes($0.end) - reference + 2160) % 1440 - 720) }
        let usual = mains.count >= 3 ? PhysiologyIntervals.median(offsets).map { (reference + Int($0.rounded()) + 1440) % 1440 } : nil
        return SleepPlanningContext(asOf: now, napHours: naps.reduce(0) { $0 + $1.duration } / 3600, usualWakeMinutes: usual)
    }

    func plan(health: HealthSnapshot, goalHours: Double, bedtimeMinutes: Int,
              now: Date, calendar: Calendar = .current) -> SleepPlan? {
        guard let context = health.sleepPlanning, context.asOf <= now,
              now.timeIntervalSince(context.asOf) <= 6 * 3600,
              let history = health.sleepHistory else { return nil }
        let baseline = (goalHours.isFinite ? goalHours : 8).clamped(to: 7...9)
        let debt = min(2, max(0, history.debtHours ?? 0) / 3)
        let load = min(1, max(0, health.trainingLoad?.weightedMinutes ?? 0) / 240)
        let nap = min(3, max(0, context.napHours))
        let need = (baseline + debt + load - nap).clamped(to: 5...11)
        let wakeMinute = context.usualWakeMinutes ?? ((bedtimeMinutes.clamped(to: 0...1439) + Int(baseline * 60)) % 1440)
        guard let wake = calendar.nextDate(after: now, matching: DateComponents(hour: wakeMinute / 60, minute: wakeMinute % 60),
                                          matchingPolicy: .nextTime, repeatedTimePolicy: .first) else { return nil }
        let efficiency = health.sleepQuality?.efficiency.flatMap { $0.isFinite && $0 >= 0.7 && $0 <= 1 ? $0 : nil } ?? 1
        return SleepPlan(baselineHours: baseline, debtHours: debt, loadHours: load, napHours: nap, neededHours: need,
            suggestedBedtime: wake.addingTimeInterval(-min(11.5, need / efficiency) * 3600), suggestedWakeTime: wake,
            isLearning: history.debtHours == nil || context.usualWakeMinutes == nil || health.trainingLoad?.isReliable != true)
    }
}
