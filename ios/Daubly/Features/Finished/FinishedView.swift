import DaublyCore
import StoreKit
import SwiftUI

/// The finished picture: varnish sweeps over it once, then it hangs in its frame, ready to be shared.
struct FinishedView: View {
    let painting: Painting
    let art: CanvasArt
    /// True directly after the last stroke, false when a finished work is opened from the wall.
    let isFresh: Bool
    /// Set by the easel below this screen, which has to forget its finished progress.
    var onRestart: (() -> Void)?

    @Environment(\.requestReview) private var requestReview
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.modelContext) private var modelContext
    @Environment(Router.self) private var router
    @Environment(Store.self) private var store
    @Environment(Ads.self) private var ads
    @Environment(UserSettings.self) private var settings
    @State private var picture: UIImage?
    @State private var progress: PaintProgress?
    @State private var frame: FrameStyle = .oak
    @State private var sheen = false
    @State private var isHung = false
    @State private var hasStarted = false
    @State private var showsFilm = false
    @State private var shared: SharedFile?
    @State private var asksToStartOver = false
    @State private var sound = PaintSound()

    var body: some View {
        ZStack {
            StudioWall()
            VStack(spacing: 0) {
                bar
                framed
                details
                actions
            }
        }
        .task { await prepare() }
        .sheet(isPresented: $showsFilm) {
            if let progress { TimeLapseSheet(painting: painting, art: art, order: progress.order.map { Int($0) }, frame: frame) }
        }
        .sheet(item: $shared) { file in ShareSheet(items: file.items).presentationDetents([.medium, .large]) }
        .confirmationDialog("Paint it again from the start?", isPresented: $asksToStartOver, titleVisibility: .visible) {
            Button("Start over", role: .destructive) { startOver() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("The canvas becomes blank again. Share your finished picture first if you want to keep it.")
        }
    }

    private var bar: some View {
        HStack {
            CircleButton(icon: isFresh ? "close" : "back", label: isFresh ? "Close" : "Back", action: leave).accessibilityIdentifier("back")
            Spacer()
            Menu {
                Button(role: .destructive) { asksToStartOver = true } label: { Label("Start over", image: "icon_refresh") }
            } label: { CircleIcon(icon: "more") }
                .accessibilityLabel(Text("More"))
        }
        .padding(.horizontal, 14)
        .frame(height: 52)
    }

    private var framed: some View {
        FramedPicture(style: frame, ratio: painting.ratio) {
            ZStack {
                Theme.linen
                if let picture { Image(uiImage: picture).resizable().scaledToFill() }
                varnish
            }
        }
        .shadow(color: Color(red: 0.05, green: 0.08, blue: 0.2).opacity(0.36), radius: 22, x: 0, y: 18)
        .scaleEffect(isHung ? 1 : 1.05)
        .padding(.horizontal, 26)
        .padding(.vertical, 14)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("\(painting.title), finished"))
        .accessibilityIdentifier("finishedPicture")
    }

    /// One pass of glossy light from the upper left to the lower right.
    private var varnish: some View {
        GeometryReader { proxy in
            Image("varnish_sheen")
                .resizable()
                .frame(width: proxy.size.width * 1.4, height: proxy.size.height * 1.4)
                .offset(x: sheen ? proxy.size.width : -proxy.size.width * 1.5, y: -proxy.size.height * 0.2)
        }
        .clipped()
        .opacity(reduceMotion ? 0 : 1)
        .allowsHitTesting(false)
    }

    private var details: some View {
        VStack(spacing: 12) {
            Text(verbatim: painting.title)
                .displayFont(21, .bold, relativeTo: .title)
                .foregroundStyle(Theme.ink)
                .lineLimit(2)
                .minimumScaleFactor(0.7)
                .multilineTextAlignment(.center)
            HStack(spacing: 14) {
                Fact(icon: "regions", text: "\(painting.regionCount) areas")
                Fact(icon: "colours", text: "\(painting.colorCount) colors")
                if let seconds = progress?.seconds, seconds > 0 { Fact(icon: "clock", text: "\(Formats.duration(seconds)) painting") }
            }
            FramePicker(selection: $frame)
        }
        .padding(.horizontal, Theme.margin)
        .padding(.top, 6)
        .onChange(of: frame) { _, new in
            guard painting.frameRaw != new.rawValue else { return }
            painting.frameRaw = new.rawValue
            try? PaintingLibrary(context: modelContext).save()
        }
    }

    private var actions: some View {
        VStack(spacing: 14) {
            Button { showsFilm = true } label: { ButtonLabel(title: "Make the time-lapse", icon: "timelapse") }
                .buttonStyle(PrimaryButtonStyle())
                .disabled(progress == nil)
                .accessibilityIdentifier("timelapse")
            // Side by side where both words fit, below each other in longer languages.
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 12) { shareAndPrint }
                VStack(spacing: 12) { shareAndPrint }
            }
        }
        .padding(.horizontal, Theme.margin)
        .padding(.top, 16)
        .padding(.bottom, 14)
    }

    @ViewBuilder
    private var shareAndPrint: some View {
        Button(action: sharePicture) { ButtonLabel(title: "Share", icon: "share") }
            .buttonStyle(SecondaryButtonStyle())
            .disabled(picture == nil)
            .accessibilityLabel(Text("Share the picture"))
        Button { router.open(.printKit(painting.id)) } label: { ButtonLabel(title: "Print kit", icon: "print") }
            .buttonStyle(SecondaryButtonStyle())
            .accessibilityIdentifier("printKit")
    }

    // MARK: Life

    private func prepare() async {
        guard !hasStarted else { return }
        hasStarted = true
        frame = painting.frame
        let stored: PaintProgress = painting.loadProgress(for: art.canvas)
        progress = stored
        let art: CanvasArt = self.art
        var look = SurfacePainter.Look()
        look.brush = painting.brush
        let wanted: SurfacePainter.Look = look
        let made: CGImage? = await Task.detached(priority: .userInitiated) {
            SurfaceRenderer.picture(art, painted: stored.isPainted, look: wanted, longSide: 2000)
        }.value
        picture = made.map { UIImage(cgImage: $0) }
        withAnimation(reduceMotion ? nil : .spring(response: 0.6, dampingFraction: 0.75)) { isHung = true }
        guard isFresh else { return }
        sound.isOn = settings.soundOn
        sound.prepare()
        try? await Task.sleep(for: .milliseconds(350))
        sound.varnish()
        withAnimation(.easeInOut(duration: 1.5)) { sheen = true }
        try? await Task.sleep(for: .seconds(2.2))
        // Not on top of the film or the share sheet.
        guard !Task.isCancelled, !showsFilm, shared == nil, !asksToStartOver else { return }
        if ReviewPrompter().recordWinAndShouldAsk(threshold: 2) { requestReview() }
    }

    private func leave() {
        guard isFresh else {
            router.back()
            return
        }
        router.home()
        Task {
            try? await Task.sleep(for: .milliseconds(700))
            if router.creation == nil && router.path.isEmpty { ads.recordActionAndMaybeShowInterstitial() }
        }
    }

    private func sharePicture() {
        guard let picture else { return }
        shared = SharedFile(items: [picture])
    }

    private func startOver() {
        let library = PaintingLibrary(context: modelContext)
        Task {
            await library.startOver(painting, art: art)
            if let onRestart { onRestart() } else { router.path = [.easel(painting.id)] }
        }
    }
}

/// Four mouldings as little corners.
private struct FramePicker: View {
    @Binding var selection: FrameStyle

    var body: some View {
        HStack(spacing: 12) {
            ForEach(FrameStyle.allCases) { style in
                Button { selection = style } label: {
                    Image(style.imageName)
                        .resizable(capInsets: EdgeInsets(top: 24, leading: 24, bottom: 24, trailing: 24), resizingMode: .stretch)
                        .frame(width: 72, height: 72)
                        .background(Theme.linen.padding(12))
                        .scaleEffect(0.62)
                        .frame(width: 48, height: 48)
                        .overlay { RoundedRectangle(cornerRadius: 10, style: .continuous).stroke(selection == style ? Theme.cobalt : Color.clear, lineWidth: 3) }
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Text(style.title))
                .accessibilityAddTraits(selection == style ? .isSelected : [])
            }
        }
    }
}

extension FrameStyle {
    var title: LocalizedStringKey {
        switch self {
        case .oak: return "Oak frame"
        case .white: return "White frame"
        case .ink: return "Black frame"
        case .cobalt: return "Blue frame"
        }
    }

    /// Ready to be drawn at any size outside of SwiftUI.
    var resizableImage: UIImage? {
        UIImage(named: imageName)?.resizableImage(withCapInsets: UIEdgeInsets(top: 24, left: 24, bottom: 24, right: 24), resizingMode: .stretch)
    }
}
