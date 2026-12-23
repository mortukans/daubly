import DaublyCore
import SwiftData
import SwiftUI

#if DEBUG
/// Works in progress for UI tests and store pictures, from bundled canvases only. "Biscuit" and "Nora" are the designer's demo names.
@MainActor
enum DemoData {
    static func fill(_ context: ModelContext) async {
        if LaunchOptions.screen == "empty" { return }
        let existing: Int = (try? context.fetchCount(FetchDescriptor<Painting>())) ?? 0
        guard existing == 0 else { return }
        switch LaunchOptions.screen {
        case "finished": await add("sailboat", title: nil, share: 1, frame: .white, context: context)
        case "printKit": await add("lemon_branch", title: nil, share: 1, frame: .oak, context: context)
        case "easel": await add(BuiltInPictures.first?.id ?? "", title: "Biscuit", share: 0.45, frame: .cobalt, context: context)
        case "easelNumberDone": await add(BuiltInPictures.first?.id ?? "", title: "Biscuit", share: 0.6, frame: .cobalt, context: context)
        case "easelPatterns": await add("harbour_dusk", title: nil, share: 0.4, frame: .oak, context: context)
        default:
            await add("demo_portrait", title: "Nora", share: 1, frame: .oak, context: context)
            await add(BuiltInPictures.first?.id ?? "", title: "Biscuit", share: 0.62, frame: .cobalt, context: context)
        }
    }

    private static func add(_ id: String, title: String?, share: Double, frame: FrameStyle, context: ModelContext) async {
        let library = PaintingLibrary(context: context)
        let loaded: CanvasArt? = await Task.detached(priority: .userInitiated) { () -> CanvasArt? in
            guard let url = Bundle.main.url(forResource: id, withExtension: "daubly"), let data = try? Data(contentsOf: url),
                  let canvas = try? CanvasCoding.decode(data) else { return nil }
            return CanvasArt(canvas)
        }.value
        guard let art = loaded, let painting = try? await library.add(title: title ?? BuiltInPictures.picture(id: id)?.title ?? id, origin: .builtIn, builtInID: id, art: art, photo: nil) else { return }
        var progress = PaintProgress(canvas: art.canvas)
        // Colour after colour, light ones first, as most people paint.
        let order: [Int] = art.canvas.regionsByColor.flatMap { $0 }
        for region in order.prefix(Int(Double(order.count) * share)) { progress.paint(region) }
        progress.seconds = Double(progress.paintedCount) * 1.9
        painting.frameRaw = frame.rawValue
        painting.store(progress)
        painting.selectedColor = progress.nextOpenColor(after: -1) ?? 0
        await library.refreshThumbnail(of: painting, art: art, painted: progress.isPainted)
    }
}
#endif

/// Opens one screen directly: `-screen easel`. Used by the screenshot tests, does nothing in release builds.
struct DebugScreen: View {
    let name: String

    var body: some View {
        #if DEBUG
        DebugScreenContent(name: name)
        #else
        EmptyView()
        #endif
    }
}

#if DEBUG
private struct DebugScreenContent: View {
    let name: String
    @Query(sort: \Painting.updatedAt, order: .reverse) private var paintings: [Painting]
    @State private var studio: StudioModel?
    @State private var crop: CropModel?

    /// Written out, because the private query would make the automatic initialiser private too.
    init(name: String) { self.name = name }

    private var inProgress: Painting? { paintings.first { $0.isStarted && !$0.isFinished } }
    private var finished: Painting? { paintings.first { $0.isFinished } }

    var body: some View {
        NavigationStack { content }.onAppear(perform: prepare)
    }

    @ViewBuilder
    private var content: some View {
        switch name {
        case "onboarding": OnboardingView().toolbar(.hidden, for: .navigationBar)
        case "onboardingPaint": OnboardingView(firstStep: .paint).toolbar(.hidden, for: .navigationBar)
        case "onboardingChoose": OnboardingView(firstStep: .finished).toolbar(.hidden, for: .navigationBar)
        case "crop": if let crop { wall { CropView(model: crop, close: {}, choose: { _ in }, next: {}) } }
        case "studio": if let studio { wall { StudioView(model: studio, back: {}) } }
        case "studioNumbers": if let studio { wall { StudioView(model: studio, back: {}, initialSide: .numbers) } }
        case "easel", "easelNumberDone", "easelPatterns": if let inProgress { RouteView(route: .easel(inProgress.id)) }
        case "finished": if let finished { RouteView(route: .finished(finished.id)) }
        case "printKit": if let finished { RouteView(route: .printKit(finished.id)) }
        case "pictures": BuiltInListView()
        case "preview": GalleryView().sheet(isPresented: .constant(true)) { if let first = BuiltInPictures.first { PicturePreviewSheet(picture: first) } }
        case "paywall": PaywallView().toolbar(.hidden, for: .navigationBar)
        case "limit": GalleryView().sheet(isPresented: .constant(true)) { LimitSheet(kind: .photos, onUnlocked: {}) }
        case "settings": SettingsView()
        case "error": wall { PhotoErrorView(retry: {}, choose: { _ in }, close: {}) }
        default: GalleryView()
        }
    }

    private func wall<Inner: View>(@ViewBuilder _ inner: () -> Inner) -> some View {
        inner().studioWall().toolbar(.hidden, for: .navigationBar)
    }

    private func prepare() {
        guard crop == nil, let photo = UIImage(named: "demo_pet") else { return }
        let model = CropModel(photo: photo)
        crop = model
        if let part = PhotoLoader.crop(photo, to: CGRect(x: 0, y: 0, width: 1, height: 1)) {
            studio = StudioModel(photo: part, choice: StudioModel.Choice(colors: 24), limits: PlanLimits(isPro: true))
        }
    }
}
#endif
