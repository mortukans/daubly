import DaublyCore
import SwiftUI

/// One screen that shows the whole idea with a real canvas. The visitor paints the first areas.
struct OnboardingView: View {
    /// Later steps are for the store pictures only.
    var firstStep: OnboardingModel.Step = .photo

    @Environment(UserSettings.self) private var settings
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var model = OnboardingModel()
    @State private var hasStarted = false
    /// 0 = photo, numbers and painting side by side, 1 = only the numbers are left.
    @State private var wipe: CGFloat = 0
    @State private var isWiping = false

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text(verbatim: "Daubly").displayFont(19, .bold, relativeTo: .title3).foregroundStyle(Theme.link)
                Spacer()
                if model.step != .finished {
                    Button("Skip") { settings.hasOnboarded = true }.buttonStyle(QuietButtonStyle()).accessibilityIdentifier("skip")
                }
            }
            .padding(.leading, Theme.margin)
            .padding(.trailing, 8)
            .frame(height: 52)
            stage
            words
            buttons
        }
        .studioWall()
        .task { await start() }
        .animation(.easeInOut(duration: 0.3), value: model.step)
    }

    // MARK: Picture

    private var stage: some View {
        let ratio: Double = model.picture?.ratio ?? 0.8
        return FramedPicture(style: .oak, ratio: ratio) {
            ZStack {
                Theme.linen
                if let art = model.art { OnboardingCanvas(model: model, art: art) }
                if model.step == .photo, let picture = model.picture { WelcomeBands(picture: picture, wipe: wipe) }
            }
        }
        .shadow(color: Color(red: 0.05, green: 0.08, blue: 0.2).opacity(0.34), radius: 20, x: 0, y: 16)
        .padding(.horizontal, 26)
        .padding(.vertical, 12)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("Example picture"))
        .accessibilityAction { model.paintNext() }
        .accessibilityIdentifier("onboardingCanvas")
    }

    // MARK: Words

    private var words: some View {
        VStack(spacing: 10) {
            Text(title)
                .displayFont(24, .bold, relativeTo: .title)
                .foregroundStyle(Theme.ink)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
            Text(message).font(.callout).lineSpacing(3).foregroundStyle(Theme.inkSoft).fixedSize(horizontal: false, vertical: true)
        }
        .multilineTextAlignment(.center)
        .padding(.horizontal, 28)
        .frame(minHeight: 128, alignment: .top)
        .id(model.step)
        .transition(.opacity)
    }

    private var title: LocalizedStringKey {
        switch model.step {
        case .photo: return "Your photo becomes a painting"
        case .paint: return "Tap the glowing areas"
        case .finished: return "That is all there is to it"
        }
    }

    private var message: LocalizedStringKey {
        switch model.step {
        case .photo: return "Daubly draws clean shapes and numbers from any picture. You bring the color."
        case .paint: return "Number \(model.paintNumber) is on your brush. Paint three areas."
        case .finished: return "Now with a photo you love. Close-ups of faces and pets work best."
        }
    }

    @ViewBuilder
    private var buttons: some View {
        VStack(spacing: 12) {
            switch model.step {
            case .photo:
                Button(action: tryIt) { ButtonLabel(title: "Try it", icon: "brush") }
                    .buttonStyle(PrimaryButtonStyle())
                    .disabled(model.art == nil || isWiping)
                    .accessibilityIdentifier("tryIt")
            case .paint:
                HStack(spacing: 10) {
                    ForEach(0 ..< OnboardingModel.wanted, id: \.self) { index in dab(isFilled: index < model.painted) }
                }
                .frame(height: 56)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(Text("Painted \(model.painted) of \(OnboardingModel.wanted)"))
            case .finished:
                PhotoPickerStart()
                Button("Look around first") { settings.hasOnboarded = true }
                    .buttonStyle(QuietButtonStyle())
                    .accessibilityIdentifier("lookAround")
            }
        }
        .padding(.horizontal, Theme.margin)
        .padding(.bottom, 14)
        .frame(minHeight: 120, alignment: model.step == .photo ? .bottom : .top)
    }

    private func dab(isFilled: Bool) -> some View {
        let paint: Color = model.paintColor.map { Color(cgColor: $0.cgColor) } ?? Theme.cobalt
        return Circle()
            .fill(isFilled ? paint : Color.clear)
            .overlay { Circle().strokeBorder(isFilled ? paint : Theme.inkSoft.opacity(0.5), lineWidth: 2.5) }
            .frame(width: 26, height: 26)
            .scaleEffect(isFilled ? 1.12 : 1)
            .animation(.spring(response: 0.3, dampingFraction: 0.6), value: isFilled)
    }

    private func start() async {
        guard !hasStarted else { return }
        hasStarted = true
        await model.load()
        if firstStep != .photo { model.startPainting(reduceMotion: true) }
        if firstStep == .finished { model.finishPicture() }
    }

    /// Photo and painting slide apart, the numbers stay, and the first color starts to glow.
    private func tryIt() {
        guard !isWiping else { return }
        isWiping = true
        withAnimation(reduceMotion ? nil : .easeInOut(duration: 1.2)) { wipe = 1 }
        Task {
            if !reduceMotion { try? await Task.sleep(for: .seconds(1.2)) }
            model.startPainting(reduceMotion: reduceMotion)
        }
    }
}

/// Canvas of the first minute: same engine as the easel, without zoom.
private struct OnboardingCanvas: UIViewRepresentable {
    let model: OnboardingModel
    let art: CanvasArt

    func makeUIView(context: Context) -> EaselCanvasView {
        let view = EaselCanvasView(art: art, painted: [Bool](repeating: false, count: art.canvas.regionCount), look: SurfacePainter.Look())
        view.allowsZoom = false
        model.attach(view)
        return view
    }

    func updateUIView(_ uiView: EaselCanvasView, context: Context) {}
}

/// Ends the onboarding with the photo picker instead of the empty wall.
private struct PhotoPickerStart: View {
    @Environment(UserSettings.self) private var settings
    @Environment(Router.self) private var router

    var body: some View {
        PhotoPickerButton(title: "Choose a photo")
            .onChange(of: router.creation?.id) { _, id in if id != nil { settings.hasOnboarded = true } }
    }
}
