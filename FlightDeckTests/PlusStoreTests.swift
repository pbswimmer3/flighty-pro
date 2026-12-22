import StoreKit
import StoreKitTest
import XCTest
@testable import FlightDeck

/// The purchase, against the local StoreKit file. No App Store is involved.
@MainActor
final class PlusStoreTests: XCTestCase {
    private var session: SKTestSession!
    private var defaults: UserDefaults!

    override func setUp() async throws {
        let config = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Config/FlightDash.storekit")
        session = try SKTestSession(contentsOf: config)
        session.resetToDefaultState()
        session.disableDialogs = true
        session.clearTransactions()
        SharedKeychain.set(nil as String?, for: .entitlement)
        defaults = UserDefaults(suiteName: "PlusStoreTests")
        defaults.removePersistentDomain(forName: "PlusStoreTests")
    }

    override func tearDown() async throws {
        session.clearTransactions()
        SharedKeychain.set(nil as String?, for: .entitlement)
    }

    func testBuyThenRelaunchThenRefund() async throws {
        let store = PlusStore(defaults: defaults)
        await store.refresh()
        XCTAssertFalse(store.isUnlocked)

        await store.loadProduct()
        XCTAssertEqual(store.product?.id, PlusStore.productID)
        XCTAssertEqual(store.product?.price, 14.99)
        XCTAssertEqual(store.product?.type, .nonConsumable)
        XCTAssertEqual(store.product?.isFamilyShareable, true)

        let result = await store.buy()
        XCTAssertEqual(result, .bought)
        XCTAssertTrue(store.isUnlocked)
        let proof = await PlusStore.signedEntitlement()
        XCTAssertNotNil(proof)

        // A new launch knows at once, before StoreKit has answered.
        let relaunched = PlusStore(defaults: defaults)
        XCTAssertTrue(relaunched.isUnlocked)

        let transaction = try XCTUnwrap(session.allTransactions().first)
        try session.refundTransaction(identifier: transaction.identifier)
        // The refund reaches the app when StoreKit passes it on, not at once.
        for _ in 0..<60 where relaunched.isUnlocked {
            try await Task.sleep(for: .milliseconds(250))
            await relaunched.refresh()
        }
        XCTAssertFalse(relaunched.isUnlocked, "a refunded purchase has to lock again")
        XCTAssertFalse(PlusStore(defaults: defaults).isUnlocked)
    }

    func testWithoutTheAppStoreNothingIsCharged() async {
        let store = PlusStore(defaults: defaults)
        let result = await store.buy()
        guard case .failed = result else { return XCTFail("bought without a product") }
        XCTAssertFalse(store.isUnlocked)
    }

    func testThreeFreeRoutesAndNoChargeForLookingAgain() async {
        let store = PlusStore(defaults: defaults)
        await store.refresh()
        XCTAssertTrue(store.useComparison(from: "SFO", to: "JFK"))
        XCTAssertTrue(store.useComparison(from: "SFO", to: "JFK"))
        XCTAssertTrue(store.useComparison(from: "SFO", to: "LAX"))
        XCTAssertTrue(store.useComparison(from: "JFK", to: "SFO"))
        XCTAssertEqual(store.comparisonsLeft, 0)
        XCTAssertFalse(store.useComparison(from: "SFO", to: "ORD"))
        XCTAssertTrue(store.useComparison(from: "SFO", to: "LAX"))
        XCTAssertEqual(PlusStore(defaults: defaults).comparisonsLeft, 0)
    }
}
