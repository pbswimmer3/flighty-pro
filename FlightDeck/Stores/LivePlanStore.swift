import Foundation
import StoreKit

/// Flight Dash Live: one yearly subscription, separate from Plus. Checked with
/// StoreKit here, and once more by the live service, which is what costs money.
@MainActor
final class LivePlanStore: ObservableObject {
    static let productID = "com.personal.flightdeck.live.yearly"

    enum Plan: Equatable {
        case none
        case active(until: Date, renews: Bool)
        case ended(Date)
        case refunded

        var isActive: Bool { if case .active = self { true } else { false } }
    }

    /// What the service is shown. `id` changes with every renewal and refund.
    struct Proof: Equatable {
        var id: String
        var signed: String
    }

    /// What the subscription page can offer right now.
    enum Shelf { case checking, unreachable, full, noPrice, forSale }

    /// Nobody should pay for something that can't be delivered today, nor be
    /// told that it can't while that is still being found out.
    static func shelf(isChecking: Bool, isReachable: Bool, isFull: Bool, hasProduct: Bool) -> Shelf {
        if isChecking { return .checking }
        if !isReachable { return .unreachable }
        if isFull { return .full }
        return hasProduct ? .forSale : .noPrice
    }

    @Published private(set) var plan = Plan.none
    @Published private(set) var product: Product?
    @Published private(set) var isLoading = false
    private(set) var proof: Proof?
    /// Whether the App Store has answered since the app was started, and
    /// everyone who has to know has been told.
    private(set) var isSettled = false

    /// Called when there is something new to show the service.
    var onChange: () async -> Void = {}

    /// Without a service there is nothing to sell, and StoreKit isn't asked.
    let isOffered: Bool
    private var updates: Task<Void, Never>?

    init(isOffered: Bool = LiveService.address != nil) {
        self.isOffered = isOffered
        guard isOffered else { return }
        // Renewals, refunds, and purchases approved or made elsewhere.
        updates = Task { [weak self] in
            for await update in Transaction.updates {
                guard case .verified(let transaction) = update, transaction.productID == Self.productID else { continue }
                await transaction.finish()
                await self?.refresh()
            }
        }
    }

    deinit { updates?.cancel() }

    /// Waits for the App Store's first answer, but not for long: it may not be
    /// within reach.
    func settled(within limit: Duration = .seconds(5)) async {
        guard isOffered, !isSettled else { return }
        Task { await refresh() }
        let end = ContinuousClock.now + limit
        while !isSettled, ContinuousClock.now < end, !Task.isCancelled { try? await Task.sleep(for: .milliseconds(50)) }
    }

    func refresh() async {
        guard isOffered else { return }
        await look()
        isSettled = true
    }

    /// Replaced in tests, by an App Store that takes its time.
    lazy var look: () async -> Void = { [weak self] in await self?.readTransactions() }

    private func readTransactions() async {
        var newest = await Transaction.latest(for: Self.productID)
        // Includes the days Apple allows for a failed payment to go through.
        for await entitlement in Transaction.currentEntitlements where entitlement.unsafePayloadValue.productID == Self.productID {
            newest = entitlement
        }
        guard case .verified(let transaction) = newest, let signed = newest?.jwsRepresentation else { return }
        let ends = transaction.expirationDate ?? .distantPast, wasActive = plan.isActive
        if transaction.revocationDate != nil { plan = .refunded }
        else if ends > .now { plan = .active(until: ends, renews: await renews(transaction)) }
        else { plan = .ended(ends) }

        let new = Proof(id: "\(transaction.id) \(ends.timeIntervalSince1970) \(transaction.revocationDate != nil)", signed: signed)
        // It can also run out while the app is open.
        guard new.id != proof?.id || plan.isActive != wasActive else { return }
        proof = new
        await onChange()
    }

    private func renews(_ transaction: Transaction) async -> Bool {
        guard let group = transaction.subscriptionGroupID,
              let status = try? await Product.SubscriptionInfo.status(for: group).first,
              case .verified(let renewal) = status.renewalInfo else { return true }
        return renewal.willAutoRenew
    }

    func loadProduct() async {
        guard isOffered, product == nil, !isLoading else { return }
        isLoading = true
        defer { isLoading = false }
        product = try? await Product.products(for: [Self.productID]).first
    }

    func buy() async -> PlusStore.PurchaseResult {
        guard let product else { return .failed("The App Store can't be reached right now. Nothing was charged.") }
        do {
            switch try await product.purchase() {
            case .success(.verified(let transaction)):
                await transaction.finish()
                await refresh()
                return .bought
            case .success(.unverified): return .failed("The App Store couldn't confirm this purchase.")
            case .pending: return .pending
            case .userCancelled: return .cancelled
            @unknown default: return .cancelled
            }
        } catch {
            return .failed(error.localizedDescription)
        }
    }

    func restore() async -> PlusStore.RestoreResult {
        var otherwise = PlusStore.RestoreResult.notFound
        do { try await AppStore.sync() }
        catch StoreKitError.userCancelled { otherwise = .cancelled }
        catch { otherwise = .failed }
        await refresh()
        return plan.isActive ? .found : otherwise
    }
}
