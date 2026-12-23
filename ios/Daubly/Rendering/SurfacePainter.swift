import CoreGraphics
import CoreText
import DaublyCore
import Foundation

/// Draws a canvas into any Core Graphics context whose user space is picture pixels with y pointing down.
/// Knows nothing about views, so the easel, thumbnails, the time-lapse and exports all look the same.
struct SurfacePainter {
    struct Look: Equatable {
        /// Lines and numbers of unpainted regions.
        var showsLines = true
        var showsNumbers = true
        /// Weave and brush relief.
        var showsTexture = true
        /// The setting "Number size".
        var numberPreference: Double = 1
        var brush: BrushStyle = .round
        /// In points.
        var lineWidth: CGFloat = 0.55
        /// In picture pixels: lines grow with the zoom like lines on a real canvas, but never get thinner than `lineWidth`.
        var lineInPicture: CGFloat = 0.9
        /// On paper nothing can be zoomed, so there every number is printed, at least this large. 0 hides numbers that are too small.
        var smallestNumber: Double = 0
        /// Reveals the picture before it is painted, 0 to 1. For the studio.
        var ghost: CGFloat = 0
    }

    static let paper = CGColor(srgbRed: 0.965, green: 0.949, blue: 0.918, alpha: 1)
    static let line = CGColor(srgbRed: 0.486, green: 0.529, blue: 0.651, alpha: 1)
    static let number = CGColor(srgbRed: 0.227, green: 0.263, blue: 0.392, alpha: 1)

    let art: CanvasArt
    let textures: PaintTextures
    var look = Look()

    /// Draws everything that touches `rect`.
    /// - Parameter pointsPerPixel: how large one picture pixel appears on the screen or on paper. Decides line width and numbers.
    func draw(in context: CGContext, rect: CGRect, painted: [Bool], pointsPerPixel: CGFloat) {
        context.saveGState()
        context.clip(to: rect.intersection(CGRect(origin: .zero, size: art.size)))
        context.setFillColor(Self.paper)
        context.fill(rect)
        if look.showsTexture { weave(in: context, shade: PaintTextures.Strength.rawShade, light: PaintTextures.Strength.rawLight) }
        for region in 0 ..< art.regionPaths.count where art.regionBoxes[region].intersects(rect) {
            if painted[region] {
                paint(region, in: context)
            } else if look.ghost > 0 {
                fill(region, in: context, alpha: look.ghost)
            }
        }
        if look.showsLines { lines(in: context, rect: rect, painted: painted, pointsPerPixel: pointsPerPixel) }
        if look.showsNumbers { numbers(in: context, rect: rect, painted: painted, pointsPerPixel: pointsPerPixel) }
        context.restoreGState()
    }

    /// Adds one freshly painted region to a picture that is already there.
    func add(_ region: Int, in context: CGContext, painted: [Bool], pointsPerPixel: CGFloat) {
        paint(region, in: context)
        guard look.showsLines else { return }
        context.saveGState()
        prepareLine(in: context, pointsPerPixel: pointsPerPixel)
        for arc in art.arcsOfRegion[region] where isLineVisible(arc, painted: painted) { context.addPath(art.arcPaths[arc]) }
        context.strokePath()
        context.restoreGState()
    }

    /// Flat colour, brush relief and weave of one region.
    func paint(_ region: Int, in context: CGContext) {
        fill(region, in: context, alpha: 1)
        guard look.showsTexture else { return }
        context.saveGState()
        context.addPath(art.regionPaths[region])
        context.clip()
        Self.relief(look.brush.direction(art.directions[region]), strength: look.brush.reliefStrength, textures: textures, in: context)
        weave(in: context, shade: PaintTextures.Strength.paintedShade, light: PaintTextures.Strength.paintedLight)
        // Drawn inside the clip, so one of the two pixels is visible.
        context.addPath(art.regionPaths[region])
        context.setStrokeColor(CGColor(gray: 0, alpha: PaintTextures.Strength.edge))
        context.setLineWidth(2)
        context.strokePath()
        context.restoreGState()
    }

    private func fill(_ region: Int, in context: CGContext, alpha: CGFloat) {
        let color: CGColor = art.color(of: region)
        context.saveGState()
        context.setAlpha(alpha)
        context.setFillColor(color)
        context.addPath(art.regionPaths[region])
        if alpha >= 1 {
            // A hair of the same paint over the edge closes the anti-aliased seam between two painted neighbours.
            context.setStrokeColor(color)
            context.setLineWidth(0.7)
            context.setLineJoin(.round)
            context.drawPath(using: .fillStroke)
        } else {
            context.fillPath()
        }
        context.restoreGState()
    }

    /// Only lines and numbers, for paper.
    func drawOutline(in context: CGContext, rect: CGRect, pointsPerPixel: CGFloat) {
        let nothing = [Bool](repeating: false, count: art.canvas.regionCount)
        lines(in: context, rect: rect, painted: nothing, pointsPerPixel: pointsPerPixel)
        numbers(in: context, rect: rect, painted: nothing, pointsPerPixel: pointsPerPixel)
    }

    // MARK: Relief

    private func weave(in context: CGContext, shade: CGFloat, light: CGFloat) {
        Self.tile(textures.linen.shade, in: context, side: PaintTextures.weaveSide, alpha: shade)
        Self.tile(textures.linen.light, in: context, side: PaintTextures.weaveSide, alpha: light)
    }

    /// Bristle marks over the current clip.
    static func relief(_ direction: BrushDirection, strength: CGFloat, textures: PaintTextures, in context: CGContext) {
        let relief: PaintTextures.Relief = textures.stroke(direction)
        let side: CGFloat = direction == .dabs ? PaintTextures.dabSide : PaintTextures.strokeSide
        context.saveGState()
        // The tile runs from the lower left to the upper right. Mirrored it runs the other way.
        if direction == .falling { context.scaleBy(x: -1, y: 1) }
        tile(relief.shade, in: context, side: side, alpha: PaintTextures.Strength.strokeShade * strength)
        tile(relief.light, in: context, side: side, alpha: PaintTextures.Strength.strokeLight * strength)
        context.restoreGState()
    }

    /// Repeats the image over the current clip. Drawn upright although the context is flipped.
    private static func tile(_ image: CGImage?, in context: CGContext, side: CGFloat, alpha: CGFloat) {
        guard let image, alpha > 0 else { return }
        context.saveGState()
        context.setAlpha(alpha)
        context.scaleBy(x: 1, y: -1)
        context.draw(image, in: CGRect(x: 0, y: 0, width: side, height: side), byTiling: true)
        context.restoreGState()
    }

    // MARK: Lines and numbers

    private func isLineVisible(_ arc: Int, painted: [Bool]) -> Bool {
        let sides: (Int, Int?) = art.canvas.sides(ofArc: arc)
        guard let other = sides.1 else { return false }
        return !(painted[sides.0] && painted[other])
    }

    private func prepareLine(in context: CGContext, pointsPerPixel: CGFloat) {
        context.setStrokeColor(Self.line)
        context.setLineWidth(max(look.lineInPicture, look.lineWidth / max(0.05, pointsPerPixel)))
        context.setLineCap(.round)
        context.setLineJoin(.round)
    }

    private func lines(in context: CGContext, rect: CGRect, painted: [Bool], pointsPerPixel: CGFloat) {
        context.saveGState()
        prepareLine(in: context, pointsPerPixel: pointsPerPixel)
        for arc in 0 ..< art.arcPaths.count where art.arcBoxes[arc].insetBy(dx: -2, dy: -2).intersects(rect) {
            if isLineVisible(arc, painted: painted) { context.addPath(art.arcPaths[arc]) }
        }
        context.strokePath()
        context.restoreGState()
    }

    private func numbers(in context: CGContext, rect: CGRect, painted: [Bool], pointsPerPixel: CGFloat) {
        context.saveGState()
        context.setFillColor(Self.number)
        context.textMatrix = CGAffineTransform(scaleX: 1, y: -1)
        var cache = [String: NumberGlyphs]()
        let near: CGRect = rect.insetBy(dx: -24, dy: -24)
        for region in 0 ..< art.regionPaths.count where !painted[region] && art.regionBoxes[region].intersects(near) {
            let text: String = String(Int(art.canvas.regionColors[region]) + 1)
            for spot in art.canvas.spots(of: region) {
                let fitting: Double = NumberScale.fontSize(
                    radius: spot.radius, digits: text.count, scale: Double(pointsPerPixel), preference: look.numberPreference
                )
                let wanted: Double = max(fitting, look.smallestNumber)
                if look.smallestNumber == 0 && fitting < NumberScale.smallestVisible { continue }
                // Half-point steps keep the cache small.
                let points: Double = (wanted * 2).rounded() / 2
                let key: String = "\(text)/\(points)"
                let glyphs: NumberGlyphs = cache[key] ?? NumberGlyphs(text: text, size: CGFloat(points) / pointsPerPixel)
                cache[key] = glyphs
                glyphs.draw(at: CGPoint(x: CGFloat(spot.x), y: CGFloat(spot.y)), in: context)
            }
        }
        context.restoreGState()
    }
}

/// A number as a Core Text line, centred on its digits.
struct NumberGlyphs {
    private let line: CTLine
    private let width: CGFloat
    private let capHeight: CGFloat

    init(text: String, size: CGFloat) {
        let font: CTFont = CTFontCreateWithName("HelveticaNeue-Medium" as CFString, size, nil)
        let attributes: [NSAttributedString.Key: Any] = [
            NSAttributedString.Key(kCTFontAttributeName as String): font,
            NSAttributedString.Key(kCTForegroundColorFromContextAttributeName as String): true
        ]
        line = CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: attributes) as CFAttributedString)
        width = CGFloat(CTLineGetTypographicBounds(line, nil, nil, nil))
        capHeight = CTFontGetCapHeight(font)
    }

    /// The context needs a flipped text matrix.
    func draw(at centre: CGPoint, in context: CGContext) {
        context.textPosition = CGPoint(x: centre.x - width / 2, y: centre.y + capHeight / 2)
        CTLineDraw(line, context)
    }
}
