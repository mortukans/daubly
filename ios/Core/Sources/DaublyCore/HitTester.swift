import Foundation

/// Finds the region a finger means.
public enum HitTester {
    public enum Result: Equatable, Sendable {
        /// Paint this region.
        case hit(Int)
        /// The finger is on an unpainted region of another colour.
        case otherColor(region: Int)
        /// Nothing to do here.
        case painted(region: Int)
        case outside
    }

    /// The region under the finger if it has the selected colour, otherwise the nearest unpainted one of that colour within `tolerance`.
    /// All lengths are picture pixels: convert 12 pt with the current zoom.
    public static func test(_ point: Point, color: Int, tolerance: Double, canvas: PaintCanvas, progress: PaintProgress) -> Result {
        let under = canvas.region(atX: point.x, y: point.y)
        if let under, isOpen(under, color, canvas, progress) { return .hit(under) }
        if let near = nearest(point, color: color, tolerance: tolerance, canvas: canvas, progress: progress) { return .hit(near) }
        guard let region = under else { return .outside }
        return progress.isPainted[region] ? .painted(region: region) : .otherColor(region: region)
    }

    /// Everything of the selected colour that a brush of the given radius touches on its way, in the order of the stroke.
    public static func stroke(from a: Point, to b: Point, radius: Double, color: Int, canvas: PaintCanvas, progress: PaintProgress) -> [Int] {
        var found = [Int]()
        let length = (b - a).length
        let steps = max(1, Int((length / max(1.5, radius * 0.5)).rounded(.up)))
        for i in 0...steps {
            let point = a + (b - a) * (Double(i) / Double(steps))
            for region in touched(point, radius: radius, color: color, canvas: canvas, progress: progress) where !found.contains(region) {
                found.append(region)
            }
        }
        return found
    }

    private static func isOpen(_ region: Int, _ color: Int, _ canvas: PaintCanvas, _ progress: PaintProgress) -> Bool {
        Int(canvas.regionColors[region]) == color && !progress.isPainted[region]
    }

    private static func nearest(_ point: Point, color: Int, tolerance: Double, canvas: PaintCanvas, progress: PaintProgress) -> Int? {
        var best = tolerance * tolerance
        var hit: Int?
        forEachPixel(around: point, radius: tolerance, canvas: canvas) { region, distance in
            if distance <= best && isOpen(region, color, canvas, progress) && (distance < best || hit == nil) {
                best = distance
                hit = region
            }
        }
        return hit
    }

    private static func touched(_ point: Point, radius: Double, color: Int, canvas: PaintCanvas, progress: PaintProgress) -> [Int] {
        var found = [Int]()
        forEachPixel(around: point, radius: radius, canvas: canvas) { region, distance in
            if distance <= radius * radius && isOpen(region, color, canvas, progress) && !found.contains(region) { found.append(region) }
        }
        return found
    }

    /// Calls back with the region and the squared distance from the point to the pixel centre.
    private static func forEachPixel(around point: Point, radius: Double, canvas: PaintCanvas, _ body: (Int, Double) -> Void) {
        let x0 = max(0, Int((point.x - radius).rounded(.down))), x1 = min(canvas.width - 1, Int((point.x + radius).rounded(.down)))
        let y0 = max(0, Int((point.y - radius).rounded(.down))), y1 = min(canvas.height - 1, Int((point.y + radius).rounded(.down)))
        guard x0 <= x1, y0 <= y1 else { return }
        for y in y0...y1 {
            for x in x0...x1 {
                let dx = Double(x) + 0.5 - point.x, dy = Double(y) + 0.5 - point.y
                body(Int(canvas.regionMap[y * canvas.width + x]), dx * dx + dy * dy)
            }
        }
    }
}
