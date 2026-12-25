import SwiftUI
import UIKit
import Observation
import AppTrackingTransparency
#if canImport(GoogleMobileAds)
import GoogleMobileAds
#endif
#if canImport(UserMessagingPlatform)
import UserMessagingPlatform
#endif

/// All advertising goes through this type.
/// Order at launch: Google consent form (EEA/UK/CH) -> Apple tracking prompt -> SDK start -> preload.
/// Written for Google Mobile Ads SDK 13.x (Swift names without the GAD prefix).
@MainActor
@Observable
final class Ads: NSObject {
    private(set) var canShowAds = false
    private(set) var privacyOptionsRequired = false
    private(set) var rewardedReady = false

    @ObservationIgnored private var didStart = false
    @ObservationIgnored private var isStarting = false
    @ObservationIgnored private var isPro = false
    @ObservationIgnored private let defaults = UserDefaults.standard
    @ObservationIgnored private var onDismiss: (() -> Void)?

    #if canImport(GoogleMobileAds)
    @ObservationIgnored private var interstitial: InterstitialAd?
    @ObservationIgnored private var rewarded: RewardedAd?
    #endif

    private enum Key {
        static let install = "ads.installDate"
        static let launches = "ads.launches"
        static let actions = "ads.actions"
        static let last = "ads.lastInterstitial"
        static let day = "ads.day"
        static let today = "ads.shownToday"
    }

    override init() {
        super.init()
        if defaults.object(forKey: Key.install) == nil { defaults.set(Date(), forKey: Key.install) }
        defaults.set(defaults.integer(forKey: Key.launches) + 1, forKey: Key.launches)
    }

    /// Ads are off for UI tests and store screenshots.
    static var isDisabledByLaunchArgument: Bool {
        ProcessInfo.processInfo.arguments.contains("-noAds")
    }

    // MARK: Start-up

    /// Call after onboarding is finished, never on top of it.
    func start(isPro: Bool) async {
        self.isPro = isPro
        guard !isPro, !Self.isDisabledByLaunchArgument, !didStart, !isStarting else { return }
        isStarting = true
        defer { isStarting = false }
        await gatherConsent()
        #if canImport(UserMessagingPlatform)
        guard ConsentInformation.shared.canRequestAds else { return }
        #endif
        await requestTrackingIfNeeded()
        didStart = true
        #if canImport(GoogleMobileAds)
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            MobileAds.shared.start { _ in continuation.resume() }
        }
        canShowAds = true
        await loadInterstitial()
        await loadRewarded()
        #endif
    }

    /// Call whenever the Pro state changes.
    func update(isPro: Bool) {
        self.isPro = isPro
        if isPro { canShowAds = false } else if didStart { canShowAds = true }
    }

    private func gatherConsent() async {
        #if canImport(UserMessagingPlatform)
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            ConsentInformation.shared.requestConsentInfoUpdate(with: RequestParameters()) { _ in
                continuation.resume()
            }
        }
        if let controller = Self.topController() {
            try? await ConsentForm.loadAndPresentIfRequired(from: controller)
        }
        privacyOptionsRequired = ConsentInformation.shared.privacyOptionsRequirementStatus == .required
        #endif
    }

    private func requestTrackingIfNeeded() async {
        guard ATTrackingManager.trackingAuthorizationStatus == .notDetermined else { return }
        // The system drops the prompt when the scene is not active yet.
        try? await Task.sleep(for: .milliseconds(600))
        _ = await ATTrackingManager.requestTrackingAuthorization()
    }

    /// Settings > Privacy choices. Required for EEA/UK/CH users.
    func presentPrivacyOptions() async {
        #if canImport(UserMessagingPlatform)
        guard let controller = Self.topController() else { return }
        try? await ConsentForm.presentPrivacyOptionsForm(from: controller)
        #endif
    }

    // MARK: Interstitial

    /// Call at a natural pause (entry saved, export finished). Runs `then` exactly once,
    /// after the ad closes or straight away when no ad is due.
    func recordActionAndMaybeShowInterstitial(then: @escaping () -> Void = {}) {
        defaults.set(defaults.integer(forKey: Key.actions) + 1, forKey: Key.actions)
        #if canImport(GoogleMobileAds)
        guard canShowAds, currentPolicy().allowsInterstitial(now: Date(), isPro: isPro),
              let ad = interstitial, let controller = Self.topController() else {
            // A load that failed earlier (no network, no fill) gets another chance here.
            if canShowAds && interstitial == nil { Task { await loadInterstitial() } }
            then()
            return
        }
        interstitial = nil
        onDismiss = then
        ad.fullScreenContentDelegate = self
        ad.present(from: controller)
        defaults.set(0, forKey: Key.actions)
        defaults.set(Date(), forKey: Key.last)
        defaults.set(shownToday() + 1, forKey: Key.today)
        defaults.set(Self.dayStamp(), forKey: Key.day)
        #else
        then()
        #endif
    }

    private func currentPolicy() -> AdPolicy {
        AdPolicy(
            installDate: defaults.object(forKey: Key.install) as? Date ?? Date(),
            launches: defaults.integer(forKey: Key.launches),
            actionsSinceLast: defaults.integer(forKey: Key.actions),
            lastShown: defaults.object(forKey: Key.last) as? Date,
            shownToday: shownToday()
        )
    }

    private func shownToday() -> Int {
        defaults.string(forKey: Key.day) == Self.dayStamp() ? defaults.integer(forKey: Key.today) : 0
    }

    private static func dayStamp() -> String {
        let parts = Calendar.current.dateComponents([.year, .month, .day], from: Date())
        return "\(parts.year ?? 0)-\(parts.month ?? 0)-\(parts.day ?? 0)"
    }

    #if canImport(GoogleMobileAds)
    private func loadInterstitial() async {
        guard canShowAds, interstitial == nil else { return }
        interstitial = try? await InterstitialAd.load(with: AppConfig.AdUnit.interstitial, request: Request())
    }

    private func loadRewarded() async {
        guard canShowAds, rewarded == nil else { return }
        rewarded = try? await RewardedAd.load(with: AppConfig.AdUnit.rewarded, request: Request())
        rewardedReady = rewarded != nil
    }
    #endif

    // MARK: Rewarded

    /// Shows a rewarded ad. Returns true only when the reward was earned.
    /// Changed from the shared kit: loading can take seconds. `isWanted` is asked right before a loaded ad opens,
    /// so that it never lands on the easel after its sheet was closed. The loaded ad stays for the next time.
    func showRewarded(isWanted: () -> Bool = { true }) async -> Bool {
        #if canImport(GoogleMobileAds)
        // Without a connection at launch nothing was started, and "try again in a minute" would never help.
        if !didStart { await start(isPro: isPro) }
        if rewarded == nil { await loadRewarded() }
        guard let ad = rewarded, isWanted(), let controller = Self.topController() else { return false }
        rewarded = nil
        rewardedReady = false
        var earned = false
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            onDismiss = { continuation.resume() }
            ad.fullScreenContentDelegate = self
            ad.present(from: controller) { earned = true }
        }
        Task { await loadRewarded() }
        return earned
        #else
        return false
        #endif
    }

    // MARK: Helpers

    static func topController() -> UIViewController? {
        let scene = UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .first { $0.activationState == .foregroundActive }
        var top = scene?.windows.first { $0.isKeyWindow }?.rootViewController
        while let presented = top?.presentedViewController, !presented.isBeingDismissed { top = presented }
        return top
    }

    private func finishFullScreen() {
        let completion = onDismiss
        onDismiss = nil
        completion?()
        #if canImport(GoogleMobileAds)
        Task { await loadInterstitial() }
        #endif
    }
}

#if canImport(GoogleMobileAds)
extension Ads: FullScreenContentDelegate {
    func adDidDismissFullScreenContent(_ ad: FullScreenPresentingAd) { finishFullScreen() }
    func ad(_ ad: FullScreenPresentingAd, didFailToPresentFullScreenContentWithError error: Error) {
        finishFullScreen()
    }
}
#endif

// MARK: - Banner

/// Drop-in banner. Never appears for Pro users. Changed from the shared kit: the full height is reserved before the ad
/// arrives, so a late ad never pushes a button away from under a finger. Without an ad the space closes until `round` changes.
struct AdBanner: View {
    @Environment(Ads.self) private var ads
    @Environment(Store.self) private var store
    /// Raise this when the screen comes back, to try again after a failure.
    var round: Int = 0
    @State private var loadedHeight: CGFloat = 0
    @State private var failedRound: Int = -1

    #if canImport(GoogleMobileAds)
    private static var expectedHeight: CGFloat {
        max(1, largeAnchoredAdaptiveBanner(width: UIScreen.main.bounds.width).size.height)
    }
    #endif

    var body: some View {
        #if canImport(GoogleMobileAds)
        if ads.canShowAds && !store.isPro && failedRound != round {
            GeometryReader { proxy in
                if proxy.size.width > 0 {
                    BannerRepresentable(width: proxy.size.width, loadedHeight: $loadedHeight, onFailure: { failedRound = round })
                        .id(Int(proxy.size.width))
                }
            }
            .frame(height: loadedHeight > 0 ? loadedHeight : Self.expectedHeight)
            .opacity(loadedHeight > 0 ? 1 : 0)
            .accessibilityLabel(Text("Advertisement"))
        }
        #else
        EmptyView()
        #endif
    }
}

#if canImport(GoogleMobileAds)
private struct BannerRepresentable: UIViewRepresentable {
    let width: CGFloat
    @Binding var loadedHeight: CGFloat
    let onFailure: () -> Void

    func makeCoordinator() -> Coordinator { Coordinator(loadedHeight: $loadedHeight, onFailure: onFailure) }

    func makeUIView(context: Context) -> BannerView {
        let banner = BannerView(adSize: largeAnchoredAdaptiveBanner(width: width))
        banner.adUnitID = AppConfig.AdUnit.banner
        banner.rootViewController = Ads.topController()
        banner.delegate = context.coordinator
        banner.load(Request())
        return banner
    }

    func updateUIView(_ uiView: BannerView, context: Context) {}

    final class Coordinator: NSObject, BannerViewDelegate {
        private let loadedHeight: Binding<CGFloat>
        private let onFailure: () -> Void

        init(loadedHeight: Binding<CGFloat>, onFailure: @escaping () -> Void) {
            self.loadedHeight = loadedHeight
            self.onFailure = onFailure
        }

        func bannerViewDidReceiveAd(_ bannerView: BannerView) {
            loadedHeight.wrappedValue = bannerView.adSize.size.height
        }
        func bannerView(_ bannerView: BannerView, didFailToReceiveAdWithError error: Error) {
            // A failed refresh keeps the ad that is already there.
            if loadedHeight.wrappedValue == 0 { onFailure() }
        }
    }
}
#endif
