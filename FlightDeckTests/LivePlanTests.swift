import StoreKit
import StoreKitTest
import XCTest
@testable import FlightDeck

/// The subscription, against the local StoreKit file. No App Store and no
/// server is involved.
@MainActor
final class LivePlanTests: XCTestCase {
    private var session: SKTestSession!

    override func setUp() async throws {
        let config = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Config/FlightDash.storekit")
        session = try SKTestSession(contentsOf: config)
        session.resetToDefaultState()
        session.disableDialogs = true
        session.clearTransactions()
        SharedKeychain.set(nil as String?, for: .entitlement)
    }

    override func tearDown() async throws {
        session.clearTransactions()
        SharedKeychain.set(nil as String?, for: .entitlement)
    }

    private func wait(for plans: LivePlanStore, until isDone: (LivePlanStore.Plan) -> Bool) async throws {
        for _ in 0..<60 where !isDone(plans.plan) {
            try await Task.sleep(for: .milliseconds(250))
            await plans.refresh()
        }
    }

    func testBuyThenExpireThenBuyAgain() async throws {
        let plans = LivePlanStore(isOffered: true)
        await plans.refresh()
        XCTAssertEqual(plans.plan, .none)
        XCTAssertNil(plans.proof)
        await plans.loadProduct()
        let product = try XCTUnwrap(plans.product)
        XCTAssertEqual(product.price, Decimal(string: "19.99"))
        XCTAssertEqual(product.type, .autoRenewable)
        XCTAssertEqual(product.subscription?.subscriptionPeriod.unit, .year)
        XCTAssertEqual(product.subscription?.subscriptionPeriod.value, 1)
        XCTAssertFalse(product.isFamilyShareable)

        var changes: [Bool] = []
        plans.onChange = { [weak plans] in changes.append(plans?.plan.isActive == true) }
        let bought = await plans.buy()
        XCTAssertEqual(bought, .bought)
        XCTAssertTrue(plans.plan.isActive)
        let first = try XCTUnwrap(plans.proof)
        XCTAssertEqual(first.signed.split(separator: ".").count, 3, "what the service checks")

        // Plus is something else and stays as it was.
        let plus = PlusStore(defaults: UserDefaults(suiteName: "LivePlanTests")!)
        await plus.refresh()
        XCTAssertFalse(plus.isUnlocked)

        try session.expireSubscription(productIdentifier: LivePlanStore.productID)
        try await wait(for: plans) { !$0.isActive }
        guard case .ended = plans.plan else { return XCTFail("\(plans.plan)") }
        XCTAssertEqual(changes.first, true)
        XCTAssertEqual(changes.last, false)

        let again = await plans.buy()
        XCTAssertEqual(again, .bought)
        XCTAssertTrue(plans.plan.isActive)
        XCTAssertNotEqual(plans.proof?.id, first.id)
    }

    func testARefundEndsItAtOnce() async throws {
        let plans = LivePlanStore(isOffered: true)
        await plans.loadProduct()
        _ = await plans.buy()
        let before = plans.proof
        let transaction = try XCTUnwrap(session.allTransactions().first)
        try session.refundTransaction(identifier: transaction.identifier)
        try await wait(for: plans) { $0 == .refunded }
        XCTAssertEqual(plans.plan, .refunded)
        XCTAssertNotEqual(plans.proof, before, "the service has to hear of it")
    }

    func testAnotherPhoneAndRestoreFindIt() async throws {
        _ = try await session.buyProduct(identifier: LivePlanStore.productID)
        let plans = LivePlanStore(isOffered: true)
        var result: PlusStore.RestoreResult?
        let done = expectation(description: "restored")
        Task { result = await plans.restore(); done.fulfill() }
        await fulfillment(of: [done], timeout: 30)
        XCTAssertEqual(result, .found)
        XCTAssertTrue(plans.plan.isActive)
    }

    func testCancellingKeepsItToTheEndOfTheYear() async throws {
        let plans = LivePlanStore(isOffered: true)
        await plans.loadProduct()
        _ = await plans.buy()
        let transaction = try XCTUnwrap(session.allTransactions().first)
        try session.disableAutoRenewForTransaction(identifier: transaction.identifier)
        try await wait(for: plans) { if case .active(_, renews: false) = $0 { true } else { false } }
        guard case .active(let until, let renews) = plans.plan else { return XCTFail("\(plans.plan)") }
        XCTAssertFalse(renews)
        XCTAssertGreaterThan(until, .now)
    }

    func testWithoutAServiceNothingIsForSale() async throws {
        _ = try await session.buyProduct(identifier: LivePlanStore.productID)
        let plans = LivePlanStore(isOffered: false)
        await plans.refresh()
        await plans.loadProduct()
        XCTAssertEqual(plans.plan, .none)
        XCTAssertNil(plans.product)
        XCTAssertEqual(LivePlanStore().isOffered, LiveService.address != nil, "for sale exactly when there is a service")
    }
}
