import DaublyCore
import Observation
import SwiftUI

/// Everything that happens while painting: touches, colours, hints, undo and saving.
@MainActor
@Observable
final class EaselModel {
    /// Short message above the paint box.
    enum Note: Equatable {
        case otherNumber(Int)
        case noHintsLeft
        case colorFinished(Int)
    }

    let painting: Painting
    let art: CanvasArt
    private(set) var progress: PaintProgress
    private(set) var selected: Int
    private(set) var note: Note?
    private(set) var isZoomed = false
    private(set) var brush: BrushStyle
    /// Photo behind the canvas, nil for our own pictures and until it is loaded.
    private(set) var photo: CGImage?
    /// True after the last region has dried.
    private(set) var isFinished = false
    /// Active painting time of this visit, for the ad rules.
    private(set) var visitSeconds: Double = 0

    @ObservationIgnored weak var view: EaselCanvasView?
    @ObservationIgnored let haptics = Haptics()
    @ObservationIgnored let sound = PaintSound()
    @ObservationIgnored private let library: PaintingLibrary
    @ObservationIgnored private var isShowingPhoto = false
    @ObservationIgnored private var helperPatterns = false
    @ObservationIgnored private var numberFactor: Double = 1
    @ObservationIgnored private var reduceMotion = false
    @ObservationIgnored private var unsavedStrokes = 0
    @ObservationIgnored private var lastStroke: Date?
    /// Painted regions when the current stroke began.
    @ObservationIgnored private var strokeStart = 0
    @ObservationIgnored private var hintedRegion: Int?
    @ObservationIgnored private var noteTask: Task<Void, Never>?
    @ObservationIgnored private var advanceTask: Task<Void, Never>?
    @ObservationIgnored private var saveTask: Task<Void, Never>?

    /// Finger tolerance and drag radius in screen points.
    private static let tapTolerance: CGFloat = 12
    private static let strokeRadius: CGFloat = 10

    init(painting: Painting, art: CanvasArt, library: PaintingLibrary) {
        self.painting = painting
        self.art = art
        self.library = library
        let stored: PaintProgress = painting.loadProgress(for: art.canvas)
        progress = stored
        brush = painting.brush
        let wanted: Int = min(max(0, painting.selectedColor), art.canvas.palette.count - 1)
        selected = stored.isDone(color: wanted) ? (stored.nextOpenColor(after: wanted) ?? wanted) : wanted
    }

    // MARK: View

    var look: SurfacePainter.Look {
        var look = SurfacePainter.Look()
        look.numberPreference = numberFactor
        look.brush = brush
        return look
    }

    func configure(haptics isHapticsOn: Bool, sound isSoundOn: Bool, patterns: Bool, numbers: NumberSize, reduceMotion: Bool) {
        haptics.isOn = isHapticsOn
        sound.isOn = isSoundOn
        self.reduceMotion = reduceMotion
        haptics.prepare()
        sound.prepare()
        let needsLook: Bool = numbers.factor != numberFactor
        numberFactor = numbers.factor
        helperPatterns = patterns
        if needsLook { view?.setLook(look) }
        refreshPulse()
    }

    /// Connects the canvas once it exists.
    func attach(_ canvas: EaselCanvasView) {
        view = canvas
        canvas.onTouch = { [weak self] event in self?.handle(event) }
        canvas.onZoom = { [weak self] relative in
            // The canvas may report this in the middle of a SwiftUI update.
            DispatchQueue.main.async {
                let zoomed: Bool = relative > 1.03
                if self?.isZoomed != zoomed { self?.isZoomed = zoomed }
            }
        }
        canvas.onSettled = { [weak self] _ in self?.regionSettled() }
        refreshPulse()
    }

    private func refreshPulse() {
        let path: CGPath? = progress.isDone(color: selected) ? nil : art.openPath(color: selected, progress: progress)
        let pattern: UIImage? = helperPatterns ? UIImage(named: "helper_\(selected % 8 + 1)")?.withTintColor(UIColor(red: 0.09, green: 0.1, blue: 0.17, alpha: 1)) : nil
        view?.setPulse(path: path, color: art.colors[selected], pattern: pattern, reduceMotion: reduceMotion)
    }

    // MARK: Touches

    private func handle(_ event: EaselTouchRecognizer.Event) {
        guard let view, !progress.isComplete else { return }
        if isShowingPhoto {
            // Nobody paints on something they cannot see. Only a pinch may still take its stroke back.
            guard case .strokeCancelled = event else { return }
        }
        switch event {
        case .tap(let point):
            tap(Point(point), tolerance: Double(Self.tapTolerance / view.zoom))
        case .strokeBegan(let from, let to):
            strokeStart = progress.paintedCount
            stroke(from: from, to: to, zoom: view.zoom)
        case .strokeMoved(let from, let to):
            stroke(from: from, to: to, zoom: view.zoom)
        case .strokeEnded:
            break
        case .strokeCancelled:
            takeBackStroke()
        case .longPress(let point):
            if let region = art.canvas.region(atX: Double(point.x), y: Double(point.y)), !progress.isPainted[region] {
                select(Int(art.canvas.regionColors[region]))
            }
        }
    }

    private func stroke(from: CGPoint, to: CGPoint, zoom: CGFloat) {
        let radius: Double = Double(Self.strokeRadius / zoom)
        let regions: [Int] = HitTester.stroke(from: Point(from), to: Point(to), radius: radius, color: selected, canvas: art.canvas, progress: progress)
        // One new glow for all of them: its path is rebuilt from every open region of the color.
        for region in regions { paint(region, from: to, updatesPulse: false) }
        if !regions.isEmpty { refreshPulse() }
    }

    /// The stroke was the first finger of a pinch.
    private func takeBackStroke() {
        var regions = [Int]()
        while progress.paintedCount > strokeStart, let region = progress.undo() { regions.append(region) }
        guard !regions.isEmpty else { return }
        advanceTask?.cancel()
        view?.unpaint(regions)
        refreshPulse()
        save()
    }

    private func tap(_ point: Point, tolerance: Double) {
        switch HitTester.test(point, color: selected, tolerance: tolerance, canvas: art.canvas, progress: progress) {
        case .hit(let region):
            paint(region, from: point.cgPoint)
        case .otherColor(let region):
            haptics.wrong()
            show(.otherNumber(Int(art.canvas.regionColors[region])))
        case .painted, .outside:
            break
        }
    }

    private func paint(_ region: Int, from origin: CGPoint, updatesPulse: Bool = true) {
        guard progress.paint(region) else { return }
        countTime()
        let area: Int = art.canvas.areas[region]
        haptics.paint(large: area > 6000)
        sound.paint(area: area)
        view?.paint(region, from: origin, reduceMotion: reduceMotion)
        if hintedRegion == region {
            hintedRegion = nil
            view?.hideHint()
        }
        if updatesPulse { refreshPulse() }
        if case .otherNumber = note { note = nil }
        if progress.isDone(color: selected) { finishColor(selected) }
        unsavedStrokes += 1
        if unsavedStrokes >= 6 || progress.isComplete { save() } else { saveSoon() }
    }

    /// Only time between strokes counts, and never more than eight seconds of it.
    private func countTime() {
        let now = Date()
        let gap: Double = lastStroke.map { min(8, now.timeIntervalSince($0)) } ?? 1
        lastStroke = now
        progress.seconds += gap
        visitSeconds += gap
    }

    // MARK: Photo

    func loadPhoto() async {
        guard photo == nil, let data = painting.photoData else { return }
        photo = await Task.detached(priority: .utility) { UIImage(data: data)?.preparingForDisplay()?.cgImage }.value
    }

    func showPhoto(_ isVisible: Bool) {
        guard isShowingPhoto != isVisible else { return }
        isShowingPhoto = isVisible
        view?.showPhoto(isVisible ? photo : nil)
    }

    // MARK: Colours

    func select(_ color: Int) {
        guard art.canvas.palette.indices.contains(color) else { return }
        advanceTask?.cancel()
        guard color != selected else { return }
        haptics.pick()
        selected = color
        clearHint()
        refreshPulse()
    }

    func left(_ color: Int) -> Int { progress.left[color] }

    /// Share of a colour that is still unpainted. Sinks with the paint in the pot.
    func level(_ color: Int) -> Double {
        let total: Int = art.canvas.regionsByColor[color].count
        return total > 0 ? Double(progress.left[color]) / Double(total) : 0
    }

    private func finishColor(_ color: Int) {
        guard !progress.isComplete else { return }
        haptics.colorDone()
        sound.closeLid()
        show(.colorFinished(color))
        advanceTask?.cancel()
        // The lid gets a moment before the next pot comes forward.
        advanceTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(900))
            guard !Task.isCancelled, let self else { return }
            guard self.selected == color, let next = self.progress.nextOpenColor(after: color) else { return }
            self.select(next)
        }
    }

    func setBrush(_ style: BrushStyle) {
        guard style != brush else { return }
        brush = style
        painting.brushRaw = style.rawValue
        view?.setLook(look)
        save()
    }

    // MARK: Tools

    /// Shows the closest open region of the colour. Returns false when no hint is left. Pro has no limit.
    @discardableResult
    func hint(unlimited: Bool) -> Bool {
        if progress.isDone(color: selected), let next = progress.nextOpenColor(after: selected) { select(next) }
        let centre: CGPoint = view?.visibleCentre ?? CGPoint(x: art.size.width / 2, y: art.size.height / 2)
        guard let region = progress.nearestOpen(color: selected, to: Point(centre), canvas: art.canvas) else { return true }
        // Asking twice for the same region costs nothing.
        if hintedRegion != region && !unlimited {
            guard progress.useHint() else {
                show(.noHintsLeft)
                return false
            }
        }
        hintedRegion = region
        view?.reveal(region, animated: !reduceMotion)
        view?.showHint(for: region, reduceMotion: reduceMotion)
        save()
        return true
    }

    func earnHints() {
        progress.earnHints()
        note = nil
        save()
    }

    private func clearHint() {
        hintedRegion = nil
        view?.hideHint()
    }

    var canUndo: Bool { progress.isStarted && !progress.isComplete }

    func undo() {
        guard canUndo, let region = progress.undo() else { return }
        haptics.pick()
        view?.unpaint([region])
        select(Int(art.canvas.regionColors[region]))
        refreshPulse()
        save()
    }

    /// For VoiceOver, where nobody can aim: paints the next region of the colour and says what is left.
    func paintNext() {
        guard let region = progress.largestOpen(color: selected, canvas: art.canvas) else {
            if let next = progress.nextOpenColor(after: selected) { select(next) }
            return
        }
        paint(region, from: art.anchor(of: region))
    }

    private func show(_ new: Note) {
        note = new
        noteTask?.cancel()
        noteTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(1.8))
            if !Task.isCancelled { self?.note = nil }
        }
    }

    private func regionSettled() {
        if progress.isComplete && !isFinished {
            isFinished = true
            haptics.finished()
        }
    }

    // MARK: Saving

    private func saveSoon() {
        saveTask?.cancel()
        saveTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(3))
            if !Task.isCancelled { self?.save() }
        }
    }

    /// Writes the progress. Cheap: two bytes per region.
    func save() {
        saveTask?.cancel()
        guard !painting.isDeleted, painting.modelContext != nil else { return }
        unsavedStrokes = 0
        painting.store(progress)
        painting.selectedColor = selected
        try? library.save()
    }

    /// When the painter leaves: also renews the picture on the wall.
    func close() async {
        advanceTask?.cancel()
        save()
        await library.refreshThumbnail(of: painting, art: art, painted: progress.isPainted)
    }
}
