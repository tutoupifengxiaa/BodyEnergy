import Foundation

struct EnergyScores: Equatable, Sendable {
    var recoveryScore: Int
    var energyScore: Int
    var trainingLoadScore: Int
    var trainingLoadAvailable: Bool = true
    var recoveryReliable: Bool = true
}

struct EnergyScorer {
    let config: EnergyConfig

    init(config: EnergyConfig = .default) {
        self.config = config
    }

    func computeScores(input rawInput: EnergyInput) -> EnergyScores {
        let input = sanitize(rawInput)
        let recovery = input.morningRecoveryScore.map { Double($0.clamped(to: 0...100)) / 100 }
            ?? recoveryScore(for: input)
        let fatigue = fatigueScore(for: input)
        // A rest day or an early morning must not lose points for low activity.
        let activityBalance = centeredScore(
            max(input.activeEnergyKcal, config.baselines.targetActiveEnergyKcal),
            target: config.baselines.targetActiveEnergyKcal,
            tolerance: config.baselines.activityBalanceToleranceKcal
        )

        let trainingLoad = input.trainingLoadScore.map { Double($0.clamped(to: 0...100)) / 100 } ?? 0

        let readiness = weighted(
            [recovery, 1 - fatigue, activityBalance],
            [
                config.weights.energyRecovery,
                config.weights.energyFatigueResistance,
                config.weights.energyActivityBalance
            ]
        )
        let fatiguePenalty = max(0, fatigue - recovery) * 0.18
        let boundedEnergy = bounded(readiness - fatiguePenalty, to: 0...1)

        return EnergyScores(
            recoveryScore: bounded(Int((recovery * 100).rounded()), to: 0...100),
            energyScore: bounded(Int((boundedEnergy * 100).rounded()), to: 0...100),
            trainingLoadScore: bounded(Int((trainingLoad * 100).rounded()), to: 0...100),
            trainingLoadAvailable: input.trainingLoadScore != nil && input.trainingLoadReliable,
            recoveryReliable: input.recoveryReliable
        )
    }

    private func sanitize(_ input: EnergyInput) -> EnergyInput {
        var result = EnergyInput(
            heartRateBPM: bounded(input.heartRateBPM, to: config.heartRateValidRange),
            heartRateVariabilityMS: bounded(input.heartRateVariabilityMS, to: config.hrvValidRange),
            restingHeartRateBPM: bounded(input.restingHeartRateBPM, to: config.restingHeartRateValidRange),
            sleepHours: bounded(input.sleepHours, to: config.sleepValidRange),
            activeEnergyKcal: bounded(input.activeEnergyKcal, to: config.activeEnergyValidRange),
            hrvBaselineMS: input.hrvBaselineMS,
            restingHeartRateBaselineBPM: input.restingHeartRateBaselineBPM
        )
        result.morningRecoveryScore = input.morningRecoveryScore
        result.trainingLoadScore = input.trainingLoadScore
        result.recoveryHRVLogSpread = input.recoveryHRVLogSpread
        result.recoveryHeartRateSpread = input.recoveryHeartRateSpread
        result.recoveryReliable = input.recoveryReliable
        result.trainingLoadReliable = input.trainingLoadReliable
        return result
    }

    private func recoveryScore(for input: EnergyInput) -> Double {
        let sleepQuality = sleepScore(for: input.sleepHours)
        let targetScore = bounded(config.baselines.recoveryMarkerScoreAtTarget, to: 0.01...0.99)
        let recoveryBias = log(targetScore / (1 - targetScore))
        let hrvTarget = input.hrvBaselineMS.flatMap { config.hrvValidRange.contains($0) ? $0 : nil }
            ?? config.baselines.targetHRV
        let restingTarget = input.restingHeartRateBaselineBPM.flatMap {
            config.restingHeartRateValidRange.contains($0) ? $0 : nil
        } ?? config.baselines.targetRestingHeartRate
        let hrvScore = input.recoveryHRVLogSpread.map {
            sigmoid(recoveryBias + 0.5 * log(input.heartRateVariabilityMS / hrvTarget) / max(0.15, $0))
        } ?? ratioScore(input.heartRateVariabilityMS, target: hrvTarget, slope: 2.0, bias: recoveryBias)
        let restingHeartRateScore = input.recoveryHeartRateSpread.map {
            sigmoid(recoveryBias + 0.35 * (restingTarget - input.restingHeartRateBPM) / max(3, $0))
        } ?? inverseRatioScore(
            input.restingHeartRateBPM,
            target: restingTarget,
            slope: 2.3,
            bias: recoveryBias
        )

        return weighted(
            [sleepQuality, hrvScore, restingHeartRateScore],
            [config.weights.recoverySleep, config.weights.recoveryHRV, config.weights.recoveryRHR]
        )
    }

    private func fatigueScore(for input: EnergyInput) -> Double {
        let sleepDebt = sleepDebtPenalty(for: input.sleepHours)
        let heartRateReserve = max(0, input.heartRateBPM - input.restingHeartRateBPM)
        let heartRateStrain = overloadScore(
            heartRateReserve,
            threshold: config.baselines.heartRateReserveBufferBPM,
            ramp: config.baselines.heartRateReserveRampBPM
        )
        let activityOverload = overloadScore(
            input.activeEnergyKcal,
            threshold: config.baselines.overloadActiveEnergyKcal,
            ramp: config.baselines.activityBalanceToleranceKcal
        )

        return weighted(
            [heartRateStrain, sleepDebt, activityOverload],
            [
                config.weights.fatigueHeartRate,
                config.weights.fatigueSleepDebt,
                config.weights.fatigueActivity
            ]
        )
    }

    private func sleepScore(for sleepHours: Double) -> Double {
        // Goal attainment, not a measured fraction of physiological recovery.
        // The former two-hour tolerance treated 6 h / 8 h as zero sleep credit.
        // Sleep studies support duration/history as inputs, not that cutoff or
        // these composite weights: docs/SCORING_EVIDENCE.md, S10/S11/S29/S30.
        return bounded(sleepHours / max(config.baselines.targetSleepHours, 1), to: 0...1)
    }

    private func sleepDebtPenalty(for sleepHours: Double) -> Double {
        let restorativeWindow = max(
            config.baselines.targetSleepHours - config.baselines.restorativeSleepFloorHours,
            1
        )
        let shortfall = max(0, config.baselines.targetSleepHours - sleepHours)
        return bounded(shortfall / restorativeWindow, to: 0...1)
    }

    private func ratioScore(_ value: Double, target: Double, slope: Double, bias: Double = 0) -> Double {
        guard target > 0 else { return 0.5 }
        return sigmoid(((value / target) - 1) * slope + bias)
    }

    private func inverseRatioScore(_ value: Double, target: Double, slope: Double, bias: Double) -> Double {
        guard target > 0 else { return 0.5 }
        return sigmoid((1 - (value / target)) * slope + bias)
    }

    private func centeredScore(_ value: Double, target: Double, tolerance: Double) -> Double {
        let distance = abs(value - target)
        let normalizedDistance = bounded(distance / tolerance, to: 0...1.6)
        return bounded(1 - normalizedDistance, to: 0...1)
    }

    private func overloadScore(_ value: Double, threshold: Double, ramp: Double) -> Double {
        sigmoid((value - threshold) / max(ramp, 1))
    }

    private func sigmoid(_ x: Double) -> Double {
        1 / (1 + exp(-x))
    }

    private func weighted(_ values: [Double], _ weights: [Double]) -> Double {
        guard values.count == weights.count, !values.isEmpty else { return 0.5 }
        let denominator = weights.reduce(0, +)
        guard denominator > 0 else { return 0.5 }

        let numerator = zip(values, weights).reduce(0.0) { partial, pair in
            partial + pair.0 * pair.1
        }
        return bounded(numerator / denominator, to: 0...1)
    }
}

private func bounded(_ value: Double, to range: ClosedRange<Double>) -> Double {
    Swift.min(Swift.max(value, range.lowerBound), range.upperBound)
}

private func bounded(_ value: Int, to range: ClosedRange<Int>) -> Int {
    Swift.min(Swift.max(value, range.lowerBound), range.upperBound)
}
