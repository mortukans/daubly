import CoreGraphics
import DaublyCore
import UIKit

/// Strokes of one brush on a plain ground, for the brush sheet.
enum BrushSample {
    static func make(style: BrushStyle, color: RGBColor) async -> UIImage? {
        await Task.detached(priority: .userInitiated) { () -> UIImage? in
            let rect = CGRect(x: 0, y: 0, width: 340, height: 190)
            guard let context = SurfaceRenderer.makeContext(rect: rect, scale: 1.5) else { return nil }
            context.setFillColor(color.cgColor)
            context.fill(rect)
            SurfacePainter.relief(style.direction(.rising), strength: style.reliefStrength, textures: .shared, in: context)
            return context.makeImage().map { UIImage(cgImage: $0) }
        }.value
    }
}
