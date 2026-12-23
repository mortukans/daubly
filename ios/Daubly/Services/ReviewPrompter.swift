import Foundation

/// Decides when to ask for an App Store rating. The view calls `requestReview()` when this returns true.
/// Asked only after real success moments, at most once per app version and 60 days apart.
struct ReviewPrompter {
    private let defaults = UserDefaults.standard
    private let winsKey = "review.wins"
    private let versionKey = "review.version"
    private let dateKey = "review.date"

    func recordWinAndShouldAsk(threshold: Int) -> Bool {
        let wins = defaults.integer(forKey: winsKey) + 1
        defaults.set(wins, forKey: winsKey)
        let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0"
        guard wins >= threshold, defaults.string(forKey: versionKey) != version else { return false }
        if let last = defaults.object(forKey: dateKey) as? Date,
           Date().timeIntervalSince(last) < 60 * 24 * 3600 { return false }
        defaults.set(version, forKey: versionKey)
        defaults.set(Date(), forKey: dateKey)
        return true
    }
}
