import DaublyCore
import SwiftUI

/// The canvas in the making: painted, numbered or compared with the photo, with the three sliders below.
struct StudioView: View {
    enum Side: Hashable { case painted, numbers, photo }

    @Bindable var model: StudioModel
    let back: () -> Void
    var initialSide: Side = .painted

    @Environment(Router.self) private var router
    @Environment(Store.self) private var store
    @Environment(UserSettings.self) private var settings
    @Environment(\.modelContext) private var modelContext
    @State private var side: Side = .painted
    @State private var hasAppeared = false
    @State private var showsPaywall = false
    @State private var showsLimit = false
    @State private var showsProHint = false
    @State private var isSaving = false
    @State private var saveFailed = false
    @State private var offersPro = false
    @State private var saved: Painting?

    private var limits: PlanLimits { PlanLimits(isPro: store.isPro) }

    var body: some View {
        VStack(spacing: 0) {
            TitleBar(title: String(localized: "Make your canvas"), back: back)
            StudioPreview(model: model, side: side)
                .padding(.horizontal, Theme.margin)
                .padding(.vertical, 8)
            SidePicker(side: $side).padding(.horizontal, Theme.margin)
            facts
            controls
        }
        .onAppear {
            guard !hasAppeared else { return }
            hasAppeared = true
            side = initialSide
            model.startIfNeeded()
        }
        .fullScreenCover(isPresented: $showsPaywall) { PaywallView() }
        .sheet(isPresented: $showsLimit) { LimitSheet(kind: .photos, onUnlocked: save) }
        .fullScreenCover(isPresented: $offersPro, onDismiss: { finish() }) { PaywallView() }
        .alert("The canvas was not saved", isPresented: $saveFailed) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("There may be no free space left on this iPhone. Your settings are still here.")
        }
    }

    private var facts: some View {
        HStack(spacing: 6) {
            if model.failed {
                Text("This did not work.").foregroundStyle(Theme.ink)
                Button("Try again") { model.retry() }.buttonStyle(QuietButtonStyle())
            } else if let art = model.art, let minutes = model.minutes {
                Icon("regions", size: 18)
                Text("\(art.canvas.regionCount) areas")
                Spacer().frame(width: 10)
                Icon("clock", size: 18)
                Text("About \(minutes) min")
            } else {
                Text("Mixing your colors")
            }
        }
        .font(.footnote.weight(.medium).monospacedDigit())
        .foregroundStyle(Theme.inkSoft)
        .frame(minHeight: 40)
        .opacity(model.isWorking && model.art != nil ? 0.5 : 1)
        .accessibilityElement(children: .combine)
    }

    private var controls: some View {
        VStack(spacing: 14) {
            StudioSlider(icon: "colours", title: "Colors", valueText: String(Int(model.choice.colors)), value: $model.choice.colors, range: 8 ... 40, step: 1,
                         limit: store.isPro ? nil : Double(limits.maximumColors), onLimit: hintAtPro)
            StudioSlider(icon: "detail", title: "Detail", valueText: detailText, value: $model.choice.detail, range: 0 ... 1, step: 0.05,
                         limit: store.isPro ? nil : limits.maximumDetail, onLimit: hintAtPro)
            if model.hasEmphasis {
                StudioSlider(icon: "subject", title: "Calm background", valueText: Formats.percent(Int((model.choice.focus * 100).rounded())),
                             value: $model.choice.focus, range: 0 ... 1, step: 0.1, limit: nil, onLimit: {})
            }
            if showsProHint { proHint }
            Button(action: save) {
                if isSaving { ProgressView().tint(Theme.onCobalt) } else { ButtonLabel(title: "Start painting", icon: "brush") }
            }
            .buttonStyle(PrimaryButtonStyle())
            .disabled(model.art == nil || model.isWorking || isSaving)
            .accessibilityIdentifier("startPainting")
        }
        .padding(.horizontal, Theme.margin)
        .padding(.top, 16)
        .padding(.bottom, 14)
        .background {
            UnevenRoundedRectangle(topLeadingRadius: 26, topTrailingRadius: 26, style: .continuous).fill(Theme.surface).ignoresSafeArea(edges: .bottom)
        }
    }

    private var proHint: some View {
        Button { showsPaywall = true } label: {
            HStack(spacing: 8) {
                ProBadge()
                Text("Up to 40 colors and the finest detail").font(.footnote.weight(.medium)).foregroundStyle(Theme.ink)
                Spacer(minLength: 0)
                Icon("chevron", size: 16).foregroundStyle(Theme.inkSoft)
            }
            .padding(.horizontal, 12)
            .frame(minHeight: 44)
            .background(Theme.cadmium.opacity(0.2), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .transition(.opacity)
    }

    private var detailText: String {
        switch model.choice.detail {
        case ..<0.3: return String(localized: "Calm")
        case ..<0.7: return String(localized: "Balanced")
        default: return String(localized: "Fine")
        }
    }

    private func hintAtPro() { withAnimation(.easeOut(duration: 0.2)) { showsProHint = true } }

    // MARK: Saving

    private func save() {
        guard let art = model.art, !isSaving else { return }
        let library = PaintingLibrary(context: modelContext)
        guard limits.canAddPhoto(existing: library.photoCount(), extra: settings.extraPhotos) else {
            showsLimit = true
            return
        }
        isSaving = true
        Task {
            do {
                let title: String = String(localized: "Picture of \(Date().formatted(date: .abbreviated, time: .omitted))")
                saved = try await library.add(title: title, origin: .photo, art: art, photo: model.photo)
                if !store.isPro && !settings.hasSeenFirstOffer {
                    settings.hasSeenFirstOffer = true
                    offersPro = true
                } else {
                    finish()
                }
            } catch {
                isSaving = false
                saveFailed = true
            }
        }
    }

    private func finish() {
        guard let saved else { return }
        router.finishCreation(showing: saved.id)
    }
}

/// Picture in the middle of the studio.
struct StudioPreview: View {
    let model: StudioModel
    let side: StudioView.Side

    var body: some View {
        ZStack {
            Image(uiImage: picture)
                .resizable()
                .scaledToFit()
                .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
                .shadow(color: Color(red: 0.08, green: 0.12, blue: 0.3).opacity(0.24), radius: 14, x: 0, y: 10)
                .blur(radius: model.art == nil ? 5 : 0)
                .overlay { if model.isWorking { WorkingVeil(progress: model.progress) } }
                .accessibilityLabel(Text(label))
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .animation(.easeInOut(duration: 0.25), value: side)
    }

    private var picture: UIImage {
        switch side {
        case .painted: return model.preview ?? model.photoImage
        case .numbers: return model.numbered ?? model.photoImage
        case .photo: return model.photoImage
        }
    }

    private var label: LocalizedStringKey {
        switch side {
        case .painted: return "Your picture, painted"
        case .numbers: return "Your canvas with numbers"
        case .photo: return "Your photo"
        }
    }
}

/// Progress over the old preview: a stripe of cobalt that is painted from left to right.
private struct WorkingVeil: View {
    let progress: Double

    var body: some View {
        VStack {
            Spacer()
            GeometryReader { proxy in
                PaintedStripe().frame(width: max(8, proxy.size.width * CGFloat(progress)), height: 8).clipShape(Capsule())
            }
            .frame(height: 8)
            .background(Color.white.opacity(0.75), in: Capsule())
            .padding(14)
        }
        .animation(.linear(duration: 0.2), value: progress)
        .accessibilityElement()
        .accessibilityLabel(Text("Making the canvas"))
        .accessibilityValue(Text(verbatim: Formats.percent(Int(progress * 100))))
    }
}

/// Painted, numbers or photo.
private struct SidePicker: View {
    @Binding var side: StudioView.Side

    var body: some View {
        HStack(spacing: 0) {
            item(.painted, "Painted")
            item(.numbers, "Numbers")
            item(.photo, "Photo")
        }
        .padding(3)
        .background(Theme.surface, in: Capsule())
        .overlay { Capsule().strokeBorder(Theme.line, lineWidth: 1) }
    }

    private func item(_ value: StudioView.Side, _ title: LocalizedStringKey) -> some View {
        let isOn: Bool = value == side
        return Button { side = value } label: {
            Text(title)
                .font(.subheadline.weight(.semibold))
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
                .foregroundStyle(isOn ? Theme.onCobalt : Theme.inkSoft)
                .frame(maxWidth: .infinity, minHeight: 38)
                .background(isOn ? Theme.cobalt : Color.clear, in: Capsule())
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}

/// Icon, name, value and the slider below.
struct StudioSlider: View {
    let icon: String
    let title: LocalizedStringKey
    let valueText: String
    @Binding var value: Double
    let range: ClosedRange<Double>
    let step: Double
    let limit: Double?
    let onLimit: () -> Void

    var body: some View {
        VStack(spacing: 2) {
            HStack(spacing: 8) {
                Icon(icon, size: 22).foregroundStyle(Theme.link)
                Text(title).font(.subheadline.weight(.semibold)).foregroundStyle(Theme.ink)
                Spacer()
                Text(verbatim: valueText).font(.subheadline.weight(.semibold).monospacedDigit()).foregroundStyle(Theme.inkSoft)
            }
            .accessibilityHidden(true)
            PaintSlider(value: $value, range: range, step: step, limit: limit, onLimit: onLimit, label: title, valueText: valueText)
        }
    }
}
