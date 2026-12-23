import CoreGraphics
import DaublyCore
import Observation
import UIKit

/// Photo, sliders and the canvas they lead to. Converts again a moment after the last change.
@MainActor
@Observable
final class StudioModel {
    struct Choice: Equatable {
        var colors: Double = 16
        /// 0 to 1.
        var detail: Double = 0.5
        /// 0 to 1.
        var focus: Double = 0.6
    }

    let photo: CGImage
    let photoImage: UIImage
    var choice: Choice { didSet { if choice != oldValue { schedule() } } }
    /// The newest finished canvas. Stays visible while the next one is in the making.
    private(set) var art: CanvasArt?
    private(set) var preview: UIImage?
    private(set) var numbered: UIImage?
    private(set) var progress: Double = 0
    private(set) var isWorking = false
    private(set) var failed = false
    /// Nil until Vision has looked at the photo.
    private(set) var subject: SubjectInfo?

    @ObservationIgnored private let engine: ConversionEngine
    @ObservationIgnored private var task: Task<Void, Never>?
    @ObservationIgnored private var generation = 0

    init(photo: CGImage, choice wanted: Choice, limits: PlanLimits) {
        self.photo = photo
        photoImage = UIImage(cgImage: photo)
        engine = ConversionEngine(image: photo)
        var start: Choice = wanted
        start.colors = min(start.colors, Double(limits.maximumColors))
        start.detail = min(start.detail, limits.maximumDetail)
        choice = start
    }

    var ratio: CGFloat { CGFloat(photo.width) / CGFloat(max(1, photo.height)) }

    /// What the emphasis slider can work with.
    var hasEmphasis: Bool { subject?.hasSubject ?? false }

    var minutes: Int? { art.map { PaintingTime.minutes(PaintingTime.estimate(canvas: $0.canvas)) } }

    /// Safe to call again when the screen comes back.
    func startIfNeeded() {
        if art == nil && task == nil { convert(after: 0) }
    }

    func retry() { convert(after: 0) }

    func stop() {
        task?.cancel()
        task = nil
        isWorking = false
    }

    private func schedule() { convert(after: 260) }

    private func convert(after milliseconds: Int) {
        task?.cancel()
        generation += 1
        let number: Int = generation
        let wanted: Choice = choice
        let settings = ConversionSettings(colorCount: Int(wanted.colors.rounded()), detail: wanted.detail)
        let engine: ConversionEngine = self.engine
        failed = false
        // From the first moment, so that nobody starts painting with the canvas of the old slider positions.
        isWorking = true
        progress = 0
        let report: @Sendable (Double) -> Void = { [weak self] value in
            Task { @MainActor [weak self] in self?.receive(value, from: number) }
        }
        task = Task { [weak self] in
            if milliseconds > 0 { try? await Task.sleep(for: .milliseconds(milliseconds)) }
            guard !Task.isCancelled else { return }
            do {
                let found: SubjectInfo = try await engine.subjectInfo()
                self?.subject = found
                let made: CanvasArt = try await engine.convert(settings, focus: wanted.focus, progress: report)
                let pictures: (UIImage?, UIImage?) = await Self.pictures(of: made)
                guard !Task.isCancelled, let self, self.generation == number else { return }
                self.art = made
                self.preview = pictures.0
                self.numbered = pictures.1
                self.isWorking = false
            } catch {
                guard !Task.isCancelled, let self, self.generation == number else { return }
                self.isWorking = false
                self.failed = true
            }
        }
    }

    private func receive(_ value: Double, from number: Int) {
        if generation == number { progress = max(progress, value) }
    }

    private static func pictures(of art: CanvasArt) async -> (UIImage?, UIImage?) {
        await Task.detached(priority: .userInitiated) { () -> (UIImage?, UIImage?) in
            let count: Int = art.canvas.regionCount
            let painted: CGImage? = SurfaceRenderer.picture(art, painted: [Bool](repeating: true, count: count), look: .init(), longSide: 1400)
            let empty: CGImage? = SurfaceRenderer.picture(art, painted: [Bool](repeating: false, count: count), look: .init(), longSide: 1600, pointsPerPixel: 0.8)
            return (painted.map { UIImage(cgImage: $0) }, empty.map { UIImage(cgImage: $0) })
        }.value
    }
}
