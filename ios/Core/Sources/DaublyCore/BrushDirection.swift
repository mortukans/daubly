import Foundation

/// How the bristles run in a painted region: along its long axis, as a painter would do it.
public enum BrushDirection: Equatable, Sendable {
    case horizontal
    /// From the lower left to the upper right.
    case rising
    case vertical
    /// From the upper left to the lower right.
    case falling
    /// Short dabs for small shapes.
    case dabs

    /// Regions with a smaller free circle get dabs. In picture pixels.
    public static let smallRadius: Float = 9

    /// One direction per region.
    public static func directions(for canvas: PaintCanvas) -> [BrushDirection] {
        let count = canvas.regionCount
        var sums = [Double](repeating: 0, count: count * 5)
        sums.withUnsafeMutableBufferPointer { sum in
            canvas.regionMap.withUnsafeBufferPointer { map in
                for y in 0..<canvas.height {
                    let v = Double(y)
                    for x in 0..<canvas.width {
                        let i = Int(map[y * canvas.width + x]) * 5, u = Double(x)
                        sum[i] += u
                        sum[i + 1] += v
                        sum[i + 2] += u * u
                        sum[i + 3] += v * v
                        sum[i + 4] += u * v
                    }
                }
            }
        }
        return (0..<count).map { region in
            guard let spot = canvas.spots(of: region).first, spot.radius >= smallRadius else { return .dabs }
            let n = Double(max(1, canvas.areas[region])), i = region * 5
            let mx = sums[i] / n, my = sums[i + 1] / n
            return direction(region: region, xx: sums[i + 2] / n - mx * mx, yy: sums[i + 3] / n - my * my, xy: sums[i + 4] / n - mx * my)
        }
    }

    /// From the second moments of a shape, y pointing down. Round shapes take turns between two directions,
    /// so that a sky of many clouds does not look machine made.
    static func direction(region: Int = 0, xx: Double, yy: Double, xy: Double) -> BrushDirection {
        let spread = ((xx - yy) * (xx - yy) + 4 * xy * xy).squareRoot()
        if spread < 0.12 * (xx + yy) { return region % 2 == 0 ? .rising : .horizontal }
        let angle = 0.5 * atan2(2 * xy, xx - yy) * 180 / Double.pi
        if abs(angle) <= 25 { return .horizontal }
        if abs(angle) >= 65 { return .vertical }
        return angle > 0 ? .falling : .rising
    }
}
