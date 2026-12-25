import DaublyCore
import Observation
import SwiftUI

/// The first minute: a photo turns into numbers, the visitor paints a few areas, the rest paints itself.
@MainActor
@Observable
final class OnboardingModel {
    enum Step: Int { case photo, paint, finished }

    private(set) var step: Step = .photo
    private(set) var art: CanvasArt?
    private(set) var painted = 0
    let picture: BuiltInPicture? = BuiltInPictures.first
    /// Areas the visitor paints before the picture completes itself.
    static let wanted = 3

    @ObservationIgnored private var progress: PaintProgress?
    @ObservationIgnored private weak var view: EaselCanvasView?
    @ObservationIgnored private var color = 0
    @ObservationIgnored private var reduceMotion = false
    @ObservationIgnored private let haptics = Haptics()
    @ObservationIgnored private let sound = PaintSound()

    var paintColor: RGBColor? { art.map { $0.canvas.palette[color] } }
    var paintNumber: Int { color + 1 }

    func load() async {
        guard art == nil, let picture else { return }
        let made: CanvasArt? = await Task.detached(priority: .userInitiated) { () -> CanvasArt? in
            guard let canvas = try? picture.loadCanvas().canvas else { return nil }
            return CanvasArt(canvas)
        }.value
        guard let ready = made else { return }
        progress = PaintProgress(canvas: ready.canvas)
        color = Self.bestColor(ready.canvas)
        art = ready
    }

    /// A lively colour with at least a handful of large areas.
    private static func bestColor(_ canvas: PaintCanvas) -> Int {
        var best = 0
        var bestScore = -1.0
        for (index, regions) in canvas.regionsByColor.enumerated() where regions.count >= wanted {
            let paint: RGBColor = canvas.palette[index]
            let channels: [Double] = [Double(paint.red), Double(paint.green), Double(paint.blue)]
            let strength: Double = (channels.max() ?? 0) - (channels.min() ?? 0)
            let room: Double = Double(canvas.areas[regions[wanted - 1]]).squareRoot()
            let score: Double = strength * min(room, 70)
            if score > bestScore {
                bestScore = score
                best = index
            }
        }
        return best
    }

    func startPainting(reduceMotion: Bool) {
        self.reduceMotion = reduceMotion
        haptics.prepare()
        sound.prepare()
        step = .paint
        refreshPulse()
    }

    func attach(_ canvas: EaselCanvasView) {
        view = canvas
        canvas.onTouch = { [weak self] event in self?.handle(event) }
        refreshPulse()
    }

    private func refreshPulse() {
        guard step == .paint, let art, let progress else {
            view?.setPulse(regions: [], color: nil, pattern: nil, reduceMotion: true)
            return
        }
        view?.setPulse(regions: art.openRegions(color: color, progress: progress), color: art.colors[color], pattern: nil, reduceMotion: reduceMotion)
    }

    private func handle(_ event: EaselTouchRecognizer.Event) {
        guard step == .paint, let art, let progress, let view else { return }
        let point: CGPoint
        switch event {
        case .tap(let p), .strokeBegan(_, let p), .strokeMoved(_, let p): point = p
        case .strokeEnded, .strokeCancelled, .longPress: return
        }
        // Generous: nobody should miss on the first try.
        if case .hit(let region) = HitTester.test(Point(point), color: color, tolerance: Double(26 / view.zoom), canvas: art.canvas, progress: progress) {
            paint(region, from: point)
        }
    }

    /// Also the way for VoiceOver.
    func paintNext() {
        guard step == .paint, let art, let progress, let region = progress.largestOpen(color: color, canvas: art.canvas) else { return }
        paint(region, from: art.anchor(of: region))
    }

    private func paint(_ region: Int, from point: CGPoint) {
        guard let art, progress?.paint(region) == true else { return }
        painted += 1
        haptics.paint(large: true)
        sound.paint(area: art.canvas.areas[region])
        view?.paint(region, from: point, reduceMotion: reduceMotion)
        refreshPulse()
        if painted >= Self.wanted || progress?.isDone(color: color) == true { finishPicture() }
    }

    /// Everything else in about two seconds, large areas first.
    func finishPicture() {
        guard step == .paint, let art, let progress else { return }
        step = .finished
        refreshPulse()
        let rest: [Int] = (0 ..< art.canvas.regionCount).filter { !progress.isPainted[$0] }.sorted { art.canvas.areas[$0] > art.canvas.areas[$1] }
        let batch: Int = max(1, rest.count / 26)
        Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(600))
            var index = 0
            while index < rest.count {
                self?.view?.paintAtOnce(Array(rest[index ..< min(rest.count, index + batch)]))
                index += batch
                try? await Task.sleep(for: .milliseconds(75))
            }
            self?.haptics.finished()
            self?.sound.varnish()
        }
    }
}
