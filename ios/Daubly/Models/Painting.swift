import DaublyCore
import Foundation
import SwiftData

/// Where a canvas came from. Only own photos count against the free limit.
enum PaintingOrigin: String {
    case photo, builtIn
}

/// The mouldings a finished picture can hang in.
enum FrameStyle: String, CaseIterable, Identifiable {
    case oak, white, ink, cobalt
    var id: String { rawValue }
    var imageName: String { "frame_" + rawValue }
}

/// One canvas on the studio wall, with everything painted so far.
@Model
final class Painting {
    @Attribute(.unique) var id: UUID
    var title: String
    var originRaw: String
    var builtInID: String?
    var createdAt: Date
    var updatedAt: Date
    var completedAt: Date?
    var width: Int
    var height: Int
    var colorCount: Int
    var regionCount: Int
    /// Kept next to the progress blob, so the gallery never has to decode anything.
    var paintedCount: Int
    var minutesEstimate: Int
    var frameRaw: String
    var brushRaw: String
    var selectedColor: Int
    @Attribute(.externalStorage) var canvasData: Data
    /// Cut-out of the photo. The easel shows it while the painter holds the eye button.
    @Attribute(.externalStorage) var photoData: Data?
    @Attribute(.externalStorage) var thumbnailData: Data?
    var progressData: Data?

    init(title: String, origin: PaintingOrigin, builtInID: String?, canvas: PaintCanvas, canvasData: Data, photoData: Data?, thumbnailData: Data?) {
        self.id = UUID()
        self.title = title
        self.originRaw = origin.rawValue
        self.builtInID = builtInID
        self.createdAt = Date()
        self.updatedAt = Date()
        self.completedAt = nil
        self.width = canvas.width
        self.height = canvas.height
        self.colorCount = canvas.palette.count
        self.regionCount = canvas.regionCount
        self.paintedCount = 0
        self.minutesEstimate = PaintingTime.minutes(PaintingTime.estimate(canvas: canvas))
        self.frameRaw = FrameStyle.oak.rawValue
        self.brushRaw = BrushStyle.round.rawValue
        self.selectedColor = 0
        self.canvasData = canvasData
        self.photoData = photoData
        self.thumbnailData = thumbnailData
        self.progressData = nil
    }
}

extension Painting {
    var origin: PaintingOrigin { PaintingOrigin(rawValue: originRaw) ?? .photo }
    var frame: FrameStyle { FrameStyle(rawValue: frameRaw) ?? .oak }
    var brush: BrushStyle { BrushStyle(rawValue: brushRaw) ?? .round }
    var isStarted: Bool { paintedCount > 0 }
    var isFinished: Bool { regionCount > 0 && paintedCount >= regionCount }
    var fraction: Double { regionCount > 0 ? min(1, Double(paintedCount) / Double(regionCount)) : 0 }
    /// Width / height.
    var ratio: Double { Double(max(1, width)) / Double(max(1, height)) }

    /// Rounded down, so 100 only appears when everything is painted.
    var percent: Int {
        if isFinished { return 100 }
        return isStarted ? max(1, Int(fraction * 100)) : 0
    }

    func loadProgress(for canvas: PaintCanvas) -> PaintProgress {
        progressData.flatMap { PaintProgress($0, canvas: canvas) } ?? PaintProgress(canvas: canvas)
    }

    func store(_ progress: PaintProgress) {
        progressData = progress.encoded()
        paintedCount = progress.paintedCount
        updatedAt = Date()
        if progress.isComplete {
            if completedAt == nil { completedAt = Date() }
        } else {
            completedAt = nil
        }
    }
}
