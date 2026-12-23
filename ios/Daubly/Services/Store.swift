import Foundation
import StoreKit
import Observation

/// StoreKit 2 wrapper. One source of truth for "does this person have Pro?".
/// Every gate in the app reads `store.isPro` and nothing else.
@MainActor
@Observable
final class Store {
    enum PurchaseOutcome: Equatable { case success, cancelled, pending, failed(String) }

    private(set) var products: [Product] = []
    private(set) var isPro: Bool = false
    private(set) var activeProductID: String?
    private(set) var isLoading = false
    private(set) var loadFailed = false
    private(set) var trialEligible = false

    @ObservationIgnored private var updatesTask: Task<Void, Never>?
    @ObservationIgnored private let proCacheKey = "store.isPro.cache"

    init() {
        // Cached value avoids an ad flash for paying users at cold start; it is
        // overwritten by verified entitlements a moment later.
        isPro = UserDefaults.standard.bool(forKey: proCacheKey)
        updatesTask = Task { [weak self] in
            for await update in Transaction.updates {
                if case .verified(let transaction) = update {
                    await transaction.finish()
                }
                await self?.refreshEntitlements()
            }
        }
    }

    var monthly: Product? { product(AppConfig.ProductID.monthly) }
    var yearly: Product? { product(AppConfig.ProductID.yearly) }
    var lifetime: Product? { product(AppConfig.ProductID.lifetime) }

    private func product(_ id: String) -> Product? { products.first { $0.id == id } }

    func start() async {
        await refreshEntitlements()
        await loadProducts()
    }

    func loadProducts() async {
        guard !isLoading else { return }
        isLoading = true
        loadFailed = false
        defer { isLoading = false }
        do {
            products = try await Product.products(for: AppConfig.ProductID.all)
            loadFailed = products.isEmpty
            if let subscription = yearly?.subscription {
                let eligible = await subscription.isEligibleForIntroOffer
                trialEligible = eligible && subscription.introductoryOffer != nil
            }
        } catch {
            loadFailed = true
        }
    }

    func purchase(_ product: Product) async -> PurchaseOutcome {
        do {
            let result = try await product.purchase()
            switch result {
            case .success(let verification):
                guard case .verified(let transaction) = verification else {
                    return .failed(String(localized: "The App Store could not verify this purchase."))
                }
                await transaction.finish()
                await refreshEntitlements()
                return .success
            case .userCancelled:
                return .cancelled
            case .pending:
                return .pending
            @unknown default:
                return .cancelled
            }
        } catch {
            return .failed(error.localizedDescription)
        }
    }

    /// Returns true when a purchase was found and restored.
    func restore() async -> Bool {
        try? await AppStore.sync()
        await refreshEntitlements()
        return isPro
    }

    func refreshEntitlements() async {
        var found: String?
        for await entitlement in Transaction.currentEntitlements {
            guard case .verified(let transaction) = entitlement else { continue }
            guard AppConfig.ProductID.all.contains(transaction.productID) else { continue }
            guard transaction.revocationDate == nil else { continue }
            // Lifetime wins over a subscription that is still running.
            if found != AppConfig.ProductID.lifetime { found = transaction.productID }
        }
        activeProductID = found
        isPro = found != nil
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("-forcePro") { isPro = true }
        if ProcessInfo.processInfo.arguments.contains("-forceFree") { isPro = false }
        #endif
        UserDefaults.standard.set(isPro, forKey: proCacheKey)
    }

    // MARK: Paywall copy helpers (always derived from live StoreKit data)

    /// "€1.50 / month" style text for the yearly plan.
    var yearlyPerMonthText: String? {
        guard let yearly else { return nil }
        return (yearly.price / 12).formatted(yearly.priceFormatStyle)
    }

    /// Whole-percent saving of yearly against twelve monthly payments.
    var yearlySavingPercent: Int? {
        guard let yearly, let monthly, monthly.price > 0 else { return nil }
        let full = monthly.price * 12
        let ratio = NSDecimalNumber(decimal: (full - yearly.price) / full).doubleValue
        let percent = Int((ratio * 100).rounded(.down))
        return percent > 0 ? percent : nil
    }

    /// Length of the yearly free trial in days, or nil when there is none.
    var trialDays: Int? {
        guard trialEligible,
              let offer = yearly?.subscription?.introductoryOffer,
              offer.paymentMode == .freeTrial else { return nil }
        let count = offer.period.value * offer.periodCount
        switch offer.period.unit {
        case .day: return count
        case .week: return count * 7
        case .month: return count * 30
        case .year: return count * 365
        @unknown default: return nil
        }
    }
}
