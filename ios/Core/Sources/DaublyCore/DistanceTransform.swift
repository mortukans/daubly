import Foundation

/// Exact Euclidean distances, two linear passes.
enum DistanceTransform {
    /// Squared distance from each pixel centre to the nearest centre of a pixel of another region, or outside the picture.
    static func insideRegions(_ region: UnsafePointer<Int32>, width w: Int, height h: Int, to out: UnsafeMutablePointer<Float>) {
        let column = Plane<Float>(count: w * h, repeating: 0)
        defer { withExtendedLifetime(column) {} }
        let col = column.p
        for x in 0..<w {
            var run: Float = 0
            for y in 0..<h {
                let i = y * w + x
                run = (y > 0 && region[i - w] == region[i]) ? run + 1 : 1
                col[i] = run
            }
            run = 0
            for y in stride(from: h - 1, through: 0, by: -1) {
                let i = y * w + x
                run = (y < h - 1 && region[i + w] == region[i]) ? run + 1 : 1
                col[i] = min(col[i], run)
            }
        }
        var envelope = Envelope(capacity: w + 2)
        for y in 0..<h {
            let base = y * w
            var a = 0
            while a < w {
                var b = a
                while b < w && region[base + b] == region[base + a] { b += 1 }
                let m = b - a + 2
                envelope.f[0] = 0
                envelope.f[m - 1] = 0
                for i in 1..<(m - 1) {
                    let d = Double(col[base + a + i - 1])
                    envelope.f[i] = d * d
                }
                envelope.build(count: m)
                var k = 0
                for q in 1..<(m - 1) { out[base + a + q - 1] = envelope.value(at: q, from: &k) }
                a = b
            }
        }
    }

    /// Squared distance to the nearest pixel that is set.
    static func toSet(_ set: UnsafePointer<UInt8>, width w: Int, height h: Int, to out: UnsafeMutablePointer<Float>) {
        let column = Plane<Float>(count: w * h, repeating: 0)
        defer { withExtendedLifetime(column) {} }
        let col = column.p, far: Float = 100_000
        for x in 0..<w {
            var run = far
            for y in 0..<h {
                let i = y * w + x
                run = set[i] != 0 ? 0 : run + 1
                col[i] = run
            }
            run = far
            for y in stride(from: h - 1, through: 0, by: -1) {
                let i = y * w + x
                run = set[i] != 0 ? 0 : run + 1
                col[i] = min(col[i], run)
            }
        }
        var envelope = Envelope(capacity: w)
        for y in 0..<h {
            let base = y * w
            for x in 0..<w {
                let d = Double(col[base + x])
                envelope.f[x] = d * d
            }
            envelope.build(count: w)
            var k = 0
            for q in 0..<w { out[base + q] = envelope.value(at: q, from: &k) }
        }
    }

    /// Lower envelope of parabolas.
    private struct Envelope {
        var f: [Double]
        private var v: [Int]
        private var z: [Double]

        init(capacity: Int) {
            f = [Double](repeating: 0, count: capacity + 1)
            v = [Int](repeating: 0, count: capacity + 1)
            z = [Double](repeating: 0, count: capacity + 2)
        }

        mutating func build(count m: Int) {
            var k = 0
            v[0] = 0
            z[0] = -1e20
            z[1] = 1e20
            for q in stride(from: 1, to: m, by: 1) {
                var s = 0.0
                while true {
                    let p = v[k]
                    s = ((f[q] + Double(q * q)) - (f[p] + Double(p * p))) / (2 * Double(q - p))
                    if s > z[k] || k == 0 { break }
                    k -= 1
                }
                if s <= z[k] {
                    v[k] = q
                } else {
                    k += 1
                    v[k] = q
                    z[k] = s
                }
                z[k + 1] = 1e20
            }
        }

        func value(at q: Int, from k: inout Int) -> Float {
            while z[k + 1] < Double(q) { k += 1 }
            let d = Double(q - v[k])
            return Float(d * d + f[v[k]])
        }
    }
}
