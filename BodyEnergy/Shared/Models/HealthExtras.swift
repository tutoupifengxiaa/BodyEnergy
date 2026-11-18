import Foundation

enum SleepStage: String, CaseIterable, Codable, Equatable, Sendable {
    case awake, core, deep, rem, unspecified

    var title: String {
        switch self {
        case .awake: return "清醒"
        case .core: return "核心睡眠"
        case .deep: return "深度睡眠"
        case .rem: return "REM 睡眠"
        case .unspecified: return "未分期睡眠"
        }
    }
}

struct SleepSegment: Codable, Equatable, Identifiable, Sendable {
    var start: Date
    var end: Date
    var stage: SleepStage
    var id: String { "\(start.timeIntervalSince1970)-\(end.timeIntervalSince1970)-\(stage.rawValue)" }
    var durationSeconds: TimeInterval { max(0, end.timeIntervalSince(start)) }
}

struct SleepDetails: Codable, Equatable, Sendable {
    var segments: [SleepSegment]
    var sourceTitle: String
    var startedAt: Date
    var endedAt: Date

    var totalSleepSeconds: TimeInterval {
        segments.filter { $0.stage != .awake }.reduce(0) { $0 + $1.durationSeconds }
    }
    var hasStages: Bool { segments.contains { [.core, .deep, .rem].contains($0.stage) } }
    func duration(for stage: SleepStage) -> TimeInterval {
        segments.filter { $0.stage == stage }.reduce(0) { $0 + $1.durationSeconds }
    }
}

enum FitnessBiologicalSex: String, Codable, Equatable, Sendable {
    case female, male, other
}

struct FitnessContext: Codable, Equatable, Sendable {
    var vo2MaxMLKgMin: Double?
    var sampledAt: Date?
    var dateOfBirth: DateComponents?
    var biologicalSex: FitnessBiologicalSex?
    var sourceTitle: String?
}

// Transient observations stay on the collecting device. Only the small summaries
// below are persisted and sent through WatchConnectivity.
struct TimedHealthValue: Hashable, Sendable {
    var start: Date
    var end: Date
    var value: Double
}

struct MainSleep: Equatable, Sendable {
    var intervals: [DateInterval]
    var start: Date { intervals[0].start }
    var end: Date { intervals[intervals.count - 1].end }
    var hours: Double { intervals.reduce(0) { $0 + $1.duration } / 3600 }
}

struct RecoveryQuality: Codable, Equatable, Sendable {
    var hrvSampleCount: Int
    var heartRateSampleCount: Int
    var hrvCoverage: Double
    var heartRateCoverage: Double
    var baselineWeight: Double

    var supportsTraining: Bool {
        hrvCoverage >= 0.75 && heartRateCoverage >= 0.75 && baselineWeight >= 0.5
    }
    var title: String { supportsTraining ? "采样分布较完整" : "参考评分 · 数据积累中" }
}

struct SleepQuality: Codable, Equatable, Sendable {
    var awakeMinutes: Double
    var awakeningCount: Int
    var recordingCoverage: Double
    var efficiency: Double?
    var recoveryPenalty: Double
}

struct SleepHistorySummary: Codable, Equatable, Sendable {
    var windowStart: Date
    var asOf: Date
    var targetSleepHours: Double
    var windowDays: Int
    var recordedDays: Int
    var debtHours: Double?
    var carriedDebtHours: Double?
    var regularityScore: Int?
    var timingShiftMinutes: Double?
    var recoveryPenalty: Double
}

struct MorningRecovery: Codable, Equatable, Sendable {
    var sleepStart: Date
    var sleepEnd: Date
    var sleepHours: Double
    var hrvMS: Double
    var sleepingHeartRateBPM: Double
    var hrvBaselineMS: Double?
    var heartRateBaselineBPM: Double?
    var baselineNightCount: Int
    var score: Int
    var sleepHistory: SleepHistorySummary? = nil
    var quality: RecoveryQuality? = nil
    var sleepQuality: SleepQuality? = nil

    var validUntil: Date { sleepEnd.addingTimeInterval(36 * 3600) }
    func isValid(at date: Date) -> Bool {
        sleepStart < sleepEnd && sleepEnd <= date && validUntil >= date
            && (0...100).contains(score) && sleepHours.isFinite && (0.5...16).contains(sleepHours)
            && EnergyConfig.default.hrvValidRange.contains(hrvMS)
            && EnergyConfig.default.restingHeartRateValidRange.contains(sleepingHeartRateBPM)
    }
}

struct TrainingLoad: Codable, Equatable, Sendable {
    var dayStart: Date
    var measuredThrough: Date
    var workoutSeconds: Double
    var observedSeconds: Double
    var weightedMinutes: Double
    var score: Int?
    var referenceMaxHeartRate: Double

    var coverage: Double { workoutSeconds > 0 ? (observedSeconds / workoutSeconds).clamped(to: 0...1) : 1 }
    var isReliable: Bool { score != nil && coverage >= 0.95 }
}

struct RecordedWorkout: Sendable {
    var interval: DateInterval
    var activity: TrainingActivity?
}

struct TrainingHistory: Codable, Equatable, Sendable {
    var asOf: Date
    var recordedDays: Int
    var recentRecordedDays: Int
    var usualDailyWeightedMinutes: Double
    var recentDailyWeightedMinutes: Double
    var consecutiveHighDays: Int
    var lastStrengthEnd: Date?
}

struct DailyTrainingTarget: Equatable, Sendable {
    var lowerWeightedMinutes: Double
    var upperWeightedMinutes: Double
    var remainingWeightedMinutes: Double?
    var isConservative: Bool
    var avoidStrength: Bool
    var reason: String

    var lowerScore: Int { TrainingLoadScorer.score(for: lowerWeightedMinutes) }
    var upperScore: Int { TrainingLoadScorer.score(for: upperWeightedMinutes) }
}

struct SleepPlanningContext: Codable, Equatable, Sendable {
    var asOf: Date
    var napHours: Double
    var usualWakeMinutes: Int?
}

struct SleepPlan: Equatable, Sendable {
    var baselineHours: Double
    var debtHours: Double
    var loadHours: Double
    var napHours: Double
    var neededHours: Double
    var suggestedBedtime: Date
    var suggestedWakeTime: Date
    var isLearning: Bool
}

struct BatteryCalibration: Codable, Equatable, Sendable {
    var recordedDays: Int
    var usualActiveEnergyKcal: Double
    var activityKcalPerPoint: Double

    static let reference = BatteryCalibration(recordedDays: 0, usualActiveEnergyKcal: 650, activityKcalPerPoint: 25)
}

struct RecoveryNight: Codable, Equatable, Sendable {
    var start: Date
    var end: Date
    var hours: Double
    var hrvMS: Double
    var heartRateBPM: Double

    var isValid: Bool {
        start.timeIntervalSince1970.isFinite && end.timeIntervalSince1970.isFinite && start < end
            && hours.isFinite && (3...16).contains(hours) && hours * 3600 <= end.timeIntervalSince(start) + 1
            && EnergyConfig.default.hrvValidRange.contains(hrvMS)
            && EnergyConfig.default.restingHeartRateValidRange.contains(heartRateBPM)
    }
}

struct ActivityEnergyDay: Codable, Equatable, Sendable {
    var day: Date
    var kcal: Double
}

// Calculation inputs, separate from chart history and the current displayed score.
// Only summaries and sleep intervals are shared, never raw heart-rate samples.
struct ScoringHistory: Codable, Equatable, Sendable {
    var algorithmVersion: Int
    var asOf: Date
    var timeZoneIdentifier: String
    var nights: [RecoveryNight]
    var sleep: [DateInterval]
    var activityDays: [ActivityEnergyDay]
    var morningRecovery: MorningRecovery?

    func isUsable(at now: Date, calendar: Calendar = .current) -> Bool {
        guard algorithmVersion == BodyBatteryScorer.algorithmVersion,
              timeZoneIdentifier == calendar.timeZone.identifier,
              !nights.isEmpty || !sleep.isEmpty || !activityDays.isEmpty,
              asOf.isPlausible(at: now),
              let expiry = calendar.date(byAdding: .day, value: 32, to: asOf), expiry >= now else { return false }
        return nights.allSatisfy { $0.isValid && $0.end <= asOf }
            && sleep.allSatisfy { $0.start.timeIntervalSince1970.isFinite && $0.end.timeIntervalSince1970.isFinite && $0.start < $0.end && $0.end <= asOf }
            && activityDays.allSatisfy { $0.day.timeIntervalSince1970.isFinite && $0.day < calendar.startOfDay(for: asOf) && $0.kcal.isFinite && (50...4000).contains($0.kcal) }
            && (morningRecovery.map { $0.isValid(at: asOf) } ?? true)
    }
}
