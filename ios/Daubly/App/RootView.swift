import DaublyCore
import SwiftData
import SwiftUI

/// Onboarding first, then the gallery with everything on top of it.
struct RootView: View {
    let storageFailed: Bool

    @Environment(UserSettings.self) private var settings
    @Environment(Store.self) private var store
    @Environment(Ads.self) private var ads
    @Environment(Router.self) private var router
    @Environment(\.modelContext) private var modelContext
    @State private var isPrepared = !LaunchOptions.demoData
    @State private var showsStorageAlert = false
    @State private var hasCleanedUp = false

    var body: some View {
        ZStack {
            Theme.wall.ignoresSafeArea()
            if !isPrepared {
                ProgressView().accessibilityIdentifier("preparing")
            } else if let screen = LaunchOptions.screen {
                DebugScreen(name: screen)
            } else if settings.hasOnboarded {
                MainView()
            } else {
                OnboardingView()
            }
        }
        .animation(.easeInOut(duration: 0.3), value: settings.hasOnboarded)
        .task { await prepare() }
        .task(id: settings.hasOnboarded) { await startServices() }
        .onChange(of: store.isPro) { _, isPro in ads.update(isPro: isPro) }
        .alert("Your paintings could not be opened", isPresented: $showsStorageAlert) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("Daubly works with an empty wall for now, and nothing you paint is kept. Restart your iPhone, then open the app again.")
        }
    }

    private func prepare() async {
        // `.task` can run again. The alert and the cleaning belong to the launch only.
        if !hasCleanedUp {
            hasCleanedUp = true
            showsStorageAlert = storageFailed
            TemporaryFiles.removeOld()
        }
        guard !isPrepared else { return }
        #if DEBUG
        await DemoData.fill(modelContext)
        #endif
        isPrepared = true
    }

    /// Entitlements first, so people with Pro never see an ad or a consent form.
    private func startServices() async {
        await store.refreshEntitlements()
        // Not tied to this task: leaving the onboarding cancels it, and the prices would be missing.
        let products = Task { await store.loadProducts() }
        if settings.hasOnboarded {
            // The consent form must not land on top of the first canvas. It waits until the gallery is in front.
            while (router.creation != nil || !router.path.isEmpty) && !Task.isCancelled { try? await Task.sleep(for: .seconds(1)) }
            if !Task.isCancelled { await ads.start(isPro: store.isPro) }
        }
        await products.value
    }
}

/// Gallery with its navigation and the converter on top.
struct MainView: View {
    @Environment(Router.self) private var router

    var body: some View {
        @Bindable var router = router
        NavigationStack(path: $router.path) {
            GalleryView()
                .navigationDestination(for: Route.self) { route in RouteView(route: route) }
        }
        .fullScreenCover(item: $router.creation) { creation in CreateFlowView(source: creation.source) }
    }
}

struct RouteView: View {
    let route: Route

    var body: some View {
        switch route {
        case .easel(let id): PaintingLoader(id: id, allowsSwipeBack: false) { painting, art in EaselView(painting: painting, art: art) }
        case .finished(let id): PaintingLoader(id: id) { painting, art in FinishedView(painting: painting, art: art, isFresh: false) }
        case .printKit(let id): PaintingLoader(id: id) { painting, art in PrintKitView(painting: painting, art: art) }
        case .allPictures: BuiltInListView()
        case .settings: SettingsView()
        }
    }
}

/// Finds a painting by id and unpacks its canvas away from the main thread. Says so when either is not possible.
struct PaintingLoader<Content: View>: View {
    @Query private var matches: [Painting]
    @Environment(Router.self) private var router
    @State private var art: CanvasArt?
    @State private var failed = false
    private let allowsSwipeBack: Bool
    private let content: (Painting, CanvasArt) -> Content

    init(id: UUID, allowsSwipeBack: Bool = true, @ViewBuilder content: @escaping (Painting, CanvasArt) -> Content) {
        _matches = Query(filter: #Predicate<Painting> { $0.id == id })
        self.allowsSwipeBack = allowsSwipeBack
        self.content = content
    }

    var body: some View {
        ZStack {
            StudioWall()
            if failed || matches.isEmpty {
                MessageView(
                    title: "This picture is gone", message: "It was deleted, or its file is damaged. Your other pictures are fine.",
                    primary: "Back to the gallery", action: { router.home() }
                )
            } else if let painting = matches.first, let art {
                content(painting, art)
            } else {
                ProgressView().controlSize(.large)
            }
        }
        .toolbar(.hidden, for: .navigationBar)
        .background { if allowsSwipeBack { SwipeBackEnabler().frame(width: 0, height: 0) } }
        .task { await load() }
    }

    private func load() async {
        guard art == nil, let data = matches.first?.canvasData else { return }
        let loaded: CanvasArt? = await Task.detached(priority: .userInitiated) { () -> CanvasArt? in
            guard let canvas = try? CanvasCoding.decode(data) else { return nil }
            return CanvasArt(canvas)
        }.value
        art = loaded
        failed = loaded == nil
    }
}
