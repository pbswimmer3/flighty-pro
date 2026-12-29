import XCTest
@testable import FlightDeck

final class DelayProfileTests: XCTestCase {

    /// 100 arrivals and 5 cancellations.
    private let profile = DelayProfile(bins: [10, 40, 30, 8, 4, 2, 2, 2, 1, 1], cancelled: 5)

    func testTotals() {
        XCTAssertEqual(profile.arrived, 100)
        XCTAssertEqual(profile.total, 105)
        XCTAssertEqual(profile.chanceOnTime, 0.80, accuracy: 1e-9)
        XCTAssertEqual(profile.chanceCancelled, 5.0 / 105, accuracy: 1e-9)
    }

    func testChanceOfArrivingIsLinearInsideABin() {
        XCTAssertEqual(profile.chanceOfArriving(withinMinutes: -15), 0.10, accuracy: 1e-9)
        XCTAssertEqual(profile.chanceOfArriving(withinMinutes: 0), 0.50, accuracy: 1e-9)
        XCTAssertEqual(profile.chanceOfArriving(withinMinutes: 7.5), 0.65, accuracy: 1e-9)
        XCTAssertEqual(profile.chanceOfArriving(withinMinutes: 15), profile.chanceOnTime, accuracy: 1e-9)
        XCTAssertEqual(profile.chanceOfArriving(withinMinutes: 75), 0.95, accuracy: 1e-9)
        XCTAssertEqual(profile.chanceOfArriving(withinMinutes: 180), 0.99, accuracy: 1e-9)
    }

    func testChanceOfArrivingOnlyRisesAndStaysAProbability() {
        var last = 0.0
        for minutes in stride(from: -120.0, through: 1500, by: 1) {
            let chance = profile.chanceOfArriving(withinMinutes: minutes)
            XCTAssertGreaterThanOrEqual(chance, last - 1e-12, "at \(minutes)")
            XCTAssertLessThanOrEqual(chance, 1)
            last = chance
        }
        XCTAssertLessThan(profile.chanceOfArriving(withinMinutes: -90), 0.001)
        XCTAssertGreaterThan(profile.chanceOfArriving(withinMinutes: 1500), 0.999)
    }

    func testPercentiles() {
        XCTAssertEqual(profile.delay(atPercentile: 0.10), -15)
        XCTAssertEqual(profile.delay(atPercentile: 0.50), 0)
        XCTAssertEqual(profile.delay(atPercentile: 0.80), 15)
        // 86 of 100 is three quarters of the way through the 15–30 bin.
        XCTAssertEqual(profile.delay(atPercentile: 0.86), 26)
        XCTAssertLessThan(profile.delay(atPercentile: 0.02), -15)
        XCTAssertGreaterThan(profile.delay(atPercentile: 0.999), 180)
        // Out of range is clamped, not infinite.
        XCTAssertEqual(profile.delay(atPercentile: 2), profile.delay(atPercentile: 0.999))
        XCTAssertEqual(profile.delay(atPercentile: -1), profile.delay(atPercentile: 0.001))
    }

    func testAddition() {
        let sum = profile + DelayProfile(bins: [0, 0, 0, 100], cancelled: 1, diverted: 2)
        XCTAssertEqual(sum.bins[3], 108)
        XCTAssertEqual(sum.arrived, 200)
        XCTAssertEqual(sum.cancelled, 6)
        XCTAssertEqual(sum.diverted, 2)
    }

    func testBlendingAddsThePriorAsSoManyFlights() {
        let fourLate = DelayProfile(bins: [0, 0, 0, 4])
        let prior = DelayProfile(bins: [0, 80, 0, 20])
        let blended = fourLate.blended(with: prior, strength: 16)
        XCTAssertEqual(blended.total, 20, accuracy: 1e-9)
        // (4 late of its own + 20% of 16) of 20.
        XCTAssertEqual(1 - blended.chanceOnTime, 0.36, accuracy: 1e-9)
    }

    func testBlendingWithNothingChangesNothing() {
        XCTAssertEqual(profile.blended(with: DelayProfile(), strength: 20), profile)
        XCTAssertEqual(profile.blended(with: profile, strength: 0), profile)
    }

    func testEmptyProfileGivesZeroes() {
        let empty = DelayProfile()
        XCTAssertEqual(empty.bins.count, 10)
        XCTAssertEqual(empty.chanceOnTime, 0)
        XCTAssertEqual(empty.chanceCancelled, 0)
        XCTAssertEqual(empty.chanceOfArriving(withinMinutes: 30), 0)
        XCTAssertEqual(empty.delay(atPercentile: 0.5), 0)
    }

    func testWrongNumberOfBinsIsPaddedOrCut() {
        XCTAssertEqual(DelayProfile(bins: [1]).bins.count, 10)
        XCTAssertEqual(DelayProfile(bins: Array(repeating: 1, count: 15)).arrived, 10)
    }
}
