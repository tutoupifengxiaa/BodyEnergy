import Foundation

struct NightlyVitalSample: Hashable, Sendable {
    var start: Date
    var end: Date
    var value: Double
    var sourceIdentifier: String
}

struct NightlyVitalSummary: Codable, Equatable, Sendable {
    var value: Double
    var sampledAt: Date
    var baselineValue: Double?
    var baselineNightCount: Int
    var sampleCount: Int

    fileprivate func isValid(maximum: Double) -> Bool {
        value.isFinite && value > 0 && value <= maximum
            && sampledAt.timeIntervalSince1970.isFinite
            && (0...28).contains(baselineNightCount) && (1...100_000).contains(sampleCount)
            && (baselineValue.map { $0.isFinite && $0 > 0 && $0 <= maximum } ?? true)
            && ((baselineNightCount >= 7) == (baselineValue != nil))
    }
}

struct NightlyVitals: Codable, Equatable, Sendable {
    var sleepStart: Date
    var sleepEnd: Date
    var respiratoryRate: NightlyVitalSummary?
    var wristTemperature: NightlyVitalSummary?

    var isValid: Bool {
        guard sleepStart.timeIntervalSince1970.isFinite, sleepEnd.timeIntervalSince1970.isFinite,
              sleepStart < sleepEnd else { return false }
        let summaries = [respiratoryRate, wristTemperature].compactMap { $0 }
        return (respiratoryRate?.isValid(maximum: 120) ?? true)
            && (wristTemperature?.isValid(maximum: 60) ?? true)
            && summaries.allSatisfy {
                $0.sampledAt >= sleepStart && $0.sampledAt <= sleepEnd.addingTimeInterval(90 * 60)
            }
    }

    func isFresh(at date: Date) -> Bool {
        // These windows match the product's main-sleep lifecycle, not clinical cutoffs.
        isValid && date.timeIntervalSince1970.isFinite
            && date >= sleepEnd.addingTimeInterval(90 * 60)
            && date <= sleepEnd.addingTimeInterval(36 * 3600)
            && [respiratoryRate, wristTemperature].compactMap { $0 }.allSatisfy { $0.sampledAt <= date }
    }

    static func merged(_ current: NightlyVitals?, _ incoming: NightlyVitals?, at now: Date) -> NightlyVitals? {
        let current = current.flatMap { $0.isFresh(at: now) ? $0 : nil }
        let incoming = incoming.flatMap { $0.isFresh(at: now) ? $0 : nil }
        guard let current else { return incoming }
        guard let incoming else { return current }
        // A newer sleep supersedes the older window even when both metrics are
        // missing. Different windows must never borrow one another's readings.
        if current.sleepEnd != incoming.sleepEnd {
            return current.sleepEnd > incoming.sleepEnd ? current : incoming
        }
        if current.sleepStart != incoming.sleepStart {
            return current.sleepStart > incoming.sleepStart ? current : incoming
        }
        return NightlyVitals(sleepStart: current.sleepStart, sleepEnd: current.sleepEnd,
            respiratoryRate: preferred(current.respiratoryRate, incoming.respiratoryRate),
            wristTemperature: preferred(current.wristTemperature, incoming.wristTemperature))
    }

    private static func preferred(_ first: NightlyVitalSummary?, _ second: NightlyVitalSummary?) -> NightlyVitalSummary? {
        guard let first else { return second }
        guard let second else { return first }
        if first.sampledAt != second.sampledAt { return first.sampledAt > second.sampledAt ? first : second }
        // Keep the entire summary, including its own baseline. Stable ties make
        // a round trip order-independent; these rules are not quality estimates.
        if first.baselineNightCount != second.baselineNightCount {
            return first.baselineNightCount > second.baselineNightCount ? first : second
        }
        if first.sampleCount != second.sampleCount { return first.sampleCount > second.sampleCount ? first : second }
        if first.value != second.value { return first.value > second.value ? first : second }
        return (first.baselineValue ?? 0) >= (second.baselineValue ?? 0) ? first : second
    }
}

struct NightlyVitalsAnalyzer {
    // Research supports contextual, within-person comparison, not these specific
    // product windows or a score adjustment. See PMID 34526602 and
    // developer.apple.com/documentation/healthkit/hkquantitytypeidentifier/applesleepingwristtemperature.
    private let historyDays = 28
    private let minimumBaselineNights = 7

    func assess(sleep: [DateInterval], respiratory: [NightlyVitalSample],
                wristTemperature: [NightlyVitalSample], now: Date,
                calendar: Calendar = .current) -> NightlyVitals? {
        guard now.timeIntervalSince1970.isFinite,
              let current = PhysiologyIntervals.currentMainSleep(sleep, through: now),
              let historyStart = calendar.date(byAdding: .day, value: -historyDays,
                                               to: calendar.startOfDay(for: current.end)) else { return nil }
        let currentDay = calendar.startOfDay(for: current.end)
        let historical = PhysiologyIntervals.mainSleeps(sleep, through: now).filter {
            $0.end >= historyStart && $0.end < currentDay && $0.end < current.start
        }
        let nights = historical + [current]
        let result = NightlyVitals(sleepStart: current.start, sleepEnd: current.end,
            respiratoryRate: summary(samples: respiratory, maximum: 120, nights: nights, now: now, calendar: calendar),
            wristTemperature: summary(samples: wristTemperature, maximum: 60, nights: nights, now: now, calendar: calendar))
        return result.isFresh(at: now) ? result : nil
    }

    private func summary(samples: [NightlyVitalSample], maximum: Double, nights: [MainSleep],
                         now: Date, calendar: Calendar) -> NightlyVitalSummary? {
        guard !nights.isEmpty else { return nil }
        // Broad technical bounds reject corrupt values; they are not normal ranges.
        let usable = Set(samples.filter {
            $0.value.isFinite && $0.value > 0 && $0.value <= maximum
                && $0.start.timeIntervalSince1970.isFinite && $0.end.timeIntervalSince1970.isFinite
                && $0.start <= $0.end && $0.end <= now && $0.end.timeIntervalSince($0.start) <= 16 * 3600
                && !$0.sourceIdentifier.isEmpty && $0.sourceIdentifier.utf8.count <= 512
        })
        var assigned: [Int: [NightlyVitalSample]] = [:]
        for sample in usable {
            // Assign an interval to one sleep episode only, never to multiple nights.
            let matches = nights.indices.compactMap { index -> (index: Int, overlap: Double)? in
                let night = nights[index]
                if sample.start == sample.end {
                    return night.intervals.contains { $0.start <= sample.end && sample.end < $0.end }
                        ? (index, 1) : nil
                }
                guard sample.start >= night.start.addingTimeInterval(-90 * 60),
                      sample.end <= night.end.addingTimeInterval(90 * 60) else { return nil }
                let overlap = night.intervals.reduce(0.0) {
                    $0 + max(0, min($1.end, sample.end).timeIntervalSince(max($1.start, sample.start)))
                }
                return overlap > 0 && overlap / sample.end.timeIntervalSince(sample.start) >= 0.5
                    ? (index, overlap) : nil
            }
            if let match = matches.max(by: {
                $0.overlap == $1.overlap ? nights[$0.index].end < nights[$1.index].end : $0.overlap < $1.overlap
            }) {
                assigned[match.index, default: []].append(sample)
            }
        }
        let currentSamples = assigned[nights.count - 1] ?? []
        guard let latest = currentSamples.max(by: {
            if $0.end != $1.end { return $0.end < $1.end }
            if $0.start != $1.start { return $0.start < $1.start }
            return $0.sourceIdentifier < $1.sourceIdentifier
        }) else { return nil }
        let sameSource = currentSamples.filter { $0.sourceIdentifier == latest.sourceIdentifier }
        guard let value = PhysiologyIntervals.median(sameSource.map(\.value)) else { return nil }
        var daily: [Date: (hours: Double, end: Date, value: Double)] = [:]
        for index in nights.indices.dropLast() {
            let night = nights[index]
            let values = (assigned[index] ?? []).filter { $0.sourceIdentifier == latest.sourceIdentifier }.map(\.value)
            guard let median = PhysiologyIntervals.median(values) else { continue }
            let day = calendar.startOfDay(for: night.end)
            // Multiple sleep opportunities on one wake date count once. Prefer
            // the longest supported episode, then the later episode for a tie.
            if let previous = daily[day], previous.hours > night.hours
                || (previous.hours == night.hours && previous.end > night.end) { continue }
            daily[day] = (night.hours, night.end, median)
        }
        let baseline = daily.count >= minimumBaselineNights ? PhysiologyIntervals.median(daily.values.map(\.value)) : nil
        return NightlyVitalSummary(value: value, sampledAt: latest.end, baselineValue: baseline,
                                  baselineNightCount: daily.count, sampleCount: sameSource.count)
    }
}
