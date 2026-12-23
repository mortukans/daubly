import Foundation

/// Pure decision logic for full-screen ads: easy to reason about, easy to test.
/// The numbers live in AppConfig.AdRules so they can be tuned in one place.
struct AdPolicy {
    var installDate: Date
    var launches: Int
    var actionsSinceLast: Int
    var lastShown: Date?
    var shownToday: Int

    func allowsInterstitial(now: Date, isPro: Bool) -> Bool {
        if isPro { return false }
        if launches < AppConfig.AdRules.minimumLaunches { return false }
        if now.timeIntervalSince(installDate) < AppConfig.AdRules.graceAfterInstall { return false }
        if actionsSinceLast < AppConfig.AdRules.actionsBetweenInterstitials { return false }
        if shownToday >= AppConfig.AdRules.maxInterstitialsPerDay { return false }
        if let lastShown, now.timeIntervalSince(lastShown) < AppConfig.AdRules.minimumGap { return false }
        return true
    }
}
