import Foundation

/// Where a number stands and how much room it has.
public struct NumberSpot: Equatable, Hashable, Sendable {
    public var x: Float
    public var y: Float
    /// Distance from the spot to the closest border, in picture pixels.
    public var radius: Float

    public init(x: Float, y: Float, radius: Float) {
        self.x = x
        self.y = y
        self.radius = radius
    }
}

/// Stage 5: numbers sit where a region is widest. Large and long regions get several.
enum LabelPlacer {
    static let maximumPerRegion = 12

    /// Region `r` owns `spots[start[r]..<start[r + 1]]`.
    static func place(_ region: UnsafePointer<Int32>, width w: Int, height h: Int, count: Int, spacing: Float) -> (start: [Int32], spots: [NumberSpot]) {
        let n = w * h
        let distance = Plane<Float>(count: n, repeating: 0), list = Plane<Int32>(count: n, repeating: 0)
        defer { withExtendedLifetime((distance, list)) {} }
        DistanceTransform.insideRegions(region, width: w, height: h, to: distance.p)
        var first = [Int](repeating: 0, count: count + 1)
        for i in 0..<n { first[Int(region[i]) + 1] += 1 }
        for r in 0..<count { first[r + 1] += first[r] }
        var fill = first
        for i in 0..<n {
            let r = Int(region[i])
            list.p[fill[r]] = Int32(i)
            fill[r] += 1
        }
        var start = [Int32](), spots = [NumberSpot]()
        for r in 0..<count {
            start.append(Int32(spots.count))
            var found = [(x: Int, y: Int)]()
            var widest: Float = 0
            while found.count < maximumPerRegion {
                var best: Float = 0
                var index = -1
                for t in first[r]..<first[r + 1] {
                    let i = Int(list.p[t])
                    if distance.p[i] <= best || isClose(i % w, i / w, found, spacing) { continue }
                    best = distance.p[i]
                    index = i
                }
                if index < 0 { break }
                let radius = best.squareRoot() - 0.5
                if found.isEmpty {
                    widest = radius
                } else if radius < 0.6 * widest || radius < 5 {
                    break
                }
                let (x, y) = middle(of: index, best: best, region: region, distance: distance.p, width: w, height: h)
                found.append((x, y))
                spots.append(NumberSpot(x: Float(x) + 0.5, y: Float(y) + 0.5, radius: distance.p[y * w + x].squareRoot() - 0.5))
            }
        }
        start.append(Int32(spots.count))
        return (start, spots)
    }

    private static func isClose(_ x: Int, _ y: Int, _ found: [(x: Int, y: Int)], _ spacing: Float) -> Bool {
        for spot in found {
            let dx = Float(spot.x - x), dy = Float(spot.y - y)
            if dx * dx + dy * dy < spacing * spacing { return true }
        }
        return false
    }

    /// The middle of a plateau of equally wide places.
    private static func middle(of index: Int, best: Float, region: UnsafePointer<Int32>, distance: UnsafeMutablePointer<Float>, width w: Int, height h: Int) -> (Int, Int) {
        let x = index % w, y = index / w, r = region[index]
        var x1 = x, y1 = y
        while x1 + 1 < w && region[y * w + x1 + 1] == r && distance[y * w + x1 + 1] == best { x1 += 1 }
        while y1 + 1 < h && region[(y1 + 1) * w + x] == r && distance[(y1 + 1) * w + x] == best { y1 += 1 }
        if x1 > x { return ((x + x1) / 2, y) }
        return (x, (y + y1) / 2)
    }
}
