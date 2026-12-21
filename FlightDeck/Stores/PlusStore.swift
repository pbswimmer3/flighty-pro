import Foundation
import StoreKit

/// Flight Dash Plus: one non-consumable purchase, checked with StoreKit alone.
/// There is no account and no server to ask.
@MainActor
final class PlusStore: ObservableObject {
    static let productID = "com.personal.flightdeck.plus"
    /// Route comparisons anyone can make before the purchase screen appears.
    static let freeComparisons = 3

    enum PurchaseResult: Equatable { case bought, pending, cancelled, failed(String) }

    @Published private(set) var isUnlocked: Bool
    @Published private(set) var product: Product?
    @Published private(set) var isLoading = false
    /// Routes already compared. Looking at one again costs nothing.
    @Published private(set) var comparedRoutes: [String]

    private let defaults: UserDefaults
    private var updates: Task<Void, Never>?

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        // The last answer StoreKit gave, so a buyer opening the app offline
        // isn't locked out while it thinks. `refresh` corrects it.
        isUnlocked = SharedKeychain.string(for: .entitlement) == Self.productID
        comparedRoutes = defaults.stringArray(forKey: "comparedRoutes") ?? []
        // Purchases also arrive from elsewhere: another device, Family Sharing,
        // a parent's approval, a refund.
        updates = Task { [weak self] in
            for await update in Transaction.updates {
                if case .verified(let transaction) = update { await transaction.finish() }
                await self?.refresh()
            }
        }
        Task { await refresh() }
    }

    deinit { updates?.cancel() }

    func refresh() async {
        var owns = false
        for await entitlement in Transaction.currentEntitlements {
            if case .verified(let transaction) = entitlement, transaction.productID == Self.productID,
               transaction.revocationDate == nil { owns = true }
        }
        isUnlocked = owns
        SharedKeychain.set(owns ? Self.productID : nil, for: .entitlement)
    }

    func loadProduct() async {
        guard product == nil, !isLoading else { return }
        isLoading = true
        defer { isLoading = false }
        product = try? await Product.products(for: [Self.productID]).first
    }

    func buy() async -> PurchaseResult {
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

    /// Returns whether Plus was found.
    func restore() async -> Bool {
        try? await AppStore.sync()
        await refresh()
        return isUnlocked
    }

    // MARK: - Free comparisons

    var comparisonsLeft: Int { max(Self.freeComparisons - comparedRoutes.count, 0) }

    /// Whether this route may be shown, counting it if it's a new one.
    func useComparison(from: String, to: String) -> Bool {
        let route = "\(from)-\(to)"
        if isUnlocked || comparedRoutes.contains(route) { return true }
        guard comparisonsLeft > 0 else { return false }
        comparedRoutes.append(route)
        defaults.set(comparedRoutes, forKey: "comparedRoutes")
        return true
    }

    /// Apple's signed proof of purchase, for the hosted relay to check.
    static func signedEntitlement() async -> String? {
        for await entitlement in Transaction.currentEntitlements {
            if case .verified(let transaction) = entitlement, transaction.productID == productID {
                return entitlement.jwsRepresentation
            }
        }
        return nil
    }
}
