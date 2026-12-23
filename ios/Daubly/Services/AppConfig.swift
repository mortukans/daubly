import Foundation

/// Every value that differs between test and production lives here.
enum AppConfig {
    static let appStoreID = "0000000000"              // TODO(owner): numeric Apple ID after the App Store Connect record exists
    static let supportEmail = "support@example.com"   // TODO(owner)
    static let privacyURL = URL(string: "https://example.com/daubly/privacy.html")!  // TODO(owner)
    static let termsURL = URL(string: "https://www.apple.com/legal/internet-services/itunes/dev/stdeula/")!

    enum ProductID {
        static let monthly = "com.daubly.app.pro.monthly"
        static let yearly = "com.daubly.app.pro.yearly"
        static let lifetime = "com.daubly.app.pro.lifetime"
        static let all = [monthly, yearly, lifetime]
    }

    /// Google's public TEST units. Release values come from the owner's AdMob account.
    enum AdUnit {
        #if DEBUG
        static let banner = "ca-app-pub-3940256099942544/2435281174"
        static let interstitial = "ca-app-pub-3940256099942544/4411468910"
        static let rewarded = "ca-app-pub-3940256099942544/1712485313"
        #else
        static let banner = "ca-app-pub-3940256099942544/2435281174"        // TODO(owner): production id
        static let interstitial = "ca-app-pub-3940256099942544/4411468910"  // TODO(owner): production id
        static let rewarded = "ca-app-pub-3940256099942544/1712485313"      // TODO(owner): production id
        #endif
    }

    enum AdRules {
        static let minimumLaunches = 3
        static let graceAfterInstall: TimeInterval = 24 * 3600
        /// One action is a finished picture or at least four minutes at the easel, so every one of them is a long pause.
        static let actionsBetweenInterstitials = 1
        static let minimumGap: TimeInterval = 240
        static let maxInterstitialsPerDay = 4
        /// Leaving the easel earlier than this never counts as an action.
        static let minimumEaselTime: TimeInterval = 240
    }
}
