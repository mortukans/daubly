import CoreGraphics
import DaublyCore
import Foundation

/// Runs one conversion at a time away from the main thread and keeps what does not depend on the sliders.
actor ConversionEngine {
    private let image: CGImage
    private var source: ConversionPipeline.Source?
    private var subject: SubjectInfo?

    init(image: CGImage) {
        self.image = image
    }

    /// The first call takes longer: it reads the photo and looks for the subject.
    func subjectInfo() throws -> SubjectInfo {
        if let subject { return subject }
        let size = ConversionSettings().workingSize(width: image.width, height: image.height)
        let found: SubjectInfo = SubjectFinder.find(in: image, width: size.width, height: size.height)
        subject = found
        return found
    }

    /// - Parameter progress: from 0 to 1, called on the engine's thread.
    func convert(_ settings: ConversionSettings, focus: Double, progress: @escaping @Sendable (Double) -> Void) throws -> CanvasArt {
        try Task.checkCancellation()
        let ready: ConversionPipeline.Source
        if let source {
            ready = source
        } else {
            guard let pixels = PhotoLoader.pixels(image) else { throw PhotoError.unreadable }
            ready = ConversionPipeline.prepare(pixels, settings: settings)
            source = ready
        }
        try Task.checkCancellation()
        let mask: SubjectMask? = try subjectInfo().mask(focus: focus)
        let canvas: PaintCanvas = try ConversionPipeline.convert(ready, mask: mask, settings: settings) { value in
            try Task.checkCancellation()
            progress(value)
        }
        return CanvasArt(canvas)
    }
}
