import Foundation

struct HealthRecord: Codable, Equatable, Sendable {
    let health: HealthSnapshot
    let energy: EnergySnapshot
    let stressScore: Int?
    let stressLevelTitle: String?
    let recommendation: WorkoutRecommendation
    let stressAlgorithmVersion: Int?
    let batteryLevel: Double?
    let batteryAssessment: BatteryAssessment?

    init(health: HealthSnapshot, energy: EnergySnapshot, stressScore: Int?,
         stressLevelTitle: String?, recommendation: WorkoutRecommendation, stressAlgorithmVersion: Int? = StressSnapshot.algorithmVersion,
         batteryLevel: Double? = nil, batteryAssessment: BatteryAssessment? = nil) {
        self.health = health
        self.energy = energy
        self.stressScore = stressScore
        self.stressLevelTitle = stressLevelTitle
        self.recommendation = recommendation
        self.stressAlgorithmVersion = stressAlgorithmVersion
        self.batteryLevel = batteryLevel
        self.batteryAssessment = batteryAssessment
    }

    var dailyMetrics: DailyMetrics {
        DailyMetrics(date: energy.updatedAt, energyScore: energy.energyScore,
                     recoveryScore: energy.recoveryScore,
                     stressScore: stressAlgorithmVersion == StressSnapshot.algorithmVersion ? stressScore : nil,
                     stressMetric: health.pressureMeasurement?.metric)
    }
}

struct BatteryTimelinePoint: Codable, Equatable, Identifiable, Sendable {
    var id: Date { date }
    let date: Date
    let level: Double
    var assessment: BatteryAssessment? = nil
}

final class BatteryTimelineStore {
    static let maximumCount = 4_320
    private let defaults: UserDefaults
    private let calendar: Calendar
    private let key = "health.battery.timeline.v1"

    init(defaults: UserDefaults = .standard, calendar: Calendar = .current) {
        self.defaults = defaults
        self.calendar = calendar
    }

    func load(now: Date = .now) -> [BatteryTimelinePoint] {
        guard let points = defaults.decoded([BatteryTimelinePoint].self, forKey: key) else { return [] }
        return normalized(points, now: now)
    }

    @discardableResult
    func save(_ point: BatteryTimelinePoint, now: Date = .now) -> [BatteryTimelinePoint] {
        merge([point], now: now)
    }

    @discardableResult
    func merge(_ incoming: [BatteryTimelinePoint], now: Date = .now) -> [BatteryTimelinePoint] {
        let points = normalized(load(now: now) + incoming, now: now)
        defaults.setEncoded(points, forKey: key)
        return points
    }

    private func normalized(_ points: [BatteryTimelinePoint], now: Date) -> [BatteryTimelinePoint] {
        guard let start = calendar.date(byAdding: .day, value: -30, to: now) else { return [] }
        var byDate: [Date: BatteryTimelinePoint] = [:]
        for point in points {
            guard point.date >= start, point.date.isPlausible(at: now),
                  point.level.isFinite, (0...100).contains(point.level),
                  point.assessment.map({ $0.isValid && abs($0.level - point.level) < 0.000_001 }) ?? true else { continue }
            byDate[point.date] = point
        }
        return Array(byDate.values.sorted { $0.date < $1.date }.suffix(Self.maximumCount))
    }
}

struct DailyMetrics: Codable, Equatable, Identifiable, Sendable {
    var id: Date { date }
    let date: Date
    let energyScore: Int
    let recoveryScore: Int
    let stressScore: Int?
    var stressMetric: HRVMetric? = nil

    func matchingPressureMetric(_ metric: HRVMetric) -> DailyMetrics {
        DailyMetrics(date: date, energyScore: energyScore, recoveryScore: recoveryScore,
                     stressScore: (stressMetric ?? .sdnn) == metric ? stressScore : nil,
                     stressMetric: stressMetric)
    }
}

struct HourlyStress: Codable, Equatable, Identifiable, Sendable {
    var id: Date { hour }
    let hour: Date
    let score: Int
    var hrvMetric: HRVMetric? = nil
    /// Estimated hour without HRV: heart-rate shift when awake, last reading when asleep.
    var heartRateEstimated: Bool? = nil
}

struct SyncedPressureRecord: Codable, Equatable, Sendable {
    let stress: StressSnapshot
    let measurement: PressureMeasurement
    let hourlyStress: [HourlyStress]
    let algorithmVersion: Int
}

struct HistoryDay: Identifiable {
    var id: Date { date }
    let date: Date
    let metrics: DailyMetrics?

    static func recentWeek(_ records: [DailyMetrics], now: Date = .now, calendar: Calendar = .current) -> [HistoryDay] {
        let today = calendar.startOfDay(for: now)
        return (-6...0).compactMap { offset in
            guard let day = calendar.date(byAdding: .day, value: offset, to: today) else { return nil }
            let record = records.filter { calendar.isDate($0.date, inSameDayAs: day) }.max { $0.date < $1.date }
            return HistoryDay(date: day, metrics: record)
        }
    }
}

final class HealthHistoryStore {
    private let defaults: UserDefaults
    private let calendar: Calendar
    private let key = "health.daily.records.v1"
    private let latestHealthKey = "health.latest.snapshot.v1"
    private let watchPressureKey = "health.watch.pressure.v1"
    private let syncedPressureKey = "health.watch.pressure.observations.v1"

    init(defaults: UserDefaults = .standard, calendar: Calendar = .current) {
        self.defaults = defaults
        self.calendar = calendar
    }

    func load() -> [HealthRecord] {
        guard let records = defaults.decoded([HealthRecord].self, forKey: key) else { return [] }
        return records.sorted { $0.energy.updatedAt < $1.energy.updatedAt }
    }

    func loadLatestHealth() -> HealthSnapshot? {
        defaults.decoded(HealthSnapshot.self, forKey: latestHealthKey)
    }

    func saveLatestHealth(_ health: HealthSnapshot) {
        defaults.setEncoded(health, forKey: latestHealthKey)
    }

    func loadWatchPressure() -> SyncedPressureRecord? {
        defaults.decoded(SyncedPressureRecord.self, forKey: watchPressureKey)
    }

    func saveWatchPressure(_ record: SyncedPressureRecord) {
        defaults.setEncoded(record, forKey: watchPressureKey)
    }

    func loadSyncedPressure(now: Date = .now) -> [PressureMeasurement] {
        guard let values = defaults.decoded([PressureMeasurement].self, forKey: syncedPressureKey) else { return [] }
        return StressAnalyzer.mergedMeasurements([], values, through: now)
    }

    func saveSyncedPressure(_ value: PressureMeasurement, now: Date = .now) -> [PressureMeasurement] {
        let values = Array(StressAnalyzer.mergedMeasurements(loadSyncedPressure(now: now), [value], through: now).suffix(256))
        defaults.setEncoded(values, forKey: syncedPressureKey)
        return values
    }

    @discardableResult
    func save(_ record: HealthRecord, now: Date = .now) -> [HealthRecord] {
        var records = load()
        guard record.health.isUsable(at: now) else { return records }
        if let index = records.firstIndex(where: { calendar.isDate($0.energy.updatedAt, inSameDayAs: record.energy.updatedAt) }) {
            records[index] = record
        } else {
            records.append(record)
        }
        records.sort { $0.energy.updatedAt < $1.energy.updatedAt }
        records = Array(records.suffix(30))
        defaults.setEncoded(records, forKey: key)
        return records
    }
}
