import XCTest
@testable import BodyEnergy

@MainActor
final class ActivityValidationTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    private func breathing(startedAt: Date? = nil, target: Int? = 180, accumulated: TimeInterval = 0,
                           runningSince: Date? = nil, kind: ActivityKind = .breathing) -> ActiveActivity {
        ActiveActivity(id: UUID(), kind: kind, title: "呼吸 3 分钟", startedAt: startedAt ?? now.addingTimeInterval(-60),
                       recommendation: nil, targetSeconds: target, accumulatedSeconds: accumulated,
                       runningSince: runningSince)
    }

    func testValidBreathingActivity() {
        XCTAssertTrue(breathing(runningSince: now).isValid(at: now))
    }

    func testBreathingRequiresSupportedTarget() {
        XCTAssertFalse(breathing(target: 120).isValid(at: now))
        XCTAssertFalse(breathing(target: nil).isValid(at: now))
    }

    func testCheckInAndWorkoutWithoutRecommendationAreNotRestorable() {
        XCTAssertFalse(breathing(kind: .checkIn).isValid(at: now))
        XCTAssertFalse(breathing(target: nil, kind: .workout).isValid(at: now))
    }

    func testRejectsInvalidTimingAndDurations() {
        XCTAssertFalse(breathing(startedAt: now.addingTimeInterval(3_600)).isValid(at: now))
        XCTAssertFalse(breathing(accumulated: .nan).isValid(at: now))
        XCTAssertFalse(breathing(accumulated: -1).isValid(at: now))
        XCTAssertFalse(breathing(accumulated: ActivityRecord.maximumDuration + 1).isValid(at: now))
        XCTAssertFalse(breathing(runningSince: now.addingTimeInterval(-3_600)).isValid(at: now))
        XCTAssertFalse(breathing(runningSince: now.addingTimeInterval(3_600)).isValid(at: now))
    }

    func testElapsedIsCappedAtTarget() {
        let activity = breathing(target: 60, accumulated: 50, runningSince: now.addingTimeInterval(-100))
        XCTAssertEqual(activity.elapsed(at: now), 60)
    }

    private func record(kind: ActivityKind, duration: Int, feeling: BodyFeeling? = nil,
                        started: Date? = nil, completed: Date? = nil) -> ActivityRecord {
        let start = started ?? now.addingTimeInterval(-600)
        return ActivityRecord(id: UUID(), kind: kind, title: "记录", startedAt: start,
                              completedAt: completed ?? start.addingTimeInterval(Double(duration)),
                              durationSeconds: duration, feeling: feeling, source: .iPhone)
    }

    func testRecordValidationByKind() {
        XCTAssertTrue(record(kind: .breathing, duration: 180).isValid(at: now))
        XCTAssertFalse(record(kind: .breathing, duration: 0).isValid(at: now))
        XCTAssertTrue(record(kind: .workout, duration: 1_800, started: now.addingTimeInterval(-3_600)).isValid(at: now))
        XCTAssertTrue(record(kind: .checkIn, duration: 0, feeling: .okay, started: now.addingTimeInterval(-10),
                             completed: now.addingTimeInterval(-10)).isValid(at: now))
        XCTAssertFalse(record(kind: .checkIn, duration: 0, feeling: nil, started: now.addingTimeInterval(-10),
                              completed: now.addingTimeInterval(-10)).isValid(at: now))
    }

    func testRecordRejectsDurationLongerThanWallClockAndFutureCompletion() {
        XCTAssertFalse(record(kind: .workout, duration: 3_600, started: now.addingTimeInterval(-600),
                              completed: now).isValid(at: now))
        XCTAssertFalse(record(kind: .workout, duration: 60, started: now.addingTimeInterval(3_600),
                              completed: now.addingTimeInterval(3_660)).isValid(at: now))
    }

    func testStoreRestoresActiveBreathingFromDefaults() {
        let name = "BodyEnergyTests." + UUID().uuidString
        let defaults = UserDefaults(suiteName: name)!
        addTeardownBlock { defaults.removePersistentDomain(forName: name) }
        let first = ActivityStore(defaults: defaults, source: .iPhone)
        XCTAssertTrue(first.startBreathing(minutes: 3))
        let restored = ActivityStore(defaults: defaults, source: .iPhone)
        XCTAssertEqual(restored.active?.id, first.active?.id)
        restored.discardActive()
        XCTAssertNil(ActivityStore(defaults: defaults, source: .iPhone).active)
    }
}
