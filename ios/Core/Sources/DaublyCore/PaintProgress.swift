import Foundation

/// What has been painted so far, in which order, and the counters around it. A small value that is saved after every few strokes.
public struct PaintProgress: Equatable, Sendable {
    /// Painted regions, oldest first. The time-lapse plays them in this order.
    public private(set) var order: [UInt16] = []
    /// Per region.
    public private(set) var isPainted: [Bool]
    /// Unpainted regions left per colour.
    public private(set) var left: [Int]
    /// Active painting time in seconds.
    public var seconds: Double = 0
    /// Hints that were used, and hints that were earned on top of the free ones.
    public private(set) var hintsUsed = 0
    public private(set) var hintsEarned = 0

    /// Free hints for every picture, and how many a rewarded ad adds.
    public static let freeHints = 3
    public static let hintsPerReward = 5

    private let regionColors: [UInt8]

    public init(canvas: PaintCanvas) {
        regionColors = canvas.regionColors
        isPainted = [Bool](repeating: false, count: canvas.regionCount)
        left = canvas.regionsByColor.map { $0.count }
    }

    // MARK: Reading

    public var paintedCount: Int { order.count }
    public var regionCount: Int { regionColors.count }
    public var isComplete: Bool { order.count == regionColors.count }
    public var isStarted: Bool { !order.isEmpty }
    /// 0 to 1, by number of regions.
    public var fraction: Double { regionColors.isEmpty ? 0 : Double(order.count) / Double(regionColors.count) }
    public var hintsLeft: Int { max(0, Self.freeHints + hintsEarned - hintsUsed) }

    /// Rounded down, so 100 only appears when everything is painted. At least 1 after the first stroke.
    public var percent: Int {
        if isComplete { return 100 }
        return isStarted ? max(1, Int(fraction * 100)) : 0
    }

    public func isDone(color: Int) -> Bool {
        left.indices.contains(color) && left[color] == 0
    }

    public func total(color: Int, canvas: PaintCanvas) -> Int { canvas.regionsByColor[color].count }

    /// The next unfinished colour after `color`, starting again at the lightest. Pass -1 to begin with the lightest. Nil when all are done.
    public func nextOpenColor(after color: Int) -> Int? {
        let count = left.count
        guard count > 0 else { return nil }
        for step in 1...count {
            let candidate = (max(-1, color) + step) % count
            if left[candidate] > 0 { return candidate }
        }
        return nil
    }

    // MARK: Changing

    /// Returns false when the region was painted already or does not exist.
    @discardableResult
    public mutating func paint(_ region: Int) -> Bool {
        guard isPainted.indices.contains(region), !isPainted[region] else { return false }
        isPainted[region] = true
        order.append(UInt16(region))
        left[Int(regionColors[region])] -= 1
        return true
    }

    /// Takes the last region off again and returns it.
    @discardableResult
    public mutating func undo() -> Int? {
        guard let last = order.popLast() else { return nil }
        let region = Int(last)
        isPainted[region] = false
        left[Int(regionColors[region])] += 1
        return region
    }

    public mutating func startOver() {
        while undo() != nil {}
        seconds = 0
    }

    /// Returns false when no hint is left.
    public mutating func useHint() -> Bool {
        guard hintsLeft > 0 else { return false }
        hintsUsed += 1
        return true
    }

    public mutating func earnHints(_ count: Int = PaintProgress.hintsPerReward) {
        hintsEarned += count
    }

    // MARK: Hints

    /// The closest unpainted region of a colour, measured from a point in the picture.
    public func nearestOpen(color: Int, to point: Point, canvas: PaintCanvas) -> Int? {
        guard canvas.regionsByColor.indices.contains(color) else { return nil }
        var best = Double.greatestFiniteMagnitude
        var hit: Int?
        for region in canvas.regionsByColor[color] where !isPainted[region] {
            guard let spot = canvas.spots(of: region).first else { continue }
            let d = Point(x: Double(spot.x), y: Double(spot.y)) - point
            if d.dot(d) < best {
                best = d.dot(d)
                hit = region
            }
        }
        return hit
    }

    /// The largest unpainted region of a colour.
    public func largestOpen(color: Int, canvas: PaintCanvas) -> Int? {
        guard canvas.regionsByColor.indices.contains(color) else { return nil }
        return canvas.regionsByColor[color].first { !isPainted[$0] }
    }

    // MARK: Saving

    /// Version, seconds, hints and the order, two bytes per painted region.
    public func encoded() -> Data {
        var out = ByteWriter()
        out.u8(1)
        out.u16(regionColors.count)
        out.u32(Int(min(4_000_000, max(0, seconds))))
        out.u16(min(65535, hintsUsed))
        out.u16(min(65535, hintsEarned))
        out.u16(order.count)
        for region in order { out.u16(Int(region)) }
        return Data(out.bytes)
    }

    /// Nil when the data belongs to another canvas or is damaged.
    public init?(_ data: Data, canvas: PaintCanvas) {
        self.init(canvas: canvas)
        var input = ByteReader([UInt8](data))
        do {
            let version = try input.u8(), regions = try input.u16()
            guard version == 1, regions == canvas.regionCount else { return nil }
            seconds = Double(try input.u32())
            hintsUsed = try input.u16()
            hintsEarned = try input.u16()
            let count = try input.u16()
            for _ in 0..<count {
                let region = try input.u16()
                guard paint(region) else { return nil }
            }
        } catch {
            return nil
        }
    }
}
