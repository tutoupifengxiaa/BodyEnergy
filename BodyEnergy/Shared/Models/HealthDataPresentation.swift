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
                detail = "采样于 \(AppDateTime.timestamp(pressure.updatedAt))，距今 \(Int(max(0, now.timeIntervalSince(pressure.updatedAt)) / 60)) 分钟；不是实时读数。"
            } else {
                title = pressure.levelTitle
                detail = "身体压力估算 · \(pressure.basis)"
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
            detail = "原始 HRV 仍可查看，压力估算等待新的有效记录。"
        } else if health.pressureMeasurement != nil {
            title = "压力数据还不够"
            detail = "近期记录或个人参考数据还不够，暂时无法估算压力。"
        } else {
            title = "尚无可用 HRV 记录"
            detail = "佩戴手表并在 Apple 健康中确认 HRV 记录；没有记录不代表未授权。"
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
                + " · \(measurement.baseline.dayCount) 个可比有效日期"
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
        case .sleep: return "最近一次主睡眠与随后小睡的有效时长，重叠记录合并计算。睡眠债和作息规律按主睡眠结束时的近 7 天记录估算，缺测日不当作零睡眠。"
        case .hrv: return "SDNN 反映每次心跳间隔的变化，这里显示 Apple 健康记录的数值。压力评分也可能使用 RMSSD，两者需要分别和自己的平时水平比较。"
        case .restingHeartRate: return "来自 Apple 健康的静息心率，可以和自己近期的记录比较。"
        case .heartRate: return "这是最近一次心率记录，不是实时心率。压力评分只参考与 HRV 对应的静息心率，不会把运动时的心率直接当作压力。"
        case .activeEnergy: return "当天累计活动能量，不含静息消耗。它反映活动量，单凭热量不能判断某次运动的强度。"
        case .pressure:
            let status = PressureDataStatus(health: health, pressure: pressure, now: now)
            return "根据 HRV 与平时水平的差异估算，也会参考对应的静息心率。当前使用：\(pressure?.basis ?? "等待有效采样")。这个分数不代表你的心情。" + (pressure == nil ? "\n\n\(status.detail)" : "")
        case .recovery:
            if let reason = health.recoveryUnavailableReason { return reason }
            return "本次主要睡眠结束 90 分钟后更新。睡眠子项按实际时长占目标的比例计算，达到目标后不再额外加分；它不是身体恢复完成的百分比。睡眠中的 SDNN 和心率按不同时段汇总，再结合近期欠睡、作息和夜间清醒记录。采样覆盖表示记录的时间分布，不是连续测量时长。"
        }
    }

    var influence: String {
        switch metric {
        case .sleep: return "睡眠参与恢复评分和电量补充。累积睡眠不足与作息波动可适度降低晨间恢复；补觉按有限比例抵扣已有睡眠债。缺测日不额外扣分，稳定的白天睡眠同样视为规律。深睡和 REM 已计入总睡眠，并单独展示睡眠结构。腕表分期是估算，当前不额外按深睡或 REM 占比加减电量。"
        case .hrv: return "恢复评分使用主要睡眠中的 SDNN，白天的新读数不会改变这次恢复分。压力评分会将当前 HRV 与同类历史记录比较，再影响电量变化。"
        case .restingHeartRate: return "有可比数据时修正日间压力估算。晨间恢复另外使用主睡眠内的心率汇总及其夜间基线。"
        case .heartRate: return "训练负荷按运动记录内的心率强度与持续时间累计；不使用一次最近心率替代整场训练。没有同期静息样本时，不用最近心率修正压力。"
        case .activeEnergy: return "醒来后的活动消耗会降低估算电量，跨过午夜也会继续计算。热量换算分数是产品规则，尚未验证能准确表示疲劳；运动负荷另外根据运动时的心率和时长计算。"
        case .pressure: return "近期压力较高时，电量消耗会增加；压力较低且静坐休息时，电量可能小幅回升。没有压力记录的时段不作推算。"
        case .recovery: return "晨间恢复提供睡眠与生理恢复线索，并建立当天电量起点；日常电量随活动、小睡、清醒时间与有效压力记录变化。运动安排另外参考近期训练负荷、力量训练间隔和你记录的用力程度。两者都需要结合困倦、疲惫和肌肉酸痛等实际感受。"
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
