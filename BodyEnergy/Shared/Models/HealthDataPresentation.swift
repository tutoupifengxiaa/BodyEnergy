import Foundation

enum AppDateTime {
    static func timestamp(_ date: Date) -> String { string(date, format: "yyyy-MM-dd HH:mm:ss") }
    static func day(_ date: Date) -> String { string(date, format: "yyyy-MM-dd") }
    static func time(_ date: Date) -> String { string(date, format: "HH:mm:ss") }

    private static func string(_ date: Date, format: String) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.timeZone = .current
        formatter.dateFormat = format
        return formatter.string(from: date)
    }
}

enum HealthInsightMetric: String, Identifiable {
    case sleep, hrv, restingHeartRate, heartRate, activeEnergy, pressure, recovery

    var id: String { rawValue }
}

struct PressureDataStatus {
    let title: String
    let detail: String

    init(health: HealthSnapshot, pressure: StressSnapshot?, now: Date = .now) {
        if let pressure {
            if pressure.validUntil < now {
                title = "上次压力估算"
                detail = "这是上次的结果，等待新记录更新。"
            } else if now.timeIntervalSince(pressure.updatedAt) > BodyBatteryScorer.pressureSupportSeconds {
                title = "最近一次压力估算"
                detail = "采样于 \(AppDateTime.timestamp(pressure.updatedAt))，距今 \(Int(max(0, now.timeIntervalSince(pressure.updatedAt)) / 60)) 分钟。"
            } else {
                title = pressure.levelTitle
                if let baseline = health.pressureMeasurement?.baseline, baseline.isProvisional {
                    detail = "初步估算 · 已记录 \(baseline.dayCount) / \(HRVBaseline.personalDays) 天"
                } else {
                    detail = "身体压力估算 · \(pressure.basis)"
                }
            }
            return
        }

        let days = health.pressureMeasurement?.baseline.dayCount ?? health.hrvBaselineDayCount
        if let days, (0..<7).contains(days) {
            title = "正在了解你的平时水平"
            detail = "已记录 \(days) / 7 天，需要相近时间、同为清醒或睡眠时的记录。"
        } else if let measurement = health.pressureMeasurement,
                  StressAnalyzer().isValid(measurement: measurement),
                  measurement.sampledAt.addingTimeInterval(StressAnalyzer.pressureSampleMaxAge) < now {
            title = "等待新的压力采样"
            detail = "上次记录已过期，有新数据后会更新。"
        } else if health.isUsable(.hrv, at: now) {
            title = "压力数据还不够"
            detail = "已读取 SDNN，还需要近期记录和至少 7 天的个人参考数据。"
        } else if !health.missingMetrics.contains(.hrv), health.heartRateVariabilityMS.isFinite,
                  health.heartRateVariabilityMS > 0, let date = health.sampleDates[.hrv],
                  date.addingTimeInterval(HealthMetric.hrv.maxAge) < now {
            title = "HRV 记录已过期"
            detail = "等待新的 HRV 记录。"
        } else if health.pressureMeasurement != nil {
            title = "压力数据还不够"
            detail = "记录还不够，暂时无法计算压力。"
        } else {
            title = "尚无可用 HRV 记录"
            detail = "请佩戴手表，并在 Apple 健康中确认有 HRV 记录。"
        }
    }
}

struct HealthMetricExplanation {
    let metric: HealthInsightMetric
    private let health: HealthSnapshot
    private let pressure: StressSnapshot?
    private let recoveryScore: Int?
    private let recoveryUpdatedAt: Date?
    private let recoveryIsStale: Bool?
    private let now: Date
    private var displayedRecovery: Int? {
        health.scoringVersion == BodyBatteryScorer.algorithmVersion ? health.morningRecovery?.score : recoveryScore
    }

    init(metric: HealthInsightMetric, health: HealthSnapshot, pressure: StressSnapshot?,
         recoveryScore: Int?, recoveryUpdatedAt: Date? = nil, recoveryIsStale: Bool? = nil,
         now: Date = .now) {
        self.metric = metric
        self.health = health
        self.pressure = pressure
        self.recoveryScore = recoveryScore
        self.recoveryUpdatedAt = recoveryUpdatedAt
        self.recoveryIsStale = recoveryIsStale
        self.now = now
    }

    var title: String {
        switch metric {
        case .sleep: return "睡眠"
        case .hrv: return "HRV · SDNN"
        case .restingHeartRate: return "静息心率"
        case .heartRate: return "最近心率"
        case .activeEnergy: return "活动消耗"
        case .pressure: return "身体压力估算"
        case .recovery: return "晨间恢复"
        }
    }

    var unit: String {
        switch metric {
        case .sleep: return "小时"
        case .hrv: return "ms"
        case .restingHeartRate, .heartRate: return "bpm"
        case .activeEnergy: return "千卡"
        case .pressure, .recovery: return "/ 100"
        }
    }

    var value: String {
        guard hasValue else { return "—" }
        switch metric {
        case .sleep: return String(format: "%.1f", health.sleepHours)
        case .hrv: return "\(Int(health.heartRateVariabilityMS.rounded()))"
        case .restingHeartRate: return "\(Int(health.restingHeartRateBPM.rounded()))"
        case .heartRate: return "\(Int(health.heartRateBPM.rounded()))"
        case .activeEnergy: return "\(Int(health.activeEnergyKcal.rounded()))"
        case .pressure: return pressure.map { "\($0.score)" } ?? "—"
        case .recovery: return displayedRecovery.map { "\($0)" } ?? "—"
        }
    }

    var sampledAt: Date? {
        guard hasValue else { return nil }
        switch metric {
        case .pressure: return pressure?.updatedAt
        case .recovery: return health.morningRecovery?.sleepEnd ?? recoveryUpdatedAt
        default: return healthMetric.flatMap { health.sampleDates[$0] }
        }
    }

    var isStale: Bool {
        switch metric {
        case .pressure: return pressure.map { $0.validUntil < now } ?? true
        case .recovery:
            if health.scoringVersion == BodyBatteryScorer.algorithmVersion { return health.morningRecovery?.isValid(at: now) != true }
            return recoveryIsStale ?? !health.isUsable(at: now)
        default: return healthMetric.map { !health.isUsable($0, at: now) } ?? true
        }
    }

    var statusTitle: String {
        if metric == .pressure { return PressureDataStatus(health: health, pressure: pressure, now: now).title }
        guard hasValue else { return "暂无数据" }
        if let sampledAt, sampledAt > now.addingTimeInterval(300) { return "采样时间待核对" }
        if isStale { return metric == .recovery ? "上次有效评分" : "上次记录" }
        return "有效记录"
    }

    var comparison: String? {
        switch metric {
        case .sleep:
            guard let history = health.sleepHistory else { return nil }
            let debt = history.debtHours.map { "睡眠债约 \(String(format: "%.1f", $0)) 小时" } ?? "睡眠债记录积累中"
            let regularity = history.regularityScore.map { "作息规律 \($0)/100" } ?? "作息规律记录积累中"
            return "近 \(history.windowDays) 天已记录 \(history.recordedDays) 天 · \(debt) · \(regularity)。截至 \(AppDateTime.timestamp(history.asOf))。"
        case .hrv:
            guard hasValue, let baseline = health.hrvBaselineMS,
                  EnergyConfig.default.hrvValidRange.contains(baseline) else { return nil }
            return baselineComparison(value: health.heartRateVariabilityMS, baseline: baseline, unit: "ms", name: "SDNN")
        case .restingHeartRate:
            guard hasValue, let baseline = health.restingHeartRateBaselineBPM,
                  EnergyConfig.default.restingHeartRateValidRange.contains(baseline) else { return nil }
            return baselineComparison(value: health.restingHeartRateBPM, baseline: baseline, unit: "bpm", name: "静息心率")
        case .pressure:
            guard let measurement = matchingPressureMeasurement else { return nil }
            return baselineComparison(value: measurement.hrvMS, baseline: measurement.baseline.medianMS,
                                      unit: "ms", name: measurement.metric.title)
                + (measurement.baseline.isProvisional
                    ? " · 初步估算，已记录 \(measurement.baseline.dayCount) / \(HRVBaseline.personalDays) 天"
                    : " · \(measurement.baseline.dayCount) 个可比有效日期")
        case .recovery:
            guard let morning = health.morningRecovery else { return nil }
            return "主睡眠 \(String(format: "%.1f", morning.sleepHours)) 小时 · 睡眠内 SDNN \(Int(morning.hrvMS.rounded())) ms · 心率 \(Int(morning.sleepingHeartRateBPM.rounded())) bpm。"
                + (morning.baselineNightCount > 0 ? "已参考 \(morning.baselineNightCount) 天的睡眠记录。" : "个人睡眠记录还不够，暂用默认参考值。")
                + (morning.quality.map { "\($0.title)；HRV 时段覆盖 \(Int(($0.hrvCoverage * 100).rounded()))%，心率时段覆盖 \(Int(($0.heartRateCoverage * 100).rounded()))%。个人参考记录：\(min(morning.baselineNightCount, EnergyConfig.default.recoveryBaselineNights))/\(EnergyConfig.default.recoveryBaselineNights) 天。" } ?? "")
                + (morning.sleepHistory.map { "睡眠历史修正 −\(String(format: "%.1f", $0.recoveryPenalty)) 分。" } ?? "")
        default: return nil
        }
    }

    var explanation: String {
        switch metric {
        case .sleep: return "最近一次主睡眠与随后小睡的时长。睡眠债和作息规律按近 7 天记录计算，缺测日不计入。"
        case .hrv: return "Apple 健康记录的 SDNN，反映心跳间隔的变化。压力也可能使用 RMSSD，两者分别和自己的平时水平比较。"
        case .restingHeartRate: return "来自 Apple 健康的静息心率。"
        case .heartRate: return "最近一次心率记录。压力只参考与 HRV 同期的静息心率，运动时的心率不计入。"
        case .activeEnergy: return "当天累计活动能量，不含静息消耗。"
        case .pressure:
            let status = PressureDataStatus(health: health, pressure: pressure, now: now)
            return "对比 HRV 与平时水平，并参考同期静息心率。当前：\(pressure?.basis ?? "等待有效采样")。" + (pressure == nil ? "\n\n\(status.detail)" : "")
        case .recovery:
            if let reason = health.recoveryUnavailableReason { return reason }
            return "主要睡眠结束 90 分钟后更新。由睡眠时长、睡眠中的 SDNN 与心率，加上近期睡眠债、作息和夜间清醒记录得出。"
        }
    }

    var influence: String {
        switch metric {
        case .sleep: return "睡眠影响晨间恢复和电量补充。睡眠债和作息不规律会降低晨间恢复，补觉可抵扣部分睡眠债。深睡和 REM 计入总睡眠，不单独加减电量。"
        case .hrv: return "恢复使用主要睡眠中的 SDNN，白天的新读数不改变它。压力则对比当前 HRV 与历史记录，并影响电量。"
        case .restingHeartRate: return "用于修正日间压力。晨间恢复使用睡眠中的心率。"
        case .heartRate: return "训练负荷按运动期间的心率强度和时长累计。没有同期静息心率时，不修正压力。"
        case .activeEnergy: return "醒来后的活动消耗会降低电量，跨午夜继续累计。运动负荷另按运动时的心率和时长计算。"
        case .pressure: return "压力较高时电量消耗更快，压力较低且静坐时可小幅回升。没有压力记录的时段不计算。"
        case .recovery: return "晨间恢复决定当天电量起点，之后电量随活动、小睡、清醒时间和压力变化。运动建议另参考近期训练负荷和力量训练间隔。"
        }
    }

    var sourceTitle: String? {
        guard hasValue else { return nil }
        switch metric {
        case .hrv: return "Apple 健康 · SDNN"
        case .pressure:
            switch pressure?.hrvMetric {
            case .rmssd: return "Apple 健康心跳间期 · RMSSD 估算"
            case .sdnn: return "Apple 健康 · SDNN 估算"
            case nil: return "健康数据压力估算"
            }
        case .recovery: return "健康数据综合估算"
        default: return "Apple 健康"
        }
    }

    private var healthMetric: HealthMetric? {
        switch metric {
        case .sleep: return .sleep
        case .hrv: return .hrv
        case .restingHeartRate: return .restingHeartRate
        case .heartRate: return .heartRate
        case .activeEnergy: return .activeEnergy
        case .pressure, .recovery: return nil
        }
    }

    private var hasValue: Bool {
        if metric == .pressure { return pressure.map { (0...100).contains($0.score) } ?? false }
        if metric == .recovery { return displayedRecovery.map { (0...100).contains($0) } ?? false }
        guard let healthMetric, !health.missingMetrics.contains(healthMetric) else { return false }
        switch healthMetric {
        case .hrv: return EnergyConfig.default.hrvValidRange.contains(health.heartRateVariabilityMS)
        case .restingHeartRate: return EnergyConfig.default.restingHeartRateValidRange.contains(health.restingHeartRateBPM)
        case .heartRate: return EnergyConfig.default.heartRateValidRange.contains(health.heartRateBPM)
        case .sleep: return health.sleepHours > 0 && EnergyConfig.default.sleepValidRange.contains(health.sleepHours)
        case .activeEnergy: return EnergyConfig.default.activeEnergyValidRange.contains(health.activeEnergyKcal)
        }
    }

    private var matchingPressureMeasurement: PressureMeasurement? {
        guard let pressure, let measurement = health.pressureMeasurement,
              measurement.metric == (pressure.hrvMetric ?? .sdnn), measurement.sampledAt == pressure.updatedAt,
              StressAnalyzer().isValid(measurement: measurement) else { return nil }
        return measurement
    }

    private func baselineComparison(value: Double, baseline: Double, unit: String, name: String) -> String {
        let change = Int(((value / baseline - 1) * 100).rounded())
        let direction = change == 0 ? "接近平时水平" : "\(change > 0 ? "高于" : "低于")平时水平 \(abs(change))%"
        return "\(name) 个人参考值 \(Int(baseline.rounded())) \(unit) · \(direction)"
    }
}
