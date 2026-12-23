import Foundation

/// One step of an outline.
public enum OutlineStep: Equatable, Sendable {
    case move(Point)
    case curve(Point, Point, Point)
    case close
}

/// A rectangle in picture pixels.
public struct Bounds: Equatable, Sendable {
    public var minX: Double
    public var minY: Double
    public var maxX: Double
    public var maxY: Double

    public init(minX: Double, minY: Double, maxX: Double, maxY: Double) {
        self.minX = minX
        self.minY = minY
        self.maxX = maxX
        self.maxY = maxY
    }

    public var width: Double { maxX - minX }
    public var height: Double { maxY - minY }

    mutating func include(_ x: Float, _ y: Float) {
        minX = min(minX, Double(x))
        minY = min(minY, Double(y))
        maxX = max(maxX, Double(x))
        maxY = max(maxY, Double(y))
    }
}

/// A finished paint-by-numbers canvas: palette, regions, shared outlines and number spots. Immutable.
/// Regions and colours are indices from 0; people see colour index + 1.
public struct PaintCanvas: Equatable, Sendable {
    public let width: Int
    public let height: Int
    /// Light to dark.
    public let palette: [RGBColor]
    /// Palette index of each region.
    public let regionColors: [UInt8]
    /// Region under each pixel, row by row.
    public let regionMap: [UInt16]

    let curveStart: [Int32]
    let curve: [Float]
    let arcIsBorder: [Bool]
    let ringRegion: [Int32]
    let ringStart: [Int32]
    let ringArcs: [Int32]
    let spotStart: [Int32]
    let spots: [NumberSpot]

    // Derived once.
    /// Pixels per region.
    public let areas: [Int]
    /// Smallest rectangle around each region's outline.
    public let bounds: [Bounds]
    /// Regions of each colour, largest first.
    public let regionsByColor: [[Int]]
    private let ringsOfRegion: [[Int32]]
    /// Region on the right-hand side of each arc, and on the left (-1 outside the picture).
    private let arcRight: [Int32]
    private let arcLeft: [Int32]

    public var regionCount: Int { regionColors.count }
    public var arcCount: Int { arcIsBorder.count }

    init(width: Int, height: Int, palette: [RGBColor], regionColors: [UInt8], regionMap: [UInt16],
         curveStart: [Int32], curve: [Float], arcIsBorder: [Bool],
         ringRegion: [Int32], ringStart: [Int32], ringArcs: [Int32],
         spotStart: [Int32], spots: [NumberSpot]) {
        self.width = width
        self.height = height
        self.palette = palette
        self.regionColors = regionColors
        self.regionMap = regionMap
        self.curveStart = curveStart
        self.curve = curve
        self.arcIsBorder = arcIsBorder
        self.ringRegion = ringRegion
        self.ringStart = ringStart
        self.ringArcs = ringArcs
        self.spotStart = spotStart
        self.spots = spots

        let count = regionColors.count
        var areas = [Int](repeating: 0, count: count)
        regionMap.withUnsafeBufferPointer { map in
            areas.withUnsafeMutableBufferPointer { sums in
                for region in map { sums[Int(region)] += 1 }
            }
        }
        self.areas = areas
        var rings = [[Int32]](repeating: [], count: count)
        for (ring, region) in ringRegion.enumerated() { rings[Int(region)].append(Int32(ring)) }
        ringsOfRegion = rings
        var right = [Int32](repeating: -1, count: arcIsBorder.count), left = right
        for (ring, region) in ringRegion.enumerated() {
            for i in Int(ringStart[ring])..<Int(ringStart[ring + 1]) {
                let arc = Int(ringArcs[i] >> 1)
                if ringArcs[i] & 1 == 0 { right[arc] = region } else { left[arc] = region }
            }
        }
        arcRight = right
        arcLeft = left
        bounds = rings.map { Self.bounds(of: $0, ringStart: ringStart, ringArcs: ringArcs, curveStart: curveStart, curve: curve) }
        var byColor = [[Int]](repeating: [], count: palette.count)
        for region in 0..<count { byColor[Int(regionColors[region])].append(region) }
        regionsByColor = byColor.map { list in list.sorted { areas[$0] != areas[$1] ? areas[$0] > areas[$1] : $0 < $1 } }
    }

    /// Control points enclose their curve, so this is a safe, slightly generous rectangle.
    private static func bounds(of rings: [Int32], ringStart: [Int32], ringArcs: [Int32], curveStart: [Int32], curve: [Float]) -> Bounds {
        var box = Bounds(minX: .greatestFiniteMagnitude, minY: .greatestFiniteMagnitude, maxX: -.greatestFiniteMagnitude, maxY: -.greatestFiniteMagnitude)
        for ring in rings {
            for i in Int(ringStart[Int(ring)])..<Int(ringStart[Int(ring) + 1]) {
                let arc = Int(ringArcs[i] >> 1)
                var j = Int(curveStart[arc])
                let end = Int(curveStart[arc + 1])
                while j + 1 < end {
                    box.include(curve[j], curve[j + 1])
                    j += 2
                }
            }
        }
        return box
    }

    /// Number spots of a region, widest place first.
    public func spots(of region: Int) -> ArraySlice<NumberSpot> {
        spots[Int(spotStart[region])..<Int(spotStart[region + 1])]
    }

    /// The two regions an arc separates. The second one is nil on the edge of the picture.
    public func sides(ofArc arc: Int) -> (Int, Int?) {
        let right = Int(arcRight[arc]), left = Int(arcLeft[arc])
        return right >= 0 ? (right, left >= 0 ? left : nil) : (max(0, left), nil)
    }

    /// Every arc that belongs to the outline of a region.
    public func arcs(of region: Int) -> [Int] {
        var list = [Int]()
        for ring in ringsOfRegion[region] {
            for i in Int(ringStart[Int(ring)])..<Int(ringStart[Int(ring) + 1]) { list.append(Int(ringArcs[i] >> 1)) }
        }
        return list
    }

    /// The region at a picture position, or nil outside.
    public func region(atX x: Double, y: Double) -> Int? {
        guard x >= 0, y >= 0, x < Double(width), y < Double(height) else { return nil }
        return Int(regionMap[Int(y) * width + Int(x)])
    }

    // MARK: Outlines

    private func point(_ index: Int) -> Point {
        Point(x: Double(curve[index]), y: Double(curve[index + 1]))
    }

    /// Outline of a region: the outer ring and any holes. Fill it with the even-odd or the non-zero rule, both give the same.
    public func forEachOutlineStep(of region: Int, _ body: (OutlineStep) -> Void) {
        for ring in ringsOfRegion[region] {
            let from = Int(ringStart[Int(ring)]), to = Int(ringStart[Int(ring) + 1])
            for i in from..<to {
                let arc = Int(ringArcs[i] >> 1), reversed = ringArcs[i] & 1 == 1
                forEachStep(ofArc: arc, reversed: reversed, includeMove: i == from, body)
            }
            body(.close)
        }
    }

    /// Every border exactly once, for drawing lines.
    public func forEachArcStep(of arc: Int, _ body: (OutlineStep) -> Void) {
        forEachStep(ofArc: arc, reversed: false, includeMove: true, body)
    }

    private func forEachStep(ofArc arc: Int, reversed: Bool, includeMove: Bool, _ body: (OutlineStep) -> Void) {
        let start = Int(curveStart[arc]), end = Int(curveStart[arc + 1])
        if !reversed {
            if includeMove { body(.move(point(start))) }
            var i = start + 2
            while i < end {
                body(.curve(point(i), point(i + 2), point(i + 4)))
                i += 6
            }
        } else {
            if includeMove { body(.move(point(end - 2))) }
            var i = end - 6
            while i > start {
                body(.curve(point(i + 2), point(i), point(i - 2)))
                i -= 6
            }
        }
    }
}
