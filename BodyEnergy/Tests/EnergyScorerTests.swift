import XCTest
@testable import BodyEnergy

final class EnergyScorerTests: XCTestCase {
    private func input(sleep: Double = 8, hrv: Double = 60, resting: Double = 55,
                       heartRate: Double = 60, energy: Double = 650) -> EnergyInput {
        EnergyInput(heartRateBPM: heartRate, heartRateVariabilityMS: hrv, restingHeartRateBPM: resting,
                    sleepHours: sleep, activeEnergyKcal: energy)
    }

    func testScoresStayWithinRangeForExtremeInputs() {
        let extremes = [
            input(sleep: -5, hrv: -1, resting: -10, heartRate: -1, energy: -100),
            input(sleep: 100, hrv: 10_000, resting: 1_000, heartRate: 1_000, energy: 1_000_000)
        ]
        for value in extremes {
            let scores = EnergyScorer().computeScores(input: value)
            XCTAssertTrue((0...100).contains(scores.energyScore), "energy \(scores.energyScore)")
            XCTAssertTrue((0...100).contains(scores.recoveryScore), "recovery \(scores.recoveryScore)")
            XCTAssertTrue((0...100).contains(scores.trainingLoadScore), "load \(scores.trainingLoadScore)")
        }
    }

    func testMoreSleepNeverLowersRecovery() {
        let scorer = EnergyScorer()
        let scores = [4.0, 6, 7, 8].map { scorer.computeScores(input: input(sleep: $0)).recoveryScore }
        XCTAssertEqual(scores, scores.sorted())
        XCTAssertGreaterThan(scores.last!, scores.first!)
    }

    func testMorningRecoveryScoreOverridesEstimatedRecovery() {
        var value = input(sleep: 4)
        value.morningRecoveryScore = 90
        XCTAssertEqual(EnergyScorer().computeScores(input: value).recoveryScore, 90)
    }

    func testTrainingLoadAvailabilityRequiresReliableScore() {
        var value = input()
        XCTAssertFalse(EnergyScorer().computeScores(input: value).trainingLoadAvailable)
        value.trainingLoadScore = 40
        XCTAssertTrue(EnergyScorer().computeScores(input: value).trainingLoadAvailable)
        value.trainingLoadReliable = false
        XCTAssertFalse(EnergyScorer().computeScores(input: value).trainingLoadAvailable)
    }

    func testTrainingLoadScoreIsBoundedAndMonotonic() {
        XCTAssertEqual(TrainingLoadScorer.score(for: 0), 0)
        XCTAssertEqual(TrainingLoadScorer.score(for: -10), 0)
        XCTAssertEqual(TrainingLoadScorer.score(for: .nan), 0)
        XCTAssertEqual(TrainingLoadScorer.score(for: 1_000_000), 100)
        let values = [0.0, 30, 90, 180, 360].map(TrainingLoadScorer.score(for:))
        XCTAssertEqual(values, values.sorted())
    }
}
