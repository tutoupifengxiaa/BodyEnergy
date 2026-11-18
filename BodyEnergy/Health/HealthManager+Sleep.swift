import Foundation
import HealthKit

extension HealthManager {
    static func recentSleep(in intervals: [DateInterval], now: Date, calendar: Calendar) -> (duration: TimeInterval, measuredAt: Date)? {
        guard let selection = recentSleepSelection(in: intervals, now: now, calendar: calendar) else { return nil }
        return (sleepDuration(selection.intervals), selection.measuredAt)
    }

    static func recentSleepSelection(in intervals: [DateInterval], now: Date,
                                             calendar: Calendar) -> (intervals: [DateInterval], measuredAt: Date)? {
        let sorted = intervals.compactMap { interval -> DateInterval? in
            guard interval.duration > 0, interval.start < now else { return nil }
            return DateInterval(start: interval.start, end: min(interval.end, now))
        }
            .sorted { $0.start < $1.start }
        var episodes: [[DateInterval]] = []
        for interval in sorted {
            if let lastEnd = episodes.last?.map(\.end).max(),
               interval.start.timeIntervalSince(lastEnd) <= 90 * 60 {
                episodes[episodes.count - 1].append(interval)
            } else {
                episodes.append([interval])
            }
        }

        let candidates = episodes.compactMap { episode -> (start: Date, periodStart: Date, priority: Int)? in
            guard let start = episode.first?.start, let end = episode.map(\.end).max(),
                  let evening = calendar.date(bySettingHour: 18, minute: 0, second: 0, of: start),
                  let periodStart = start >= evening ? evening : calendar.date(byAdding: .day, value: -1, to: evening)
            else { return nil }
            let crossesMidnight = !calendar.isDate(start, inSameDayAs: end)
            let hour = calendar.component(.hour, from: start)
            let duration = sleepDuration(episode)
            let priority: Int
            if crossesMidnight {
                priority = 2
            } else if hour >= 18 && duration >= 3 * 3600 {
                priority = 1
            } else if hour < 6 && duration >= 3 * 3600 {
                priority = 0
            } else {
                return nil
            }
            return (start, periodStart, priority)
        }
        guard let night = candidates.max(by: { left, right in
            if left.periodStart != right.periodStart { return left.periodStart < right.periodStart }
            if left.priority != right.priority { return left.priority < right.priority }
            return left.start < right.start
        }), let napCutoff = calendar.date(byAdding: .day, value: 1, to: night.periodStart),
              let midday = calendar.date(bySettingHour: 12, minute: 0, second: 0, of: napCutoff) else { return nil }

        let following = episodes.filter { episode in
            guard let start = episode.first?.start else { return false }
            return start >= night.start && start < napCutoff
        }
        let nightEnd = following.filter { ($0.first?.start ?? .distantFuture) < midday }
            .flatMap { $0 }.map(\.end).max() ?? night.start
        guard nightEnd.addingTimeInterval(HealthMetric.sleep.maxAge) >= now else { return nil }
        let sleep = following.flatMap { $0 }.compactMap { interval -> DateInterval? in
            let end = min(interval.end, napCutoff)
            return end > interval.start ? DateInterval(start: interval.start, end: end) : nil
        }
        let duration = sleepDuration(sleep)
        guard duration > 0 else { return nil }
        // Freshness follows the main sleep, so a nap cannot keep an old night current indefinitely.
        return (sleep, nightEnd)
    }

    static func sleepDetails(from samples: [HKCategorySample], sleepIntervals: [DateInterval]) -> SleepDetails? {
        guard let start = sleepIntervals.map(\.start).min(), let end = sleepIntervals.map(\.end).max(), end > start else { return nil }
        let sources = Dictionary(grouping: samples.filter {
            sleepStage(for: $0.value) != nil && $0.startDate < end && $0.endDate > start
        }) { $0.sourceRevision.source.bundleIdentifier }
        let preferred = sources.values.sorted { left, right in
            let leftWatch = left.contains { $0.sourceRevision.productType?.hasPrefix("Watch") == true }
            let rightWatch = right.contains { $0.sourceRevision.productType?.hasPrefix("Watch") == true }
            let leftStages = left.contains { [SleepStage.core, .deep, .rem].contains(sleepStage(for: $0.value) ?? .unspecified) }
            let rightStages = right.contains { [SleepStage.core, .deep, .rem].contains(sleepStage(for: $0.value) ?? .unspecified) }
            if leftStages != rightStages { return leftStages }
            if leftWatch != rightWatch { return leftWatch }
            let leftCoverage = sleepDuration(left.compactMap { stageInterval($0, start: start, end: end) })
            let rightCoverage = sleepDuration(right.compactMap { stageInterval($0, start: start, end: end) })
            if leftCoverage != rightCoverage { return leftCoverage > rightCoverage }
            return (left.first?.sourceRevision.source.bundleIdentifier ?? "") < (right.first?.sourceRevision.source.bundleIdentifier ?? "")
        }.first ?? []
        let observations = preferred.compactMap { sample -> SleepSegment? in
            guard let stage = sleepStage(for: sample.value), let interval = stageInterval(sample, start: start, end: end) else { return nil }
            return SleepSegment(start: interval.start, end: interval.end, stage: stage)
        }.sorted { $0.start == $1.start ? $0.end < $1.end : $0.start > $1.start }
        let boundaries = Set(sleepIntervals.flatMap { [$0.start, $0.end] } + observations.flatMap { [$0.start, $0.end] }).sorted()
        var segments: [SleepSegment] = []
        for (beginning, ending) in zip(boundaries, boundaries.dropFirst()) {
            guard ending > beginning else { continue }
            let midpoint = beginning.addingTimeInterval(ending.timeIntervalSince(beginning) / 2)
            let asleep = sleepIntervals.contains { $0.start <= midpoint && midpoint < $0.end }
            let observation = observations.first { $0.start <= midpoint && midpoint < $0.end }
            let stage: SleepStage
            if asleep {
                // Keep the scoring input's deduplicated asleep union. A conflicting
                // awake sample cannot supply a known sleep stage for this interval.
                stage = observation?.stage == .awake ? .unspecified : (observation?.stage ?? .unspecified)
            } else if observation?.stage == .awake {
                stage = .awake
            } else { continue }
            if let previous = segments.last, previous.stage == stage, previous.end == beginning {
                segments[segments.count - 1].end = ending
            } else {
                segments.append(SleepSegment(start: beginning, end: ending, stage: stage))
            }
        }
        guard !segments.isEmpty else { return nil }
        let source = preferred.first?.sourceRevision.source.name ?? "Apple 健康"
        let supplemented = segments.contains { $0.stage == .unspecified }
        return SleepDetails(segments: segments, sourceTitle: supplemented ? "\(source) · 未分期片段已去重合并" : source,
                            startedAt: start, endedAt: end)
    }

    private static func stageInterval(_ sample: HKCategorySample, start: Date, end: Date) -> DateInterval? {
        let beginning = max(start, sample.startDate)
        let ending = min(end, sample.endDate)
        return ending > beginning ? DateInterval(start: beginning, end: ending) : nil
    }

    private static func sleepStage(for value: Int) -> SleepStage? {
        switch value {
        case HKCategoryValueSleepAnalysis.awake.rawValue: return .awake
        case HKCategoryValueSleepAnalysis.asleepCore.rawValue: return .core
        case HKCategoryValueSleepAnalysis.asleepDeep.rawValue: return .deep
        case HKCategoryValueSleepAnalysis.asleepREM.rawValue: return .rem
        case HKCategoryValueSleepAnalysis.asleepUnspecified.rawValue: return .unspecified
        default: return nil
        }
    }

    static func sleepDuration(_ intervals: [DateInterval]) -> TimeInterval {
        let sorted = intervals.filter { $0.duration > 0 }.sorted { $0.start < $1.start }
        guard var current = sorted.first else { return 0 }
        var total: TimeInterval = 0
        for next in sorted.dropFirst() {
            if next.start <= current.end {
                current = DateInterval(start: current.start, end: max(current.end, next.end))
            } else {
                total += current.duration
                current = next
            }
        }
        return total + current.duration
    }
}
