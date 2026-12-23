import Foundation

/// A point in picture pixels.
public struct Point: Hashable, Codable, Sendable {
    public var x: Double
    public var y: Double

    public init(x: Double, y: Double) {
        self.x = x
        self.y = y
    }

    static func - (a: Point, b: Point) -> Point { Point(x: a.x - b.x, y: a.y - b.y) }
    static func + (a: Point, b: Point) -> Point { Point(x: a.x + b.x, y: a.y + b.y) }
    static func * (a: Point, k: Double) -> Point { Point(x: a.x * k, y: a.y * k) }
    func dot(_ other: Point) -> Double { x * other.x + y * other.y }
    var length: Double { dot(self).squareRoot() }
    var isZero: Bool { x == 0 && y == 0 }

    var unit: Point {
        let l = length
        return l > 1e-12 ? Point(x: x / l, y: y / l) : Point(x: 0, y: 0)
    }
}

/// Least-squares cubic fitting after Schneider, with its own stack.
struct CurveFitter {
    private struct Cubic {
        var p0: Point
        var p1: Point
        var p2: Point
        var p3: Point

        func value(_ t: Double) -> Point {
            let s = 1 - t
            let a = s * s * s, b = 3 * s * s * t, c = 3 * s * t * t, d = t * t * t
            return Point(x: a * p0.x + b * p1.x + c * p2.x + d * p3.x, y: a * p0.y + b * p1.y + c * p2.y + d * p3.y)
        }
    }

    private struct Job {
        var from: Int
        var to: Int
        var startTangent: Point
        var endTangent: Point
    }

    /// Appends six floats per cubic for the points `from...to`.
    static func fit(_ points: [Point], from: Int, to: Int, startTangent: Point, endTangent: Point, tolerance: Double, output: inout [Float]) {
        var stack = [Job(from: from, to: to, startTangent: startTangent, endTangent: endTangent)]
        let limit = tolerance * tolerance
        var u = [Double]()
        while let job = stack.popLast() {
            if job.to - job.from == 1 {
                append(short(points[job.from], points[job.to], job.startTangent, job.endTangent), to: &output)
                continue
            }
            parametrise(points, job, &u)
            var cubic = solve(points, job, u)
            var (error, split) = worst(points, job, u, cubic)
            var tries = 0
            while tries < 4 && error > limit && error < 16 * limit {
                improve(points, job, &u, cubic)
                cubic = solve(points, job, u)
                (error, split) = worst(points, job, u, cubic)
                tries += 1
            }
            if error <= limit {
                append(cubic, to: &output)
                continue
            }
            let forward = tangent(points, split, step: 1, from: job.from, to: job.to)
            let backward = tangent(points, split, step: -1, from: job.from, to: job.to)
            var centre = (forward - backward).unit
            if centre.isZero { centre = forward }
            stack.append(Job(from: split, to: job.to, startTangent: centre, endTangent: job.endTangent))
            stack.append(Job(from: job.from, to: split, startTangent: job.startTangent, endTangent: centre * -1))
        }
    }

    /// Direction from point `i` to the third point after it (or before it), so one crooked step does not decide.
    static func tangent(_ points: [Point], _ i: Int, step: Int, from: Int, to: Int) -> Point {
        let j = min(to, max(from, i + step * 3))
        let direction = (points[j] - points[i]).unit
        if direction.isZero && i + step >= from && i + step <= to { return (points[i + step] - points[i]).unit }
        return direction
    }

    private static func short(_ a: Point, _ b: Point, _ t0: Point, _ t1: Point) -> Cubic {
        let l = (b - a).length / 3
        return Cubic(p0: a, p1: a + t0 * l, p2: b + t1 * l, p3: b)
    }

    private static func append(_ cubic: Cubic, to output: inout [Float]) {
        output.append(Float(cubic.p1.x))
        output.append(Float(cubic.p1.y))
        output.append(Float(cubic.p2.x))
        output.append(Float(cubic.p2.y))
        output.append(Float(cubic.p3.x))
        output.append(Float(cubic.p3.y))
    }

    private static func parametrise(_ points: [Point], _ job: Job, _ u: inout [Double]) {
        u.removeAll(keepingCapacity: true)
        u.append(0)
        var sum = 0.0
        for i in (job.from + 1)...job.to {
            sum += (points[i] - points[i - 1]).length
            u.append(sum)
        }
        let length = sum < 1e-9 ? 1 : sum
        for i in 1..<u.count { u[i] /= length }
        u[u.count - 1] = 1
    }

    private static func solve(_ points: [Point], _ job: Job, _ u: [Double]) -> Cubic {
        let a = points[job.from], z = points[job.to], t0 = job.startTangent, t1 = job.endTangent
        var c00 = 0.0, c01 = 0.0, c11 = 0.0, x0 = 0.0, x1 = 0.0
        for i in 0..<u.count {
            let t = u[i], s = 1 - t
            let b0 = s * s * s, b1 = 3 * s * s * t, b2 = 3 * s * t * t, b3 = t * t * t
            let a0 = t0 * b1, a1 = t1 * b2, p = points[job.from + i]
            let rest = Point(x: p.x - (a.x * (b0 + b1) + z.x * (b2 + b3)), y: p.y - (a.y * (b0 + b1) + z.y * (b2 + b3)))
            c00 += a0.dot(a0)
            c01 += a0.dot(a1)
            c11 += a1.dot(a1)
            x0 += a0.dot(rest)
            x1 += a1.dot(rest)
        }
        let determinant = c00 * c11 - c01 * c01
        var l0 = 0.0, l1 = 0.0
        if abs(determinant) > 1e-12 {
            l0 = (x0 * c11 - x1 * c01) / determinant
            l1 = (c00 * x1 - c01 * x0) / determinant
        }
        let chord = (z - a).length
        if l0 < 1e-3 * chord || l1 < 1e-3 * chord || l0 > 2 * chord || l1 > 2 * chord || chord < 1e-9 {
            l0 = chord / 3
            l1 = chord / 3
        }
        return Cubic(p0: a, p1: a + t0 * l0, p2: z + t1 * l1, p3: z)
    }

    private static func worst(_ points: [Point], _ job: Job, _ u: [Double], _ cubic: Cubic) -> (Double, Int) {
        var most = 0.0
        var split = job.from + u.count / 2
        for i in 1..<(u.count - 1) {
            let d = cubic.value(u[i]) - points[job.from + i]
            let error = d.dot(d)
            if error > most {
                most = error
                split = job.from + i
            }
        }
        return (most, split)
    }

    /// One Newton step per point towards the closest position on the curve.
    private static func improve(_ points: [Point], _ job: Job, _ u: inout [Double], _ b: Cubic) {
        let d0 = (b.p1 - b.p0) * 3, d1 = (b.p2 - b.p1) * 3, d2 = (b.p3 - b.p2) * 3
        let e0 = (d1 - d0) * 2, e1 = (d2 - d1) * 2
        for i in 1..<(u.count - 1) {
            let t = u[i], s = 1 - t
            let q = b.value(t) - points[job.from + i]
            let w0: Double = s * s, w1: Double = 2 * s * t, w2: Double = t * t
            let first = d0 * w0 + d1 * w1 + d2 * w2
            let second = e0 * s + e1 * t
            let denominator = first.dot(first) + q.dot(second)
            if abs(denominator) > 1e-12 {
                let v = t - q.dot(first) / denominator
                if v >= 0 && v <= 1 { u[i] = v }
            }
        }
    }
}
