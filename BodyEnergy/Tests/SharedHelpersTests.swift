import XCTest
@testable import BodyEnergy

final class SharedHelpersTests: XCTestCase {
    private struct Sample: Codable, Equatable { var value: Int }

    private func makeDefaults() -> UserDefaults {
        let name = "BodyEnergyTests." + UUID().uuidString
        let defaults = UserDefaults(suiteName: name)!
        addTeardownBlock { defaults.removePersistentDomain(forName: name) }
        return defaults
    }

    func testClampedKeepsValuesInsideRange() {
        XCTAssertEqual(5.0.clamped(to: 0...10), 5.0)
        XCTAssertEqual((-3.0).clamped(to: 0...10), 0.0)
        XCTAssertEqual(42.clamped(to: 0...10), 10)
    }

    func testIsPlausibleAllowsSmallClockSkewOnly() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        XCTAssertTrue(now.isPlausible(at: now))
        XCTAssertTrue(now.addingTimeInterval(299).isPlausible(at: now))
        XCTAssertFalse(now.addingTimeInterval(301).isPlausible(at: now))
        XCTAssertFalse(Date(timeIntervalSince1970: .infinity).isPlausible(at: now))
        XCTAssertFalse(Date(timeIntervalSince1970: .nan).isPlausible(at: now))
    }

    func testEncodedValueRoundTripsThroughDefaults() {
        let defaults = makeDefaults()
        defaults.setEncoded([Sample(value: 1), Sample(value: 2)], forKey: "k")
        XCTAssertEqual(defaults.decoded([Sample].self, forKey: "k"), [Sample(value: 1), Sample(value: 2)])
    }

    func testDecodedReturnsNilForMissingOrCorruptData() {
        let defaults = makeDefaults()
        XCTAssertNil(defaults.decoded(Sample.self, forKey: "missing"))
        defaults.set(Data("not json".utf8), forKey: "corrupt")
        XCTAssertNil(defaults.decoded(Sample.self, forKey: "corrupt"))
    }
}
