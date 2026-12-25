import StoreKit
import SwiftUI

/// Pro in one honest screen: close button from the first second, live prices, the renewal rule in plain words.
struct PaywallView: View {
    enum Plan: Hashable { case yearly, monthly, lifetime }

    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(Store.self) private var store
    @State private var plan: Plan = .yearly
    @State private var isBuying = false
    @State private var notice: Notice?

    private struct Notice: Identifiable {
        let id = UUID()
        let title: LocalizedStringKey
        let message: String
    }

    var body: some View {
        // The close button is outside of the scroll view, so it always keeps clear of the status bar.
        GeometryReader { proxy in screen(height: proxy.size.height) }
            .background(Theme.wall.ignoresSafeArea())
            .task { if store.products.isEmpty { await store.loadProducts() } }
            .onChange(of: store.isPro) { _, isPro in
                if isPro { dismiss() }
            }
            .alert(item: $notice) { notice in
                Alert(title: Text(notice.title), message: Text(verbatim: notice.message))
            }
    }

    /// The picture gives way on short screens, so that the button with the price is visible without scrolling.
    private func screen(height: CGFloat) -> some View {
        ZStack(alignment: .topTrailing) {
            ScrollView {
                VStack(spacing: 0) {
                    heroPicture(height: min(290, max(150, 0.93 * height - 437)))
                    VStack(alignment: .leading, spacing: 15) {
                        Text("Every photo a painting")
                            .displayFont(26, .bold, relativeTo: .largeTitle)
                            .foregroundStyle(Theme.ink)
                            .accessibilityAddTraits(.isHeader)
                        benefits
                        plans
                        purchase
                    }
                    .padding(.horizontal, Theme.margin)
                    .padding(.bottom, 16)
                }
            }
            .ignoresSafeArea(edges: .top)
            CircleButton(icon: "close", label: "Close") { dismiss() }
                .padding(.trailing, 14)
                .padding(.top, 4)
                .accessibilityIdentifier("closePaywall")
        }
    }

    private func heroPicture(height: CGFloat) -> some View {
        ZStack {
            StudioWall()
            Image("illus_pro").resizable().scaledToFit().padding(.top, 30)
        }
        .frame(height: height)
        .clipped()
        .overlay {
            LinearGradient(
                stops: [.init(color: Theme.wall.opacity(0.7), location: 0), .init(color: Theme.wall.opacity(0), location: 0.3),
                        .init(color: Theme.wall.opacity(0), location: 0.6), .init(color: Theme.wall, location: 1)],
                startPoint: .top, endPoint: .bottom
            )
        }
        .accessibilityHidden(true)
    }

    private var benefits: some View {
        VStack(alignment: .leading, spacing: 5) {
            BenefitRow(icon: "photo_add", text: "As many of your photos as you like")
            BenefitRow(icon: "colours", text: "Up to 40 colors and the finest detail")
            BenefitRow(icon: "print", text: "Print kits for painting with real paint")
            BenefitRow(icon: "brush", text: "All four brushes, hints without a limit")
            BenefitRow(icon: "star", text: "No ads, no mark on your films")
        }
    }

    // MARK: Plans

    @ViewBuilder
    private var plans: some View {
        if store.products.isEmpty {
            VStack(spacing: 10) {
                if store.isLoading {
                    ProgressView()
                } else {
                    Text("The prices did not load. Check your connection.").font(.callout).foregroundStyle(Theme.inkSoft)
                    Button("Try again") { Task { await store.loadProducts() } }.buttonStyle(QuietButtonStyle())
                }
            }
            .frame(maxWidth: .infinity, minHeight: 140)
            .card()
        } else {
            VStack(spacing: 8) {
                if let product = store.yearly {
                    PlanRow(title: "Yearly", price: "\(product.displayPrice) per year", note: yearlyNote, isOn: plan == .yearly) { plan = .yearly }
                }
                if let product = store.monthly {
                    PlanRow(title: "Monthly", price: "\(product.displayPrice) per month", note: nil, isOn: plan == .monthly) { plan = .monthly }
                }
                if let product = store.lifetime {
                    PlanRow(title: "Lifetime", price: "\(product.displayPrice) once", note: nil, isOn: plan == .lifetime) { plan = .lifetime }
                }
            }
        }
    }

    private var yearlyNote: LocalizedStringKey? {
        if let days = store.trialDays { return "\(days) days free first" }
        if let monthly = store.yearlyPerMonthText { return "That is \(monthly) a month" }
        return nil
    }

    private var selected: Product? {
        switch plan {
        case .yearly: return store.yearly
        case .monthly: return store.monthly
        case .lifetime: return store.lifetime
        }
    }

    private var buttonTitle: LocalizedStringKey {
        guard let product = selected else { return "Continue" }
        switch plan {
        case .yearly:
            if let days = store.trialDays { return "Start \(days) days free" }
            return "Subscribe for \(product.displayPrice) per year"
        case .monthly: return "Subscribe for \(product.displayPrice) per month"
        case .lifetime: return "Buy once for \(product.displayPrice)"
        }
    }

    private var smallPrint: LocalizedStringKey {
        guard let product = selected else { return "Prices come from the App Store." }
        switch plan {
        case .yearly:
            if let days = store.trialDays {
                return "Free for \(days) days, then \(product.displayPrice) per year. Renews until cancelled. Cancel any time in your Apple account."
            }
            return "\(product.displayPrice) per year. Renews until cancelled. Cancel any time in your Apple account."
        case .monthly: return "\(product.displayPrice) per month. Renews until cancelled. Cancel any time in your Apple account."
        case .lifetime: return "One payment of \(product.displayPrice). No subscription, nothing renews."
        }
    }

    private var purchase: some View {
        VStack(spacing: 8) {
            Button { buy() } label: {
                if isBuying { ProgressView().tint(Theme.onCobalt) } else { ButtonLabel(title: buttonTitle) }
            }
            .buttonStyle(PrimaryButtonStyle())
            .disabled(isBuying || selected == nil)
            .accessibilityIdentifier("buy")
            Text(smallPrint)
                .font(.footnote)
                .foregroundStyle(Theme.ink)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
            // Long words stay on one line, a little smaller where they have to. Very large text wraps instead.
            HStack(spacing: typeSize.isAccessibilitySize ? 10 : 0) {
                Button("Restore") { restore() }
                Button("Terms") { openURL(AppConfig.termsURL) }
                Button("Privacy") { openURL(AppConfig.privacyURL) }
            }
            .buttonStyle(QuietButtonStyle())
            .lineLimit(typeSize.isAccessibilitySize ? nil : 1)
            .minimumScaleFactor(typeSize.isAccessibilitySize ? 1 : 0.75)
        }
        .frame(maxWidth: .infinity)
    }

    // MARK: Actions

    private func buy() {
        guard let product = selected else { return }
        isBuying = true
        Task {
            let outcome: Store.PurchaseOutcome = await store.purchase(product)
            isBuying = false
            switch outcome {
            case .success, .cancelled: break
            case .pending:
                notice = Notice(
                    title: "Waiting for approval", message: String(localized: "Pro unlocks as soon as the purchase is approved.")
                )
            case .failed(let reason): notice = Notice(title: "The purchase did not go through", message: reason)
            }
        }
    }

    private func restore() {
        Task {
            guard await !store.restore() else { return }
            notice = Notice(
                title: "Nothing to restore", message: String(localized: "There is no Daubly Pro purchase on this Apple account.")
            )
        }
    }
}

private struct BenefitRow: View {
    let icon: String
    let text: LocalizedStringKey

    var body: some View {
        HStack(spacing: 14) {
            Icon(icon, size: 24).foregroundStyle(Theme.link)
            Text(text).font(.callout).foregroundStyle(Theme.ink)
        }
        .accessibilityElement(children: .combine)
    }
}

private struct PlanRow: View {
    let title: LocalizedStringKey
    let price: LocalizedStringKey
    let note: LocalizedStringKey?
    let isOn: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 12) {
                ZStack {
                    Circle().fill(isOn ? Theme.cobalt : Color.clear)
                    Circle().strokeBorder(isOn ? Color.clear : Theme.line, lineWidth: 2)
                    if isOn { Icon("check", size: 15).foregroundStyle(Theme.onCobalt) }
                }
                .frame(width: 24, height: 24)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).displayFont(15, .semibold, relativeTo: .headline).foregroundStyle(Theme.ink)
                    if let note { Text(note).font(.footnote).fontWeight(.semibold).foregroundStyle(Theme.viridian) }
                }
                Spacer(minLength: 8)
                Text(price)
                    .font(.callout.weight(.semibold))
                    .foregroundStyle(Theme.ink)
                    .multilineTextAlignment(.trailing)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
            .frame(minHeight: 48)
            .background(Theme.surface, in: RoundedRectangle(cornerRadius: Theme.cardRadius, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: Theme.cardRadius, style: .continuous)
                    .strokeBorder(isOn ? Theme.cobalt : Theme.line, lineWidth: isOn ? 2.5 : 1)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}
