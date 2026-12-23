import DaublyCore
import SwiftUI

/// Painting. The canvas fills the screen, the paint box stands in front of it. No ads here, ever.
struct EaselView: View {
    let painting: Painting
    let art: CanvasArt

    @Environment(\.modelContext) private var modelContext
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(UserSettings.self) private var settings
    @Environment(Store.self) private var store
    @Environment(Ads.self) private var ads
    @Environment(Router.self) private var router
    @State private var model: EaselModel?
    @State private var showsHintOffer = false
    @State private var showsBrushes = false
    @State private var isDone = false

    var body: some View {
        ZStack {
            // A new model needs a new canvas, see `restart`.
            if let model { stage(model).task { await model.loadPhoto() }.id(ObjectIdentifier(model)) }
            // Beside the easel, not inside it: this screen needs the safe area.
            if isDone { FinishedView(painting: painting, art: art, isFresh: true, onRestart: restart).transition(.opacity) }
        }
        .studioWall()
        .toolbar(.hidden, for: .navigationBar)
        .background(SwipeBackBlocker().frame(width: 0, height: 0))
        .onAppear(perform: prepare)
        .onDisappear { leave() }
        .onChange(of: scenePhase) { _, phase in if phase != .active { model?.save() } }
        .onChange(of: model?.isFinished ?? false) { _, finished in if finished { finish() } }
        .onChange(of: settingsKey) { _, _ in configure() }
        .sheet(isPresented: $showsHintOffer) { LimitSheet(kind: .hints, onUnlocked: earnedHints) }
        .sheet(isPresented: $showsBrushes) { if let model { BrushSheet(model: model) } }
    }

    private func stage(_ model: EaselModel) -> some View {
        GeometryReader { proxy in
            let insets: EdgeInsets = proxy.safeAreaInsets
            easel(model, insets: insets)
                .frame(width: proxy.size.width + insets.leading + insets.trailing, height: proxy.size.height + insets.top + insets.bottom)
                .ignoresSafeArea()
        }
    }

    private func easel(_ model: EaselModel, insets: EdgeInsets) -> some View {
        let box: CGFloat = PaintBox.height + insets.bottom
        return ZStack {
            EaselCanvas(model: model, padding: EdgeInsets(top: insets.top + 64, leading: 14, bottom: box + 14, trailing: 14))
                .accessibilityElement()
                .accessibilityLabel(Text("Canvas"))
                .accessibilityValue(Text("\(model.progress.percent) percent painted"))
                .accessibilityHint(Text("Paints the next area of the selected color"))
                .accessibilityAction { model.paintNext() }
                .accessibilityIdentifier("canvas")
            // Keeps the clock readable when the canvas is under it.
            if model.isZoomed { topFade(insets.top) }
            VStack(spacing: 0) {
                EaselTopBar(title: painting.title, percent: model.progress.percent, back: { router.back() }, openPrintKit: { router.open(.printKit(painting.id)) })
                    .padding(.top, insets.top)
                Spacer(minLength: 0)
                HStack(alignment: .bottom) {
                    if !settings.leftHanded { Spacer() }
                    EaselTools(model: model, isPro: store.isPro, askForHints: { showsHintOffer = true }, showBrushes: { showsBrushes = true })
                    if settings.leftHanded { Spacer() }
                }
                .padding(.horizontal, 12)
                .padding(.bottom, 10)
                .overlay(alignment: .bottom) { EaselNote(note: model.note).padding(.bottom, 14) }
                PaintBox(model: model, bottomInset: insets.bottom)
            }
            if !settings.hasSeenEaselTips { EaselTips { settings.hasSeenEaselTips = true } }
        }
    }

    private func topFade(_ inset: CGFloat) -> some View {
        LinearGradient(stops: [.init(color: Theme.wall, location: 0.6), .init(color: Theme.wall.opacity(0), location: 1)], startPoint: .top, endPoint: .bottom)
            .frame(height: inset + 22)
            .frame(maxHeight: .infinity, alignment: .top)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
            .transition(.opacity)
    }

    // MARK: Life

    /// Runs again after a full-screen cover, so it only creates the model once.
    private func prepare() {
        if model == nil { model = EaselModel(painting: painting, art: art, library: PaintingLibrary(context: modelContext)) }
        configure()
        UIApplication.shared.isIdleTimerDisabled = true
        #if DEBUG
        if LaunchOptions.screen == "easelNumberDone" { finishNumberForPicture() }
        #endif
    }

    #if DEBUG
    /// Store picture of a closing lid: paints the rest of the chosen number once the canvas is drawn.
    private func finishNumberForPicture() {
        Task {
            try? await Task.sleep(for: .seconds(5))
            guard let model else { return }
            let color: Int = model.selected
            while model.left(color) > 0 { model.paintNext() }
        }
    }
    #endif

    private var settingsKey: [String] {
        ["\(settings.hapticsOn)", "\(settings.soundOn)", "\(settings.helperPatterns)", settings.numberSize.rawValue]
    }

    private func configure() {
        model?.configure(
            haptics: settings.hapticsOn, sound: settings.soundOn, patterns: settings.helperPatterns, numbers: settings.numberSize,
            reduceMotion: reduceMotion
        )
    }

    private func leave() {
        UIApplication.shared.isIdleTimerDisabled = false
        guard let model else { return }
        Task { await model.close() }
        // A cover on top also makes the easel disappear. Only a real goodbye counts.
        let stays: Bool = router.path.contains(.easel(painting.id))
        guard !stays, !isDone, model.visitSeconds >= AppConfig.AdRules.minimumEaselTime else { return }
        Task {
            // The gallery slides in first.
            try? await Task.sleep(for: .milliseconds(700))
            if router.creation == nil && router.path.isEmpty { ads.recordActionAndMaybeShowInterstitial() }
        }
    }

    private func finish() {
        Task {
            // One quiet look at the finished canvas before the varnish.
            model?.view?.zoomToFit(animated: !reduceMotion)
            try? await Task.sleep(for: .milliseconds(900))
            await model?.close()
            UIApplication.shared.isIdleTimerDisabled = false
            withAnimation(.easeInOut(duration: 0.6)) { isDone = true }
        }
    }

    /// "Start over" on the finished screen, which lies on top of this easel. The old model still holds the finished progress
    /// and would write it back when the painter leaves, so it is replaced.
    private func restart() {
        model = EaselModel(painting: painting, art: art, library: PaintingLibrary(context: modelContext))
        configure()
        UIApplication.shared.isIdleTimerDisabled = true
        withAnimation(.easeInOut(duration: 0.4)) { isDone = false }
    }

    private func earnedHints() {
        if !store.isPro { model?.earnHints() }
        model?.hint(unlimited: store.isPro)
    }
}

/// Back, title, how far the picture is, and the way to paper.
private struct EaselTopBar: View {
    let title: String
    let percent: Int
    let back: () -> Void
    let openPrintKit: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            CircleButton(icon: "back", label: "Back", action: back).accessibilityIdentifier("back")
            VStack(alignment: .leading, spacing: 5) {
                Text(verbatim: title).font(.subheadline.weight(.semibold)).foregroundStyle(Theme.ink).lineLimit(1)
                PaintProgressBar(fraction: Double(percent) / 100)
            }
            Text(verbatim: Formats.percent(percent))
                .displayFont(15, .semibold, relativeTo: .headline)
                .monospacedDigit()
                .foregroundStyle(Theme.ink)
                .accessibilityIdentifier("percent")
            CircleButton(icon: "print", label: "Print kit", action: openPrintKit).accessibilityIdentifier("printKit")
        }
        .padding(.horizontal, 6)
        .frame(height: 56)
        .background(Theme.surface.opacity(0.94), in: Capsule())
        .shadow(color: Color.black.opacity(0.12), radius: 8, x: 0, y: 3)
        .padding(.horizontal, 12)
    }
}

/// Hint, undo, brush, photo and "whole picture", stacked where the painting thumb is not.
private struct EaselTools: View {
    let model: EaselModel
    let isPro: Bool
    let askForHints: () -> Void
    let showBrushes: () -> Void

    var body: some View {
        VStack(spacing: 10) {
            if model.isZoomed {
                CircleButton(icon: "zoom_fit", label: "Show the whole picture") { model.view?.zoomToFit(animated: true) }
                    .transition(.scale.combined(with: .opacity))
            }
            if model.photo != nil { PhotoPeekButton(model: model) }
            CircleButton(icon: "brush", label: "Brushes", action: showBrushes)
            CircleButton(icon: "undo", label: "Undo") { model.undo() }
                .disabled(!model.canUndo)
                .opacity(model.canUndo ? 1 : 0.45)
            hintButton
        }
        .animation(.easeOut(duration: 0.18), value: model.isZoomed)
    }

    private var hintButton: some View {
        CircleButton(icon: "hint", label: "Hint", color: Theme.cobalt) {
            if !model.hint(unlimited: isPro) { askForHints() }
        }
        .overlay(alignment: .topTrailing) {
            if !isPro {
                Text(verbatim: "\(model.progress.hintsLeft)")
                    .font(.caption2.weight(.bold).monospacedDigit())
                    .foregroundStyle(Theme.deepInk)
                    .frame(minWidth: 18, minHeight: 18)
                    .background(Theme.cadmium, in: Circle())
                    .offset(x: 4, y: -4)
                    .accessibilityHidden(true)
            }
        }
        .accessibilityValue(isPro ? Text(verbatim: "") : Text("\(model.progress.hintsLeft) left"))
        .accessibilityIdentifier("hint")
    }
}

/// Shows the photo for as long as it is held.
private struct PhotoPeekButton: View {
    let model: EaselModel
    /// Falls back to false by itself, also when the system takes the touch away.
    @GestureState private var isHeld = false

    var body: some View {
        CircleIcon(icon: "eye")
            .scaleEffect(isHeld ? 0.92 : 1)
            .gesture(DragGesture(minimumDistance: 0).updating($isHeld) { _, held, _ in held = true })
            .onChange(of: isHeld) { _, held in model.showPhoto(held) }
            .onDisappear { model.showPhoto(false) }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text("Hold to see your photo"))
            .accessibilityAddTraits(.isButton)
            .accessibilityAction { showForAMoment() }
            .accessibilityIdentifier("photo")
    }

    /// For Voice Control and Switch Control, where nothing can be held.
    private func showForAMoment() {
        model.showPhoto(true)
        Task {
            try? await Task.sleep(for: .seconds(3))
            model.showPhoto(false)
        }
    }
}

/// Short message just above the paint box.
private struct EaselNote: View {
    let note: EaselModel.Note?

    var body: some View {
        ZStack {
            if let note {
                HStack(spacing: 8) {
                    if case .colorFinished = note { Icon("check", size: 16).foregroundStyle(Theme.cadmium) }
                    content(note)
                }
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Color.white)
                    .padding(.horizontal, 16)
                    .frame(minHeight: 38)
                    .background(Theme.deepInk.opacity(0.92), in: Capsule())
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(.easeOut(duration: 0.2), value: note)
        .allowsHitTesting(false)
    }

    private func content(_ note: EaselModel.Note) -> Text {
        switch note {
        case .otherNumber(let color): return Text("That is number \(color + 1)")
        case .noHintsLeft: return Text("No hints left")
        case .colorFinished(let color): return Text("Number \(color + 1) is done")
        }
    }
}

/// Three gestures, shown once.
private struct EaselTips: View {
    let close: () -> Void

    var body: some View {
        ZStack {
            Theme.deepInk.opacity(0.55).ignoresSafeArea()
            VStack(alignment: .leading, spacing: 18) {
                Text("How to paint").displayFont(20, .bold, relativeTo: .title2).foregroundStyle(Theme.ink)
                row("brush", "Tap an area with the chosen number, or drag over many at once.")
                row("hand", "Use two fingers to move and zoom.")
                row("eye", "Press and hold an area to pick its number.")
                Button(action: close) { ButtonLabel(title: "Start painting") }
                    .buttonStyle(PrimaryButtonStyle())
                    .accessibilityIdentifier("closeTips")
            }
            .padding(24)
            .card(radius: 26)
            .padding(28)
        }
        .accessibilityAddTraits(.isModal)
    }

    private func row(_ icon: String, _ text: LocalizedStringKey) -> some View {
        HStack(spacing: 14) {
            Icon(icon, size: 28).foregroundStyle(Theme.link)
            Text(text).font(.callout).foregroundStyle(Theme.ink)
        }
        .accessibilityElement(children: .combine)
    }
}
