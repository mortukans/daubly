import SwiftData
import SwiftUI

/// Shown when a free limit is reached. Equal ways out: Pro, one rewarded ad, or making room.
struct LimitSheet: View {
    enum Kind { case photos, print, hints }

    let kind: Kind
    /// Runs after something was earned, or Pro was bought.
    let onUnlocked: () -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(Store.self) private var store
    @Environment(Ads.self) private var ads
    @Environment(UserSettings.self) private var settings
    @Environment(\.modelContext) private var modelContext
    @State private var showsPaywall = false
    @State private var showsList = false
    @State private var isLoadingAd = false
    @State private var adIsMissing = false
    @State private var isOpen = true

    var body: some View {
        ScrollView {
            VStack(spacing: 14) {
                Image(kind == .print ? "illus_print" : "illus_limit")
                    .resizable()
                    .scaledToFit()
                    .frame(maxWidth: 260, maxHeight: 210)
                    .padding(.top, 34)
                    .accessibilityHidden(true)
                Text(title)
                    .displayFont(21, .bold, relativeTo: .title)
                    .foregroundStyle(Theme.ink)
                    .accessibilityAddTraits(.isHeader)
                Text(message).font(.callout).lineSpacing(2).foregroundStyle(Theme.inkSoft).padding(.horizontal, 8)
                buttons.padding(.top, 10)
            }
            .multilineTextAlignment(.center)
            .padding(.horizontal, Theme.margin)
            .padding(.bottom, 20)
        }
        .scrollBounceBehavior(.basedOnSize)
        .background(Theme.wall.ignoresSafeArea())
        .overlay(alignment: .topTrailing) { CircleButton(icon: "close", label: "Close") { dismiss() }.padding(16) }
        .onAppear { isOpen = true }
        .onDisappear { isOpen = false }
        .presentationDetents([.height(600), .large])
        .presentationCornerRadius(26)
        .fullScreenCover(isPresented: $showsPaywall, onDismiss: { if store.isPro { unlock() } }) { PaywallView() }
        .sheet(isPresented: $showsList, onDismiss: continueWithRoom) { ManagePaintingsView() }
        .alert("No ad available right now", isPresented: $adIsMissing) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("Check your connection and try again in a minute.")
        }
    }

    private var title: LocalizedStringKey {
        switch kind {
        case .photos: return "Your \(PlanLimits.freePhotos + settings.extraPhotos) free photos are used"
        case .print: return "Print kits are part of Pro"
        case .hints: return "No hints left"
        }
    }

    private var message: LocalizedStringKey {
        switch kind {
        case .photos: return "Delete a picture you no longer need, watch one ad for another photo, or paint without a limit with Pro."
        case .print: return "Watch one ad to print this picture, or print as often as you like with Pro."
        case .hints: return "Watch one ad for 5 more in this picture, or get them without a limit with Pro."
        }
    }

    private var adTitle: LocalizedStringKey {
        switch kind {
        case .photos: return "Watch an ad for 1 photo"
        case .print: return "Watch an ad for 1 print kit"
        case .hints: return "Watch an ad for 5 hints"
        }
    }

    private var buttons: some View {
        VStack(spacing: 12) {
            Button { showsPaywall = true } label: { ButtonLabel(title: "See Pro", icon: "pro") }
                .buttonStyle(PrimaryButtonStyle())
                .padding(.bottom, 4)
            WayOut(icon: "play", title: adTitle, isBusy: isLoadingAd) { watchAd() }.disabled(isLoadingAd)
            if kind == .photos { WayOut(icon: "trash", title: "Choose pictures to delete", isBusy: false) { showsList = true } }
        }
    }

    private func watchAd() {
        isLoadingAd = true
        Task {
            var wasThere = false
            let earned: Bool = await ads.showRewarded(isWanted: {
                wasThere = true
                return isOpen && !showsPaywall && !showsList
            })
            isLoadingAd = false
            guard earned else {
                // An ad that was there but gave no reward was closed early. That needs no message about the connection.
                adIsMissing = !wasThere && isOpen && !showsPaywall && !showsList
                return
            }
            switch kind {
            case .photos: settings.extraPhotos += 1
            case .print: settings.printCredits += 1
            case .hints: break
            }
            unlock()
        }
    }

    /// Goes on by itself when a picture was deleted and there is room again.
    private func continueWithRoom() {
        let count: Int = PaintingLibrary(context: modelContext).photoCount()
        if PlanLimits(isPro: store.isPro).canAddPhoto(existing: count, extra: settings.extraPhotos) { unlock() }
    }

    private func unlock() {
        dismiss()
        // The sheet has to be gone before the caller presents anything else.
        Task {
            try? await Task.sleep(for: .milliseconds(450))
            onUnlocked()
        }
    }
}

/// A white row with an icon, as large as the other choices.
private struct WayOut: View {
    let icon: String
    let title: LocalizedStringKey
    let isBusy: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 14) {
                Icon(icon, size: 24).foregroundStyle(Theme.link)
                Text(title).font(.callout.weight(.semibold)).foregroundStyle(Theme.ink).multilineTextAlignment(.leading)
                Spacer(minLength: 8)
                if isBusy { ProgressView() } else { Icon("chevron", size: 18).foregroundStyle(Theme.inkSoft) }
            }
            .padding(.horizontal, 16)
            .frame(maxWidth: .infinity, minHeight: 58)
            .card()
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

/// Plain list to make room without leaving the studio.
struct ManagePaintingsView: View {
    @Query(sort: \Painting.createdAt, order: .reverse) private var paintings: [Painting]
    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss

    /// Written out, because the private query would make the automatic initialiser private.
    init() {}

    private var photos: [Painting] { paintings.filter { $0.origin == .photo } }

    var body: some View {
        VStack(spacing: 0) {
            TitleBar(title: String(localized: "Your photos"), backIcon: "close", back: { dismiss() }).padding(.top, 14)
            ScrollView {
                VStack(spacing: 12) {
                    ForEach(photos) { painting in ManageRow(painting: painting) { PaintingLibrary(context: modelContext).delete(painting) } }
                    if photos.isEmpty {
                        Text("There is room for new photos again.").font(.callout).foregroundStyle(Theme.inkSoft).padding(.top, 40)
                    }
                }
                .padding(Theme.margin)
            }
        }
        .background(Theme.wall.ignoresSafeArea())
        .presentationCornerRadius(26)
    }
}

private struct ManageRow: View {
    let painting: Painting
    let delete: () -> Void
    @State private var isAsking = false

    var body: some View {
        HStack(spacing: 12) {
            StoredPicture(data: painting.thumbnailData)
                .frame(width: 56, height: 56)
                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: painting.title).font(.subheadline.weight(.semibold)).foregroundStyle(Theme.ink).lineLimit(1)
                Text(verbatim: Formats.percent(painting.percent)).font(.footnote).foregroundStyle(Theme.inkSoft)
            }
            Spacer(minLength: 0)
            Button("Delete") { isAsking = true }.buttonStyle(QuietButtonStyle())
        }
        .padding(10)
        .card()
        .confirmationDialog("Delete this picture?", isPresented: $isAsking, titleVisibility: .visible) {
            Button("Delete", role: .destructive) {
                // The row is still on screen while the dialog closes.
                Task {
                    try? await Task.sleep(for: .milliseconds(350))
                    delete()
                }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("The canvas and everything you painted on it are removed. The photo in your library stays.")
        }
    }
}
