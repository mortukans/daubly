import Foundation

/// When each region appears in the time-lapse. Independent of drawing, so it can be tested.
public struct TimeLapsePlan: Equatable, Sendable {
    public let count: Int
    public let framesPerSecond: Int
    /// The numbered canvas stands still before the first stroke.
    public let intro: Double
    public let painting: Double
    /// The finished picture stands still at the end.
    public let outro: Double
    /// How long the paint needs to flow into one region.
    public let flow: Double

    public init(count: Int, framesPerSecond: Int = 30, intro: Double = 0.7, painting: Double = 7.3, outro: Double = 2.0, flow: Double = 0.45) {
        self.count = count
        self.framesPerSecond = framesPerSecond
        self.intro = intro
        self.painting = painting
        self.outro = outro
        self.flow = flow
    }

    public var duration: Double { intro + painting + outro }
    public var frameCount: Int { Int((duration * Double(framesPerSecond)).rounded()) }

    /// Slower at the beginning and the end, faster in the middle.
    public func start(of index: Int) -> Double {
        guard count > 1 else { return intro }
        let p = Double(index) / Double(count - 1)
        let eased = p + 0.55 * sin(2 * Double.pi * p) / (2 * Double.pi)
        return intro + eased * (painting - flow)
    }

    /// 0 = still numbered, 1 = fully painted.
    public func progress(of index: Int, at time: Double) -> Double {
        let raw = (time - start(of: index)) / flow
        return min(1, max(0, raw))
    }

    /// Regions before this one are fully painted at `time`.
    public func finished(at time: Double) -> Int {
        var low = 0, high = count
        while low < high {
            let middle = (low + high) / 2
            if progress(of: middle, at: time) >= 1 { low = middle + 1 } else { high = middle }
        }
        return low
    }

    /// Regions from this one on have not started at `time`.
    public func started(at time: Double) -> Int {
        var low = 0, high = count
        while low < high {
            let middle = (low + high) / 2
            if start(of: middle) < time { low = middle + 1 } else { high = middle }
        }
        return low
    }
}
