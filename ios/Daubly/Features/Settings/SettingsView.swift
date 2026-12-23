import DaublyCore
import StoreKit
import SwiftUI

struct SettingsView: View {
    @Environment(Router.self) private var router
    @Environment(Store.self) private var store
    @Environment(Ads.self) private var ads
    @Environment(UserSettings.self) private var settings
    @Environment(\.openURL) private var openURL
    @State private var showsPaywall = false
    @State private var managesSubscription = false
    @State private var restoreText: LocalizedStringKey = "Restore purchases"
    @State private var showsRestoreResult = false

    var body: some View {
        VStack(spacing: 0) {
            TitleBar(title: String(localized: "Settings"), back: { router.back() })
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    proCard
                    painting
                    help
                    about
                    version
                }
                .padding(.horizontal, Theme.margin)
                .padding(.vertical, 10)
            }
        }
        .background(Theme.wall.ignoresSafeArea())
        .hidesSystemBar()
        .fullScreenCover(isPresented: $showsPaywall) { PaywallView() }
        .manageSubscriptionsSheet(isPresented: $managesSubscription)
        .alert(Text(restoreText), isPresented: $showsRestoreResult) { Button("OK", role: .cancel) {} }
    }

    private var hasLifetime: Bool { store.activeProductID == AppConfig.ProductID.lifetime }

    private var proCard: some View {
        Button {
            if !store.isPro { showsPaywall = true } else if !hasLifetime { managesSubscription = true }
        } label: {
            HStack(spacing: 14) {
                Icon("pro", size: 34)
                VStack(alignment: .leading, spacing: 3) {
                    Text(store.isPro ? "Daubly Pro is active" : "Daubly Pro").displayFont(16, .bold, relativeTo: .title3)
                    Text(store.isPro ? "Thank you for supporting a small studio" : "More photos, 40 colors, print kits, no ads").font(.footnote)
                }
                Spacer(minLength: 0)
                if !hasLifetime { Icon("chevron", size: 18) }
            }
            .foregroundStyle(Theme.deepInk)
            .multilineTextAlignment(.leading)
            .padding(.horizontal, 18)
            .frame(minHeight: 84)
            .background(Theme.cadmium.gradient, in: RoundedRectangle(cornerRadius: Theme.cardRadius, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("proCard")
    }

    private var painting: some View {
        @Bindable var settings = settings
        return SettingsGroup(title: "Painting") {
            SettingsMenu(icon: "left_hand", title: "Tools on the easel", value: handName(settings.leftHanded)) {
                Button { settings.leftHanded = false } label: { Text(verbatim: handName(false)) }
                Button { settings.leftHanded = true } label: { Text(verbatim: handName(true)) }
            }
            SettingsMenu(icon: "number_size", title: "Number size", value: numberName(settings.numberSize)) {
                ForEach(NumberSize.allCases) { size in Button { settings.numberSize = size } label: { Text(verbatim: numberName(size)) } }
            }
            SettingsSwitch(icon: "haptics", title: "Vibration", isOn: $settings.hapticsOn)
            SettingsSwitch(icon: settings.soundOn ? "sound" : "sound_off", title: "Brush sounds", isOn: $settings.soundOn)
        }
    }

    private var help: some View {
        @Bindable var settings = settings
        return VStack(alignment: .leading, spacing: 8) {
            SettingsGroup(title: "Seeing colors") {
                SettingsSwitch(icon: "pattern", title: "Helper patterns", isOn: $settings.helperPatterns)
            }
            Text("Areas of the chosen number get a pattern as well as a color. Helps when colors look alike to you.")
                .font(.footnote)
                .foregroundStyle(Theme.inkSoft)
                .padding(.horizontal, 4)
        }
    }

    private var about: some View {
        SettingsGroup(title: "About") {
            if ads.privacyOptionsRequired {
                action(icon: "privacy", title: "Privacy choices") { Task { await ads.presentPrivacyOptions() } }
            }
            action(icon: "privacy", title: "Privacy policy") { openURL(AppConfig.privacyURL) }
            action(icon: "terms", title: "Terms of use") { openURL(AppConfig.termsURL) }
            action(icon: "restore", title: "Restore purchases") { restore() }
            action(icon: "mail", title: "Help and contact") { writeMail() }
            if let url = Self.reviewURL { action(icon: "star", title: "Rate Daubly") { openURL(url) } }
        }
    }

    private var version: some View {
        let number: String = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0"
        return Text("Daubly \(number). Your photos are turned into canvases on this iPhone and are never uploaded.")
            .font(.footnote)
            .foregroundStyle(Theme.inkSoft)
            .padding(.horizontal, 4)
            .padding(.bottom, 24)
    }

    private func action(icon: String, title: LocalizedStringKey, run: @escaping () -> Void) -> some View {
        Button(action: run) { SettingsLine(icon: icon, title: title, value: nil, showsArrow: true) }.buttonStyle(.plain)
    }

    // MARK: Values

    private func handName(_ isLeft: Bool) -> String {
        isLeft ? String(localized: "On the left") : String(localized: "On the right")
    }

    private func numberName(_ size: NumberSize) -> String {
        switch size {
        case .small: return String(localized: "Small")
        case .normal: return String(localized: "Normal")
        case .large: return String(localized: "Large")
        }
    }

    // MARK: Actions

    /// Nil until the real App Store id is set in AppConfig.
    private static let reviewURL: URL? = AppConfig.appStoreID.contains { $0 != "0" }
        ? URL(string: "https://apps.apple.com/app/id\(AppConfig.appStoreID)?action=write-review") : nil

    private func restore() {
        Task {
            restoreText = await store.restore() ? "Daubly Pro is active again" : "No purchase found on this Apple account"
            showsRestoreResult = true
        }
    }

    private func writeMail() {
        var address = URLComponents()
        address.scheme = "mailto"
        address.path = AppConfig.supportEmail
        address.queryItems = [URLQueryItem(name: "subject", value: "Daubly")]
        if let url = address.url { openURL(url) }
    }
}

/// Title and a card with lines in it.
struct SettingsGroup<Content: View>: View {
    let title: LocalizedStringKey
    @ViewBuilder let content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title)
                .displayFont(13, .semibold, relativeTo: .subheadline)
                .foregroundStyle(Theme.inkSoft)
                .padding(.leading, 4)
                .accessibilityAddTraits(.isHeader)
            VStack(spacing: 0) { content() }.card()
        }
    }
}

struct SettingsLine: View {
    let icon: String
    let title: LocalizedStringKey
    let value: String?
    var showsArrow = false

    var body: some View {
        HStack(spacing: 12) {
            Icon(icon, size: 24).foregroundStyle(Theme.link)
            Text(title).font(.callout.weight(.medium)).foregroundStyle(Theme.ink).multilineTextAlignment(.leading)
            Spacer(minLength: 8)
            if let value { Text(verbatim: value).font(.callout).foregroundStyle(Theme.inkSoft) }
            if showsArrow { Icon("chevron", size: 16).foregroundStyle(Theme.inkSoft) }
        }
        .padding(.horizontal, 16)
        .frame(minHeight: 52)
        .overlay(alignment: .bottom) { Theme.line.frame(height: 0.5).padding(.leading, 52) }
        .contentShape(Rectangle())
    }
}

struct SettingsMenu<Items: View>: View {
    let icon: String
    let title: LocalizedStringKey
    let value: String
    @ViewBuilder let items: () -> Items

    var body: some View {
        Menu { items() } label: { SettingsLine(icon: icon, title: title, value: value, showsArrow: true) }.buttonStyle(.plain)
    }
}

struct SettingsSwitch: View {
    let icon: String
    let title: LocalizedStringKey
    @Binding var isOn: Bool

    var body: some View {
        Toggle(isOn: $isOn) {
            HStack(spacing: 12) {
                Icon(icon, size: 24).foregroundStyle(Theme.link)
                Text(title).font(.callout.weight(.medium)).foregroundStyle(Theme.ink)
            }
        }
        .tint(Theme.cobalt)
        .padding(.horizontal, 16)
        .frame(minHeight: 52)
        .overlay(alignment: .bottom) { Theme.line.frame(height: 0.5).padding(.leading, 52) }
    }
}
