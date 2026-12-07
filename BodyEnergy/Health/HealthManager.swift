import Foundation
import HealthKit
import OSLog

protocol HealthManaging {
    func useSleepGoal(_ hours: Double)
    func useSyncedPressureMeasurements(_ measurements: [PressureMeasurement])
    func requestAuthorization() async throws
    func fetchLatestSnapshot(now: Date) async throws -> HealthSnapshot
    func fetchTodayHourlyStress(now: Date) async throws -> [HourlyStress]
    func observeChanges(_ onChange: @escaping @MainActor () async -> Void)
    func enableBackgroundUpdates()
}

extension HealthManaging {
    func useSleepGoal(_ hours: Double) {}
    func useSyncedPressureMeasurements(_ measurements: [PressureMeasurement]) {}
}

enum HealthManagerError: LocalizedError {
    case healthDataUnavailable
    case missingType(String)
    case noData(String)

    var errorDescription: String? {
        switch self {
        case .healthDataUnavailable:
            return "当前设备无法使用健康数据。"
        case .missingType(let identifier):
            return "HealthKit 数据类型不可用：\(identifier)。"
        case .noData(let metric):
            return "暂未读取到\(metric)的 HealthKit 数据。"
        }
    }
}

final class HealthManager: HealthManaging {
    private let healthStore: HKHealthStore
    private let calendar: Calendar
    private var observers: [HKObserverQuery] = []
    private var cachedPressureContext: (date: Date, measurements: [PressureMeasurement], allMeasurements: [PressureMeasurement],
        sdnnMeasurement: PressureMeasurement?,
        heartRates: [HourlyHeartRate])?
    private struct HeartbeatCacheKey: Hashable {
        let identifier: UUID
        let start: Date
        let end: Date
        let count: Int
        let source: String
    }
    private struct HeartbeatCacheEntry {
        let result: RMSSDResult?
    }
    private var heartbeatCache: [HeartbeatCacheKey: HeartbeatCacheEntry] = [:]
    private var pressureReference: PressureMeasurement?
    private var scoringHistory: ScoringHistory?
    private var syncedPressureMeasurements: [PressureMeasurement] = []
    private var scoringConfig = EnergyConfig.default
    private let logger = Logger(subsystem: "com.tutoupifengxiaa.BodyEnergy", category: "HealthUpdates")

    init(healthStore: HKHealthStore = HKHealthStore(), calendar: Calendar = .current) {
        self.healthStore = healthStore
        self.calendar = calendar
    }

    func usePressureReference(_ reference: PressureMeasurement?) {
        guard pressureReference != reference else { return }
        pressureReference = reference
        cachedPressureContext = nil
    }

    func useSyncedPressureMeasurements(_ measurements: [PressureMeasurement]) {
        syncedPressureMeasurements = measurements
    }

    func useScoringHistory(_ history: ScoringHistory?) {
        scoringHistory = history
    }

    func useSleepGoal(_ hours: Double) {
        scoringConfig.baselines.targetSleepHours = (hours.isFinite ? hours : 8).clamped(to: 7...9)
    }

    func requestAuthorization() async throws {
        guard HKHealthStore.isHealthDataAvailable() else {
            throw HealthManagerError.healthDataUnavailable
        }

        let types = try requiredReadTypes()

        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            healthStore.requestAuthorization(toShare: nil, read: types) { _, error in
                if let error {
                    continuation.resume(throwing: error)
                } else {
                    continuation.resume()
                }
            }
        }
        enableBackgroundUpdates()
    }

    func observeChanges(_ onChange: @escaping @MainActor () async -> Void) {
        guard observers.isEmpty, HKHealthStore.isHealthDataAvailable(),
              let types = try? requiredReadTypes() else { return }
        for case let type as HKSampleType in types {
            let query = HKObserverQuery(sampleType: type, predicate: nil) { _, completion, error in
                guard error == nil else { completion(); return }
                Task { @MainActor in
                    await onChange()
                    completion()
                }
            }
            observers.append(query)
            healthStore.execute(query)
        }
    }

    func enableBackgroundUpdates() {
        guard HKHealthStore.isHealthDataAvailable(), let types = try? requiredReadTypes() else { return }
        for case let type as HKSampleType in types {
            healthStore.enableBackgroundDelivery(for: type, frequency: .immediate) { [logger] success, error in
                // Keep only registration status, never health measurements, for device verification.
                UserDefaults.standard.set(success, forKey: "health.background.enabled." + type.identifier)
                if let error {
                    logger.error("Background delivery registration failed: code \((error as NSError).code)")
                }
            }
        }
    }

    /// Non-core reads may fail without blocking scores; keep only the error code, never health values.
    private func loggedOptional<T>(_ label: String, _ operation: () async throws -> T) async -> T? {
        do { return try await operation() } catch {
            logger.error("\(label) read failed: code \((error as NSError).code)")
            return nil
        }
    }

    func fetchLatestSnapshot(now: Date = .now) async throws -> HealthSnapshot {
        async let heartRate = reading(.heartRate, identifier: .heartRate,
            unit: HKUnit.count().unitDivided(by: .minute()), now: now)
        async let hrv = reading(.hrv, identifier: .heartRateVariabilitySDNN, unit: .secondUnit(with: .milli), now: now)
        async let resting = reading(.restingHeartRate, identifier: .restingHeartRate, unit: HKUnit.count().unitDivided(by: .minute()), now: now)
        async let sleep = sleepReading(now: now)
        async let energy = energyReading(now: now)
        async let fitness = fitnessContext(now: now)
        async let physiology = loggedOptional("Physiology history") { try await physiologyReadings(now: now) }
        let readings = await [heartRate, hrv, resting, sleep, energy]
        if let error = readings.compactMap(\.error).first { throw error }
        var snapshot = HealthSnapshot.empty
        let localPressure = await loggedOptional("Pressure samples") { try await self.pressureMeasurements(now: now) }
        let pressureMeasurements = StressAnalyzer.mergedMeasurements(localPressure ?? [], syncedPressureMeasurements, through: now)
        snapshot.pressureContextPrepared = true
        snapshot.pressureMeasurement = pressureMeasurements.last
        // Body energy continues to use SDNN even when pressure uses RMSSD.
        let sdnnMeasurement = cachedPressureContext?.date == now ? cachedPressureContext?.sdnnMeasurement : nil
        snapshot.hrvBaselineMS = sdnnMeasurement?.baseline.medianMS
        snapshot.hrvBaselineLogSpread = sdnnMeasurement?.baseline.logSpread
        snapshot.hrvBaselineDayCount = sdnnMeasurement?.baseline.dayCount
        snapshot.hrvTrend = snapshot.pressureMeasurement?.trend
        if let restingDate = readings.first(where: { $0.metric == .restingHeartRate })?.date {
            snapshot.restingHeartRateBaselineBPM = await loggedOptional("Resting HR baseline") {
                try await personalRestingHeartRateBaseline(asOf: min(restingDate, now))
            } ?? nil
        }
        for reading in readings {
            guard let value = reading.value, let date = reading.date else { continue }
            snapshot.missingMetrics.remove(reading.metric)
            snapshot.sampleDates[reading.metric] = date
            switch reading.metric {
            case .heartRate:
                snapshot.heartRateBPM = value
                snapshot.heartRateIsSedentary = reading.heartRateIsSedentary
            case .hrv: snapshot.heartRateVariabilityMS = value
            case .restingHeartRate: snapshot.restingHeartRateBPM = value
            case .sleep:
                snapshot.sleepHours = value
                snapshot.sleepDetails = reading.sleepDetails
            case .activeEnergy: snapshot.activeEnergyKcal = value
            }
        }
        if let measurement = sdnnMeasurement {
            snapshot.heartRateVariabilityMS = measurement.hrvMS
            snapshot.sampleDates[.hrv] = measurement.sampledAt
            snapshot.missingMetrics.remove(.hrv)
        }
        snapshot.fitnessContext = await fitness
        snapshot.scoringVersion = BodyBatteryScorer.algorithmVersion
        snapshot.scoredAt = now
        if let physiology = await physiology {
            let reference = scoringHistory.flatMap { $0.isUsable(at: now, calendar: calendar) ? $0 : nil }
            let sleep = reference.map { PhysiologyIntervals.union(physiology.sleep + $0.sleep) } ?? physiology.sleep
            snapshot.scoringHistory = reference
            snapshot.morningRecovery = MorningRecoveryScorer(config: scoringConfig).assess(sleep: physiology.sleep,
                hrv: physiology.hrv, heartRates: physiology.hearts, now: now, calendar: calendar,
                awake: physiology.awake, inBed: physiology.inBed, history: reference)
            let main = PhysiologyIntervals.currentMainSleep(sleep, through: now)
            if snapshot.morningRecovery == nil {
                snapshot.recoveryUnavailableReason = main == nil
                    ? "等待本次睡眠记录更新，睡眠结束 90 分钟后再评估恢复。"
                    : "本次睡眠的 HRV 或心率记录不够，或集中在少数时段，暂不显示恢复评分。"
            }
            snapshot.sleepHistory = snapshot.morningRecovery?.sleepHistory
                ?? SleepHistoryScorer(config: scoringConfig).assess(sleep: sleep, now: now, calendar: calendar)
            snapshot.sleepQuality = snapshot.morningRecovery?.sleepQuality
                ?? main.flatMap { SleepQualityScorer().assess(main: $0, awake: physiology.awake, inBed: physiology.inBed) }
            snapshot.nightlyVitals = NightlyVitalsAnalyzer().assess(sleep: physiology.sleep,
                respiratory: physiology.respiratory, wristTemperature: physiology.wristTemperature,
                now: now, calendar: calendar)
            snapshot.sleepPlanning = SleepPlanScorer().context(sleep: sleep, now: now, calendar: calendar)
            let age = snapshot.fitnessContext?.dateOfBirth.flatMap { calendar.date(from: $0) }
                .flatMap { calendar.dateComponents([.year], from: $0, to: now).year }
            if let workouts = physiology.workouts {
                snapshot.trainingLoad = TrainingLoadScorer().assess(heartRates: physiology.hearts,
                    workouts: workouts.map(\.interval), dayStart: calendar.startOfDay(for: now), through: now, age: age)
                snapshot.trainingHistory = TrainingHistoryScorer().assess(heartRates: physiology.hearts,
                    workouts: workouts, now: now, age: age, calendar: calendar)
            }
            snapshot.batteryCalibration = physiology.energy.map {
                BatteryCalibrationScorer().assess(energy: $0, now: now, calendar: calendar, history: reference)
            }
            if let morning = snapshot.morningRecovery,
               let activeEnergy = physiology.energy,
               snapshot.isUsable(.activeEnergy, at: now), snapshot.isUsable(.heartRate, at: now) {
                snapshot.cycleBattery = BodyBatteryScorer().replay(morning: morning, sleep: sleep,
                    activeEnergy: activeEnergy, pressures: pressureMeasurements, through: now,
                    calibration: snapshot.batteryCalibration ?? .reference)
            }
            #if os(iOS)
            if let energy = physiology.energy,
               let sleepStart = calendar.date(byAdding: .day, value: -9, to: calendar.startOfDay(for: now)) {
                snapshot.scoringHistory = ScoringHistory(algorithmVersion: BodyBatteryScorer.algorithmVersion,
                    asOf: now, timeZoneIdentifier: calendar.timeZone.identifier,
                    nights: MorningRecoveryScorer(config: scoringConfig).nightlyHistory(sleep: physiology.sleep,
                        hrv: physiology.hrv, heartRates: physiology.hearts, now: now),
                    sleep: physiology.sleep.filter { $0.end >= sleepStart },
                    activityDays: BatteryCalibrationScorer().dailyHistory(energy: energy, now: now, calendar: calendar),
                    morningRecovery: snapshot.morningRecovery)
            }
            #endif
        } else {
            snapshot.recoveryUnavailableReason = "本次睡眠历史读取未完成，等待健康数据刷新。"
        }
        return snapshot
    }

    private struct PhysiologyReadings {
        var sleep: [DateInterval]
        var awake: [DateInterval]
        var inBed: [DateInterval]
        var hrv: [TimedHealthValue]
        var hearts: [TimedHealthValue]
        var energy: [TimedHealthValue]?
        var workouts: [RecordedWorkout]?
        var respiratory: [NightlyVitalSample]
        var wristTemperature: [NightlyVitalSample]
    }

    private func physiologyReadings(now: Date) async throws -> PhysiologyReadings {
        guard let start = calendar.date(byAdding: .day, value: -32, to: calendar.startOfDay(for: now)),
              let sleepType = HKObjectType.categoryType(forIdentifier: .sleepAnalysis) else {
            throw HealthManagerError.missingType("sleepAnalysis")
        }
        let historical = HKQuery.predicateForSamples(withStart: start, end: now)
        async let sleepSamples = categorySamples(type: sleepType,
            predicate: historical, limit: HKObjectQueryNoLimit)
        async let hrvSamples = quantitySamples(type: try quantityType(.heartRateVariabilitySDNN),
            predicate: historical, limit: HKObjectQueryNoLimit)
        async let heartSamples = quantitySamples(type: try quantityType(.heartRate),
            predicate: historical, limit: HKObjectQueryNoLimit)
        async let energySamples = try? quantitySamples(type: try quantityType(.activeEnergyBurned),
            predicate: historical, limit: HKObjectQueryNoLimit)
        async let workouts = try? workoutObservations(predicate: historical)
        // Optional context only: a denied/unsupported reading never removes core scores.
        async let respiratorySamples = try? quantitySamples(type: try quantityType(.respiratoryRate),
            predicate: historical, limit: HKObjectQueryNoLimit)
        async let temperatureSamples = try? quantitySamples(type: try quantityType(.appleSleepingWristTemperature),
            predicate: historical, limit: HKObjectQueryNoLimit)
        let (sleep, hrv, hearts, energy, workoutPeriods) = try await (sleepSamples, hrvSamples, heartSamples, energySamples, workouts)
        func recorded<Sample: HKSample>(_ samples: [Sample]) -> [Sample] {
            var identifiers = Set<UUID>()
            return preferredSourceSamples(samples.filter {
                ($0.metadata?[HKMetadataKeyWasUserEntered] as? NSNumber)?.boolValue != true
            }).filter { identifiers.insert($0.uuid).inserted && $0.endDate <= now }
        }
        func values(_ samples: [HKQuantitySample], unit: HKUnit) -> [TimedHealthValue] {
            recorded(samples).compactMap { sample in
                let value = sample.quantity.doubleValue(for: unit)
                guard value.isFinite, value >= 0 else { return nil }
                return TimedHealthValue(start: sample.startDate, end: sample.endDate, value: value)
            }
        }
        func nightlyValues(_ samples: [HKQuantitySample]?, unit: HKUnit) -> [NightlyVitalSample] {
            var identifiers = Set<UUID>()
            return (samples ?? []).compactMap { sample in
                guard identifiers.insert(sample.uuid).inserted,
                      (sample.metadata?[HKMetadataKeyWasUserEntered] as? NSNumber)?.boolValue != true,
                      sample.startDate <= sample.endDate, sample.endDate <= now else { return nil }
                let value = sample.quantity.doubleValue(for: unit)
                guard value.isFinite else { return nil }
                // Keep sources/devices separate when building the personal reference.
                let source = [sample.sourceRevision.source.bundleIdentifier,
                              sample.sourceRevision.productType ?? sample.device?.model ?? "",
                              sample.device?.localIdentifier ?? ""].joined(separator: "|")
                return NightlyVitalSample(start: sample.startDate, end: sample.endDate,
                    value: value, sourceIdentifier: source)
            }
        }
        let recordedSleep = recorded(sleep)
        let sleeping = recordedSleep.filter {
            [HKCategoryValueSleepAnalysis.asleepUnspecified.rawValue, HKCategoryValueSleepAnalysis.asleepCore.rawValue,
             HKCategoryValueSleepAnalysis.asleepDeep.rawValue, HKCategoryValueSleepAnalysis.asleepREM.rawValue].contains($0.value)
                && $0.endDate > $0.startDate
        }.map { DateInterval(start: $0.startDate, end: $0.endDate) }
        return PhysiologyReadings(sleep: PhysiologyIntervals.union(sleeping),
            awake: recordedSleep.filter { $0.value == HKCategoryValueSleepAnalysis.awake.rawValue && $0.startDate < $0.endDate }.map { DateInterval(start: $0.startDate, end: $0.endDate) },
            inBed: recordedSleep.filter { $0.value == HKCategoryValueSleepAnalysis.inBed.rawValue && $0.startDate < $0.endDate }.map { DateInterval(start: $0.startDate, end: $0.endDate) },
            hrv: values(hrv, unit: .secondUnit(with: .milli)),
            hearts: values(hearts, unit: HKUnit.count().unitDivided(by: .minute())),
            energy: energy.map { values($0, unit: .kilocalorie()) }, workouts: workoutPeriods,
            respiratory: nightlyValues(await respiratorySamples, unit: HKUnit.count().unitDivided(by: .minute())),
            wristTemperature: nightlyValues(await temperatureSamples, unit: .degreeCelsius()))
    }

    func fetchTodayHourlyStress(now: Date = .now) async throws -> [HourlyStress] {
        _ = try await pressureMeasurements(now: now)
        // RMSSD is too sparse for an hourly chart; the chart always uses SDNN.
        let sdnn = (cachedPressureContext?.allMeasurements ?? []).filter { $0.metric == .sdnn }
        return Self.hourlyStress(from: sdnn, heartRates: cachedPressureContext?.heartRates ?? [],
                                 now: now, calendar: calendar)
    }

    private func pressureMeasurements(now: Date) async throws -> [PressureMeasurement] {
        // AppStore fetches the current card and hourly chart with the same query time.
        if let cachedPressureContext, cachedPressureContext.date == now { return cachedPressureContext.measurements }
        let context = try await loadPressureContext(now: now)
        cachedPressureContext = (now, context.measurements, context.allMeasurements, context.sdnnMeasurement, context.heartRates)
        return context.measurements
    }

    private func loadPressureContext(now: Date) async throws
        -> (measurements: [PressureMeasurement], allMeasurements: [PressureMeasurement],
            sdnnMeasurement: PressureMeasurement?, heartRates: [HourlyHeartRate]) {
        let dayStart = calendar.startOfDay(for: now)
        guard let historyStart = calendar.date(byAdding: .day, value: -60, to: dayStart) else { return ([], [], nil, []) }
        let historyPredicate = HKQuery.predicateForSamples(withStart: historyStart, end: now)
        let recentStart = now.addingTimeInterval(-36 * 3600)
        let recentPredicate = HKQuery.predicateForSamples(withStart: recentStart, end: now)
        async let hrv = quantitySamples(type: try quantityType(.heartRateVariabilitySDNN),
            predicate: historyPredicate, limit: HKObjectQueryNoLimit)
        async let resting = quantitySamples(type: try quantityType(.restingHeartRate),
            predicate: historyPredicate, limit: HKObjectQueryNoLimit)
        async let hearts = quantitySamples(type: try quantityType(.heartRate),
            predicate: recentPredicate, limit: HKObjectQueryNoLimit)
        let activePredicate = NSCompoundPredicate(andPredicateWithSubpredicates: [historyPredicate,
            HKQuery.predicateForObjects(withMetadataKey: HKMetadataKeyHeartRateMotionContext,
                operatorType: .equalTo, value: NSNumber(value: HKHeartRateMotionContext.active.rawValue))])
        async let activeHearts = quantitySamples(type: try quantityType(.heartRate),
            predicate: activePredicate, limit: HKObjectQueryNoLimit)
        async let sleep = contextIntervals(identifier: .sleepAnalysis, predicate: historyPredicate)
        async let mindful = contextIntervals(identifier: .mindfulSession, predicate: historyPredicate)
        async let workouts = workoutIntervals(predicate: historyPredicate)
        async let heartbeat = heartbeatSeriesSamples(predicate: historyPredicate)
        let (hrvSamples, restingSamples, heartSamples, activeSamples, sleepIntervals, mindfulIntervals, workoutIntervals, heartbeatSamples) =
            try await (hrv, resting, hearts, activeHearts, sleep, mindful, workouts, heartbeat)
        let exclusions = mindfulIntervals + workoutIntervals.map {
            // Avoid interpreting immediate post-workout recovery as sedentary stress.
            DateInterval(start: $0.start, end: $0.end.addingTimeInterval(30 * 60))
        }
        let eligible = hrvSamples.filter { sample in
            let value = sample.quantity.doubleValue(for: .secondUnit(with: .milli))
            return StressAnalyzer().validHRV(value)
                && isEligiblePressureSample(sample, activeSamples: activeSamples, exclusions: exclusions)
        }
        let sdnnSamples = preferredSourceSamples(eligible).map {
            PressureSample(sample: $0, value: $0.quantity.doubleValue(for: .secondUnit(with: .milli)), rmssd: nil)
        }
        let sdnnMeasurements = calibratedMeasurements(from: sdnnSamples, metric: .sdnn, recentStart: recentStart,
            now: now, restingSamples: restingSamples, heartSamples: heartSamples, sleepIntervals: sleepIntervals)
        let eligibleSeries = heartbeatSamples.filter {
            $0.endDate > $0.startDate && $0.count >= RMSSDParser.minimumDifferenceCount + 2
                && isEligiblePressureSample($0, activeSamples: activeSamples, exclusions: exclusions)
        }
        let selectedSeries = preferredSourceSamples(eligibleSeries)
        let rmssdSamples = await rmssdPressureSamples(from: selectedSeries, allSeries: heartbeatSamples)
        let rmssdMeasurements = calibratedMeasurements(from: rmssdSamples, metric: .rmssd, recentStart: recentStart,
            now: now, restingSamples: restingSamples, heartSamples: heartSamples, sleepIntervals: sleepIntervals)
        // One metric supplies both the current card and all hourly values in a refresh.
        // Without a fresh RMSSD sample and its own baseline, retain the SDNN result.
        let latestRMSSD = rmssdMeasurements.max { $0.sampledAt < $1.sampledAt }
        let useRMSSD = latestRMSSD.map {
            $0.sampledAt <= now && $0.sampledAt.addingTimeInterval(StressAnalyzer.pressureSampleMaxAge) >= now
        } ?? false
        let measurements = useRMSSD ? rmssdMeasurements : sdnnMeasurements
        let source = measurements.last?.sourceIdentifier
        let heartUnit = HKUnit.count().unitDivided(by: .minute())
        let hourlyHearts = heartSamples.compactMap { sample -> HourlyHeartRate? in
            let sleeping = sleepIntervals.contains { $0.start <= sample.endDate && $0.end >= sample.endDate }
            let context = (sample.metadata?[HKMetadataKeyHeartRateMotionContext] as? NSNumber)?.intValue
            // Most sleep readings carry no "sedentary" context; during sleep only
            // readings marked active are excluded. Awake hours still need sedentary.
            let restful = sleeping ? context != HKHeartRateMotionContext.active.rawValue
                : context == HKHeartRateMotionContext.sedentary.rawValue
            guard restful, sample.sourceRevision.source.bundleIdentifier == source,
                  (sample.metadata?[HKMetadataKeyWasUserEntered] as? NSNumber)?.boolValue != true,
                  !exclusions.contains(where: { $0.start <= sample.endDate && $0.end >= sample.startDate }) else { return nil }
            return HourlyHeartRate(date: sample.endDate, bpm: sample.quantity.doubleValue(for: heartUnit), isSleeping: sleeping)
        }
        return (measurements, sdnnMeasurements + rmssdMeasurements,
                sdnnMeasurements.max { $0.sampledAt < $1.sampledAt }, hourlyHearts)
    }

    private struct PressureSample {
        let sample: HKSample
        let value: Double
        let rmssd: RMSSDResult?

        var sampledAt: Date {
            rmssd.map { sample.startDate.addingTimeInterval($0.endOffsetSeconds) } ?? sample.endDate
        }
        var windowStart: Date {
            rmssd.map { sampledAt.addingTimeInterval(-$0.effectiveDurationSeconds) } ?? sample.startDate
        }
    }

    private func preferredSourceSamples<Sample: HKSample>(_ samples: [Sample]) -> [Sample] {
        // Samples arrive newest first. Keep one origin for current values and baseline.
        let watch = samples.filter { $0.sourceRevision.productType?.hasPrefix("Watch") == true }
        guard let source = (watch.isEmpty ? samples : watch).first?.sourceRevision.source.bundleIdentifier else { return [] }
        return samples.filter { $0.sourceRevision.source.bundleIdentifier == source }
    }

    private func isEligiblePressureSample(_ sample: HKSample, activeSamples: [HKQuantitySample],
                                         exclusions: [DateInterval]) -> Bool {
        let userEntered = (sample.metadata?[HKMetadataKeyWasUserEntered] as? NSNumber)?.boolValue == true
        let active = (sample.metadata?[HKMetadataKeyHeartRateMotionContext] as? NSNumber)?.intValue == HKHeartRateMotionContext.active.rawValue
            || activeSamples.contains {
                $0.sourceRevision.source.bundleIdentifier == sample.sourceRevision.source.bundleIdentifier
                    && $0.startDate <= sample.endDate && $0.endDate >= sample.startDate
            }
        return !userEntered && !active
            && !exclusions.contains { $0.start <= sample.endDate && $0.end >= sample.startDate }
    }

    private func calibratedMeasurements(from samples: [PressureSample], metric: HRVMetric,
                                        recentStart: Date, now: Date, restingSamples: [HKQuantitySample],
                                        heartSamples: [HKQuantitySample], sleepIntervals: [DateInterval]) -> [PressureMeasurement] {
        guard let source = samples.first?.sample.sourceRevision.source.bundleIdentifier else { return [] }
        let heartUnit = HKUnit.count().unitDivided(by: .minute())
        let sourceResting = restingSamples.filter {
            $0.sourceRevision.source.bundleIdentifier == source
                && ($0.metadata?[HKMetadataKeyWasUserEntered] as? NSNumber)?.boolValue != true
        }
        let restingHistory = sourceResting.map { (date: $0.endDate, value: $0.quantity.doubleValue(for: heartUnit)) }
        return samples.filter { $0.sampledAt >= recentStart && $0.sampledAt <= now }.compactMap { observation -> PressureMeasurement? in
            let sampledAt = observation.sampledAt
            let sleeping = sleepIntervals.contains { $0.start <= sampledAt && $0.end >= sampledAt }
            let history = samples.filter {
                guard let duration = observation.rmssd?.effectiveDurationSeconds,
                      let historicalDuration = $0.rmssd?.effectiveDurationSeconds else { return true }
                return abs(duration - historicalDuration) <= 15
            }.map { historical in
                (date: historical.sampledAt, value: historical.value,
                 isSleeping: sleepIntervals.contains { $0.start <= historical.sampledAt && $0.end >= historical.sampledAt })
            }
            let referenceBaseline = Self.referenceHRVCalibration(pressureReference, asOf: sampledAt,
                metric: metric, sourceIdentifier: source, isSleeping: sleeping,
                duration: observation.rmssd?.effectiveDurationSeconds, calendar: calendar)
            // Prefer whichever reference has more comparable days (the phone's can be longer).
            guard let baseline = [Self.personalHRVCalibration(from: history, asOf: sampledAt,
                isSleeping: sleeping, calendar: calendar, metric: metric), referenceBaseline]
                .compactMap({ $0 }).max(by: { $0.dayCount < $1.dayCount }) else { return nil }
            let pairedHearts = heartSamples.filter {
                $0.sourceRevision.source.bundleIdentifier == source
                    && $0.endDate >= observation.windowStart.addingTimeInterval(-5 * 60) && $0.endDate <= sampledAt
                    && ($0.metadata?[HKMetadataKeyHeartRateMotionContext] as? NSNumber)?.intValue == HKHeartRateMotionContext.sedentary.rawValue
                    && ($0.metadata?[HKMetadataKeyWasUserEntered] as? NSNumber)?.boolValue != true
            }.map { $0.quantity.doubleValue(for: heartUnit) }
                .filter { $0.isFinite && EnergyConfig.default.heartRateValidRange.contains($0) }
            let resting = restingHistory.first {
                $0.date <= sampledAt && $0.date.addingTimeInterval(HealthMetric.restingHeartRate.maxAge) >= sampledAt
                    && $0.value.isFinite && EnergyConfig.default.restingHeartRateValidRange.contains($0.value)
            }?.value
            return PressureMeasurement(hrvMS: observation.value,
                baseline: baseline, sampledAt: sampledAt, heartRateBPM: Self.median(pairedHearts),
                restingHeartRateBPM: resting, restingHeartRateBaselineBPM: Self.personalRestingHeartRateBaseline(
                    from: restingHistory, asOf: sampledAt, calendar: calendar)
                    ?? (referenceBaseline == nil ? nil : pressureReference?.restingHeartRateBaselineBPM), isSleeping: sleeping,
                trend: Self.personalHRVTrend(from: history, asOf: sampledAt,
                                            isSleeping: sleeping, calendar: calendar, metric: metric),
                hrvMetric: metric, sourceIdentifier: source,
                effectiveDurationSeconds: observation.rmssd?.effectiveDurationSeconds,
                differenceCount: observation.rmssd?.differenceCount,
                rmssdQuality: observation.rmssd?.quality)
        }
    }

    private func heartbeatSeriesSamples(predicate: NSPredicate) async -> [HKHeartbeatSeriesSample] {
        do {
            return try await withCheckedThrowingContinuation { continuation in
                let query = HKSampleQuery(sampleType: HKSeriesType.heartbeat(), predicate: predicate,
                    limit: HKObjectQueryNoLimit,
                    sortDescriptors: [NSSortDescriptor(key: HKSampleSortIdentifierEndDate, ascending: false)]) { _, samples, error in
                    if let error { continuation.resume(throwing: error); return }
                    continuation.resume(returning: (samples as? [HKHeartbeatSeriesSample]) ?? [])
                }
                healthStore.execute(query)
            }
        } catch {
            // Heartbeat access is optional; it must not interrupt SDNN pressure or energy.
            logger.error("Heartbeat sample query failed: code \((error as NSError).code)")
            return []
        }
    }

    private func heartbeatCacheKey(for sample: HKHeartbeatSeriesSample) -> HeartbeatCacheKey {
        HeartbeatCacheKey(identifier: sample.uuid, start: sample.startDate, end: sample.endDate,
                          count: sample.count, source: sample.sourceRevision.source.bundleIdentifier)
    }

    private func rmssdPressureSamples(from samples: [HKHeartbeatSeriesSample],
                                      allSeries: [HKHeartbeatSeriesSample]) async -> [PressureSample] {
        // UUID identifies the immutable HealthKit sample; dates/count also invalidate
        // an unfinished series. Re-query sample headers, reuse the expensive beat results.
        let retained = Set(allSeries.map { heartbeatCacheKey(for: $0) })
        heartbeatCache = heartbeatCache.filter { retained.contains($0.key) }
        let missing = samples.filter { heartbeatCache[heartbeatCacheKey(for: $0)] == nil }
        for beginning in stride(from: 0, to: missing.count, by: 8) {
            let batch = Array(missing[beginning..<min(beginning + 8, missing.count)])
            let results = await withTaskGroup(of: (HeartbeatCacheKey, HeartbeatCacheEntry?).self) { group in
                for sample in batch {
                    let key = heartbeatCacheKey(for: sample)
                    group.addTask { [healthStore] in
                        do {
                            var beats: [HeartbeatTimestamp] = []
                            for try await beat in HKHeartbeatSeriesQueryDescriptor(sample).results(for: healthStore) {
                                beats.append(HeartbeatTimestamp(timeIntervalSinceStart: beat.timeIntervalSinceStart,
                                                                precededByGap: beat.precededByGap))
                            }
                            return (key, HeartbeatCacheEntry(result: RMSSDParser.calculate(beats,
                                seriesDuration: sample.endDate.timeIntervalSince(sample.startDate))))
                        } catch {
                            // Retry transient query errors next time; do not cache them as poor signal.
                            return (key, nil)
                        }
                    }
                }
                var results: [(HeartbeatCacheKey, HeartbeatCacheEntry?)] = []
                for await result in group { results.append(result) }
                return results
            }
            for (key, entry) in results {
                if let entry { heartbeatCache[key] = entry }
            }
        }
        return samples.compactMap { sample in
            guard let result = heartbeatCache[heartbeatCacheKey(for: sample)]?.result else { return nil }
            return PressureSample(sample: sample, value: result.milliseconds, rmssd: result)
        }
    }

    private func contextIntervals(identifier: HKCategoryTypeIdentifier, predicate: NSPredicate) async throws -> [DateInterval] {
        guard let type = HKObjectType.categoryType(forIdentifier: identifier) else { return [] }
        let samples = try await categorySamples(type: type, predicate: predicate, limit: HKObjectQueryNoLimit)
        return samples.filter {
            identifier != .sleepAnalysis || [HKCategoryValueSleepAnalysis.asleepUnspecified.rawValue,
                HKCategoryValueSleepAnalysis.asleepCore.rawValue, HKCategoryValueSleepAnalysis.asleepDeep.rawValue,
                HKCategoryValueSleepAnalysis.asleepREM.rawValue].contains($0.value)
        }.filter { $0.endDate > $0.startDate }.map { DateInterval(start: $0.startDate, end: $0.endDate) }
    }

    private func workoutIntervals(predicate: NSPredicate) async throws -> [DateInterval] {
        try await workoutObservations(predicate: predicate).map(\.interval)
    }

    private func workoutObservations(predicate: NSPredicate) async throws -> [RecordedWorkout] {
        try await withCheckedThrowingContinuation { continuation in
            let query = HKSampleQuery(sampleType: HKObjectType.workoutType(), predicate: predicate,
                                      limit: HKObjectQueryNoLimit, sortDescriptors: nil) { _, samples, error in
                if let error { continuation.resume(throwing: error); return }
                var seen = Set<UUID>()
                let workouts = (samples as? [HKWorkout] ?? []).filter { $0.endDate > $0.startDate && seen.insert($0.uuid).inserted }
                continuation.resume(returning: workouts.map { workout in
                    let activity: TrainingActivity?
                    switch workout.workoutActivityType {
                    case .walking, .hiking: activity = .walking
                    case .running: activity = .running
                    case .cycling: activity = .cycling
                    case .traditionalStrengthTraining, .functionalStrengthTraining, .coreTraining: activity = .strength
                    case .yoga, .pilates, .flexibility: activity = .mobility
                    default: activity = nil
                    }
                    return RecordedWorkout(interval: DateInterval(start: workout.startDate, end: workout.endDate), activity: activity)
                })
            }
            healthStore.execute(query)
        }
    }

    private func personalRestingHeartRateBaseline(asOf date: Date) async throws -> Double? {
        let type = try quantityType(.restingHeartRate)
        let end = calendar.startOfDay(for: date)
        guard let start = calendar.date(byAdding: .day, value: -30, to: end) else { return nil }
        let predicate = HKQuery.predicateForSamples(withStart: start, end: end, options: .strictEndDate)
        let samples = try await quantitySamples(type: type, predicate: predicate, limit: HKObjectQueryNoLimit)
        let history = samples.map {
            ($0.endDate, $0.quantity.doubleValue(for: HKUnit.count().unitDivided(by: .minute())))
        }
        return Self.personalRestingHeartRateBaseline(from: history, asOf: date, calendar: calendar)
    }

    private struct Reading {
        let metric: HealthMetric
        var value: Double? = nil
        var date: Date? = nil
        var heartRateIsSedentary: Bool? = nil
        var sleepDetails: SleepDetails? = nil
        var error: Error? = nil
    }

    private func reading(_ metric: HealthMetric, identifier: HKQuantityTypeIdentifier, unit: HKUnit, now: Date) async -> Reading {
        do {
            let type = try quantityType(identifier)
            let predicate = HKQuery.predicateForSamples(withStart: now.addingTimeInterval(-7 * 86400), end: now)
            let samples = try await quantitySamples(type: type, predicate: predicate, limit: 20)
            guard let sample = samples.first(where: {
                let value = $0.quantity.doubleValue(for: unit)
                return value.isFinite && value >= 0
                    && (metric != .hrv || EnergyConfig.default.hrvValidRange.contains(value))
                    && ($0.metadata?[HKMetadataKeyWasUserEntered] as? NSNumber)?.boolValue != true
            }) else { return Reading(metric: metric) }
            let value = sample.quantity.doubleValue(for: unit)
            guard value.isFinite, value >= 0 else { return Reading(metric: metric) }
            let context = sample.metadata?[HKMetadataKeyHeartRateMotionContext] as? NSNumber
            let isSedentary = metric == .heartRate
                ? context?.intValue == HKHeartRateMotionContext.sedentary.rawValue : nil
            return Reading(metric: metric, value: value, date: sample.endDate,
                           heartRateIsSedentary: isSedentary)
        } catch { return Reading(metric: metric, error: error) }
    }

    private func energyReading(now: Date) async -> Reading {
        do {
            let type = try quantityType(.activeEnergyBurned)
            let predicate = HKQuery.predicateForSamples(withStart: calendar.startOfDay(for: now), end: now)
            let samples = try await quantitySamples(type: type, predicate: predicate, limit: 1)
            guard let sampledAt = samples.first?.endDate else { return Reading(metric: .activeEnergy) }
            return try await withCheckedThrowingContinuation { continuation in
                let query = HKStatisticsQuery(quantityType: type, quantitySamplePredicate: predicate, options: .cumulativeSum) { _, statistics, error in
                    if let error { continuation.resume(throwing: error); return }
                    guard let total = statistics?.sumQuantity()?.doubleValue(for: .kilocalorie()) else {
                        continuation.resume(returning: Reading(metric: .activeEnergy)); return
                    }
                    continuation.resume(returning: Reading(metric: .activeEnergy, value: total, date: sampledAt))
                }
                healthStore.execute(query)
            }
        } catch { return Reading(metric: .activeEnergy, error: error) }
    }

    private func sleepReading(now: Date) async -> Reading {
        do {
            guard let type = HKObjectType.categoryType(forIdentifier: .sleepAnalysis) else { return Reading(metric: .sleep) }
            let start = now.addingTimeInterval(-72 * 3600)
            let predicate = HKQuery.predicateForSamples(withStart: start, end: now)
            let samples = try await categorySamples(type: type, predicate: predicate, limit: HKObjectQueryNoLimit)
            let intervals = samples.filter {
                [HKCategoryValueSleepAnalysis.asleepUnspecified.rawValue, HKCategoryValueSleepAnalysis.asleepCore.rawValue,
                 HKCategoryValueSleepAnalysis.asleepDeep.rawValue, HKCategoryValueSleepAnalysis.asleepREM.rawValue].contains($0.value)
            }.compactMap { sample -> DateInterval? in
                let beginning = max(sample.startDate, start)
                let ending = min(sample.endDate, now)
                return ending > beginning ? DateInterval(start: beginning, end: ending) : nil
            }
            guard let selection = Self.recentSleepSelection(in: intervals, now: now, calendar: calendar) else {
                return Reading(metric: .sleep)
            }
            return Reading(metric: .sleep, value: Self.sleepDuration(selection.intervals) / 3600,
                           date: selection.measuredAt,
                           sleepDetails: Self.sleepDetails(from: samples, sleepIntervals: selection.intervals))
        } catch { return Reading(metric: .sleep, error: error) }
    }

    private func fitnessContext(now: Date) async -> FitnessContext? {
        var context = FitnessContext()
        if let birthday = try? healthStore.dateOfBirthComponents(),
           birthday.year != nil, birthday.month != nil, birthday.day != nil {
            context.dateOfBirth = birthday
        }
        if let sex = try? healthStore.biologicalSex().biologicalSex {
            switch sex {
            case .female: context.biologicalSex = .female
            case .male: context.biologicalSex = .male
            case .other: context.biologicalSex = .other
            default: break
            }
        }
        if let type = HKObjectType.quantityType(forIdentifier: .vo2Max) {
            let start = calendar.date(byAdding: .year, value: -1, to: now)
            let predicate = HKQuery.predicateForSamples(withStart: start, end: now)
            let samples = try? await quantitySamples(type: type, predicate: predicate, limit: 20)
            let unit = HKUnit.literUnit(with: .milli).unitDivided(by: .gramUnit(with: .kilo)).unitDivided(by: .minute())
            if let sample = samples?.first(where: {
                let value = $0.quantity.doubleValue(for: unit)
                return value.isFinite && value > 0
                    && ($0.metadata?[HKMetadataKeyWasUserEntered] as? NSNumber)?.boolValue != true
            }) {
                context.vo2MaxMLKgMin = sample.quantity.doubleValue(for: unit)
                context.sampledAt = sample.endDate
                context.sourceTitle = sample.sourceRevision.source.name
            }
        }
        return context.vo2MaxMLKgMin != nil || context.dateOfBirth != nil || context.biologicalSex != nil ? context : nil
    }

    private func requiredReadTypes() throws -> Set<HKObjectType> {
        guard
            let heartRate = HKObjectType.quantityType(forIdentifier: .heartRate),
            let hrv = HKObjectType.quantityType(forIdentifier: .heartRateVariabilitySDNN),
            let restingHeartRate = HKObjectType.quantityType(forIdentifier: .restingHeartRate),
            let activeEnergy = HKObjectType.quantityType(forIdentifier: .activeEnergyBurned),
            let sleep = HKObjectType.categoryType(forIdentifier: .sleepAnalysis),
            let mindful = HKObjectType.categoryType(forIdentifier: .mindfulSession)
        else {
            throw HealthManagerError.missingType("必要的 HealthKit 类型")
        }

        var types: Set<HKObjectType> = [heartRate, hrv, restingHeartRate, activeEnergy, sleep, mindful,
                                     HKObjectType.workoutType(), HKSeriesType.heartbeat()]
        if let vo2Max = HKObjectType.quantityType(forIdentifier: .vo2Max) { types.insert(vo2Max) }
        if let birthday = HKObjectType.characteristicType(forIdentifier: .dateOfBirth) { types.insert(birthday) }
        if let sex = HKObjectType.characteristicType(forIdentifier: .biologicalSex) { types.insert(sex) }
        if let respiratory = HKObjectType.quantityType(forIdentifier: .respiratoryRate) { types.insert(respiratory) }
        if let temperature = HKObjectType.quantityType(forIdentifier: .appleSleepingWristTemperature) { types.insert(temperature) }
        return types
    }

    private func quantityType(_ identifier: HKQuantityTypeIdentifier) throws -> HKQuantityType {
        guard let type = HKObjectType.quantityType(forIdentifier: identifier) else {
            throw HealthManagerError.missingType(identifier.rawValue)
        }
        return type
    }

    private func quantitySamples(
        type: HKQuantityType,
        predicate: NSPredicate?,
        sort: [NSSortDescriptor] = [NSSortDescriptor(key: HKSampleSortIdentifierEndDate, ascending: false)],
        limit: Int
    ) async throws -> [HKQuantitySample] {
        try await withCheckedThrowingContinuation { continuation in
            let query = HKSampleQuery(sampleType: type, predicate: predicate, limit: limit, sortDescriptors: sort) { _, samples, error in
                if let error {
                    continuation.resume(throwing: error)
                    return
                }
                let casted = (samples as? [HKQuantitySample]) ?? []
                continuation.resume(returning: casted)
            }
            healthStore.execute(query)
        }
    }

    private func categorySamples(
        type: HKCategoryType,
        predicate: NSPredicate?,
        limit: Int
    ) async throws -> [HKCategorySample] {
        try await withCheckedThrowingContinuation { continuation in
            let query = HKSampleQuery(
                sampleType: type,
                predicate: predicate,
                limit: limit,
                sortDescriptors: [NSSortDescriptor(key: HKSampleSortIdentifierEndDate, ascending: false)]
            ) { _, samples, error in
                if let error {
                    continuation.resume(throwing: error)
                    return
                }
                continuation.resume(returning: (samples as? [HKCategorySample]) ?? [])
            }
            healthStore.execute(query)
        }
    }
}
