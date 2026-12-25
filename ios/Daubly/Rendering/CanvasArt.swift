import CoreGraphics
import DaublyCore
import Foundation

/// A canvas with everything drawing needs, prepared once off the main thread: Core Graphics paths, colours and brush directions.
/// Immutable after `init`, therefore safe to read from any thread.
final class CanvasArt: @unchecked Sendable {
    let canvas: PaintCanvas
    let size: CGSize
    let regionPaths: [CGPath]
    let arcPaths: [CGPath]
    let regionBoxes: [CGRect]
    let arcBoxes: [CGRect]
    let colors: [CGColor]
    let directions: [BrushDirection]
    let names: [PaintName]
    let arcsOfRegion: [[Int]]

    init(_ canvas: PaintCanvas) {
        self.canvas = canvas
        size = CGSize(width: canvas.width, height: canvas.height)
        var regions = [CGPath](), arcs = [CGPath]()
        regions.reserveCapacity(canvas.regionCount)
        arcs.reserveCapacity(canvas.arcCount)
        for region in 0 ..< canvas.regionCount {
            let path = CGMutablePath()
            canvas.forEachOutlineStep(of: region) { CanvasArt.add($0, to: path) }
            regions.append(path)
        }
        for arc in 0 ..< canvas.arcCount {
            let path = CGMutablePath()
            canvas.forEachArcStep(of: arc) { CanvasArt.add($0, to: path) }
            arcs.append(path)
        }
        regionPaths = regions
        arcPaths = arcs
        regionBoxes = canvas.bounds.map { CGRect(x: $0.minX, y: $0.minY, width: $0.width, height: $0.height) }
        arcBoxes = arcs.map { $0.boundingBox }
        colors = canvas.palette.map { $0.cgColor }
        directions = BrushDirection.directions(for: canvas)
        names = PaintNames.names(for: canvas.palette)
        arcsOfRegion = (0 ..< canvas.regionCount).map { canvas.arcs(of: $0) }
    }

    private static func add(_ step: OutlineStep, to path: CGMutablePath) {
        switch step {
        case .move(let p): path.move(to: p.cgPoint)
        case .curve(let a, let b, let c): path.addCurve(to: c.cgPoint, control1: a.cgPoint, control2: b.cgPoint)
        case .close: path.closeSubpath()
        }
    }

    func color(of region: Int) -> CGColor { colors[Int(canvas.regionColors[region])] }

    /// All unpainted regions of a colour. They get the pulse.
    func openRegions(color: Int, progress: PaintProgress) -> [Int] {
        guard canvas.regionsByColor.indices.contains(color) else { return [] }
        return canvas.regionsByColor[color].filter { !progress.isPainted[$0] }
    }

    /// One path for several regions.
    func path(of regions: [Int]) -> CGPath {
        let path = CGMutablePath()
        for region in regions { path.addPath(regionPaths[region]) }
        return path
    }

    /// Middle of the widest place in a region.
    func anchor(of region: Int) -> CGPoint {
        guard let spot = canvas.spots(of: region).first else { return CGPoint(x: regionBoxes[region].midX, y: regionBoxes[region].midY) }
        return CGPoint(x: CGFloat(spot.x), y: CGFloat(spot.y))
    }
}

/// Darwin has an old QuickDraw `Point` as well. This line decides for the whole app target.
typealias Point = DaublyCore.Point

extension Point {
    var cgPoint: CGPoint { CGPoint(x: x, y: y) }

    init(_ point: CGPoint) { self.init(x: Double(point.x), y: Double(point.y)) }
}

extension RGBColor {
    var cgColor: CGColor {
        CGColor(srgbRed: CGFloat(red) / 255, green: CGFloat(green) / 255, blue: CGFloat(blue) / 255, alpha: 1)
    }

    /// White or ink, whichever is easier to read on this paint.
    var prefersLightText: Bool {
        // Relative luminance with rounded weights is plenty for a yes or no.
        let light: Double = 0.299 * Double(red) + 0.587 * Double(green) + 0.114 * Double(blue)
        return light < 140
    }
}
