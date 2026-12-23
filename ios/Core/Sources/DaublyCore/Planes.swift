import Foundation

/// A picture as premultiplied sRGB RGBA, 8 bits per channel, no row padding.
public struct PixelImage: Equatable, Sendable {
    public let width: Int
    public let height: Int
    public let rgba: [UInt8]

    /// Nil when the sizes do not fit together.
    public init?(width: Int, height: Int, rgba: [UInt8]) {
        guard width > 0, height > 0, rgba.count == width * height * 4 else { return nil }
        self.width = width
        self.height = height
        self.rgba = rgba
    }
}

/// How much each pixel matters: 0 background, 128 ordinary, 255 face. Must have the working size.
public struct SubjectMask: Equatable, Sendable {
    public let width: Int
    public let height: Int
    public let values: [UInt8]

    public init?(width: Int, height: Int, values: [UInt8]) {
        guard width > 0, height > 0, values.count == width * height else { return nil }
        self.width = width
        self.height = height
        self.values = values
    }

    /// Piecewise linear: `low` at 0, one at 128, `high` at 255.
    @inline(__always)
    static func weight(_ value: Float, low: Float, high: Float) -> Float {
        value < 128 ? low + (1 - low) * (value / 128) : 1 + (high - 1) * ((value - 128) / 127)
    }
}

/// Owns a block of memory for the hot loops. Raw pointers stay fast in debug builds too, arrays would not.
/// Whoever uses `p` must keep the plane alive; the pipeline holds every plane until its stage is over.
final class Plane<Element> {
    let p: UnsafeMutablePointer<Element>
    let count: Int

    init(count: Int, repeating value: Element) {
        self.count = max(1, count)
        p = UnsafeMutablePointer<Element>.allocate(capacity: self.count)
        p.initialize(repeating: value, count: self.count)
    }

    deinit {
        p.deinitialize(count: count)
        p.deallocate()
    }

    func array(count wanted: Int) -> [Element] {
        Array(UnsafeBufferPointer(start: p, count: min(wanted, count)))
    }
}

/// Lightness and two colour axes per pixel, interleaved.
final class LabPlane {
    let width: Int
    let height: Int
    let values: Plane<Float>
    var p: UnsafeMutablePointer<Float> { values.p }
    var count: Int { width * height }

    init(width: Int, height: Int) {
        self.width = width
        self.height = height
        values = Plane<Float>(count: width * height * 3, repeating: 0)
    }
}

/// Sorts keys in place, byte by byte. Much faster than a comparison sort for the border lists.
enum RadixSort {
    static func sort(_ keys: UnsafeMutablePointer<UInt64>, count: Int) {
        guard count > 1 else { return }
        var top: UInt64 = 0
        for i in 0..<count { top |= keys[i] }
        let spare = Plane<UInt64>(count: count, repeating: 0)
        let bucket = Plane<Int>(count: 257, repeating: 0)
        defer { withExtendedLifetime((spare, bucket)) {} }
        var from = keys, to = spare.p
        var shift: UInt64 = 0
        while shift < 64 && (top >> shift) != 0 {
            for i in 0..<257 { bucket.p[i] = 0 }
            for i in 0..<count { bucket.p[Int((from[i] >> shift) & 0xFF) + 1] += 1 }
            for i in 0..<256 { bucket.p[i + 1] += bucket.p[i] }
            for i in 0..<count {
                let digit = Int((from[i] >> shift) & 0xFF)
                to[bucket.p[digit]] = from[i]
                bucket.p[digit] += 1
            }
            swap(&from, &to)
            shift += 8
        }
        if from != keys {
            for i in 0..<count { keys[i] = from[i] }
        }
    }
}
