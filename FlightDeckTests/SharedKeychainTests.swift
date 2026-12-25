import XCTest
@testable import FlightDeck

final class SharedKeychainTests: XCTestCase {
    override func tearDown() { SharedKeychain.set(nil as Data?, for: .entitlement) }

    func testRoundTripOverwriteAndDelete() {
        XCTAssertTrue(SharedKeychain.set("one", for: .entitlement))
        XCTAssertEqual(SharedKeychain.string(for: .entitlement), "one")
        XCTAssertTrue(SharedKeychain.set("two", for: .entitlement))
        XCTAssertEqual(SharedKeychain.string(for: .entitlement), "two")
        XCTAssertTrue(SharedKeychain.set("", for: .entitlement), "an empty string clears the item")
        XCTAssertNil(SharedKeychain.string(for: .entitlement))
    }
}
