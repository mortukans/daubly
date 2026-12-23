import Foundation

/// Stage 4b: staircases of pixel edges become smooth cubics. Junctions settle a little, but stay shared.
struct ArcSmoother {
    let graph: BorderGraph
    let width: Int
    let height: Int
    let sigma: Double
    let tolerance: Double
    let limit: Double

    /// Arc `a` is `curve[start[a]..<start[a + 1]]`: x, y of its first point, then six floats per cubic.
    func run() -> (start: [Int32], curve: [Float]) {
        let shift = settledJunctions()
        let kernel = gaussian()
        var start = [Int32](), curve = [Float]()
        for arc in 0..<graph.arcCount {
            start.append(Int32(curve.count))
            let raw = latticePoints(arc)
            if graph.arcIsBorder[arc] {
                appendStraight(raw, to: &curve)
            } else {
                appendCurved(raw, closed: graph.arcIsClosed[arc], shift: shift, kernel: kernel, to: &curve)
            }
        }
        start.append(Int32(curve.count))
        return (start, curve)
    }

    private func latticePoints(_ arc: Int) -> [Point] {
        let from = Int(graph.latticeStart[arc]), to = Int(graph.latticeStart[arc + 1])
        return (from..<to).map { Point(x: Double(graph.lattice[$0 * 2]), y: Double(graph.lattice[$0 * 2 + 1])) }
    }

    private func vertex(_ p: Point) -> Int { Int(p.y) * (width + 1) + Int(p.x) }

    /// Each junction moves towards the mean of the arcs that meet there, at most 0.8 px. On the picture edge it stays.
    private func settledJunctions() -> [Int: Point] {
        var sums = [Int: (x: Float, y: Float, n: Float)]()
        for arc in 0..<graph.arcCount where !graph.arcIsClosed[arc] {
            let points = latticePoints(arc)
            let m = points.count - 1
            let step = max(1, m < 6 ? m / 2 : 3)
            for (end, inside) in [(points[0], points[step]), (points[m], points[m - step])] {
                var sum = sums[vertex(end)] ?? (x: 0, y: 0, n: 0)
                sum.x += Float(inside.x - end.x)
                sum.y += Float(inside.y - end.y)
                sum.n += 1
                sums[vertex(end)] = sum
            }
        }
        var shift = [Int: Point]()
        for (vertex, sum) in sums {
            let x = vertex % (width + 1), y = vertex / (width + 1)
            if x == 0 || y == 0 || x == width || y == height { continue }
            var dx = sum.x / (sum.n + 1), dy = sum.y / (sum.n + 1)
            let length = (dx * dx + dy * dy).squareRoot()
            if length > 0.8 {
                dx *= 0.8 / length
                dy *= 0.8 / length
            }
            shift[vertex] = Point(x: Double(dx), y: Double(dy))
        }
        return shift
    }

    private func gaussian() -> [Double] {
        let reach = Int((sigma * 2.5).rounded(.up))
        var kernel = (0...reach).map { exp(-0.5 * Double($0 * $0) / (sigma * sigma)) }
        var sum = kernel[0]
        for i in 1...reach { sum += 2 * kernel[i] }
        for i in 0...reach { kernel[i] /= sum }
        return kernel
    }

    private func appendLine(_ a: Point, _ b: Point, to curve: inout [Float]) {
        let d = b - a
        curve.append(Float(a.x + d.x / 3))
        curve.append(Float(a.y + d.y / 3))
        curve.append(Float(a.x + d.x * 2 / 3))
        curve.append(Float(a.y + d.y * 2 / 3))
        curve.append(Float(b.x))
        curve.append(Float(b.y))
    }

    /// Along the picture edge: straight lines from corner to corner.
    private func appendStraight(_ raw: [Point], to curve: inout [Float]) {
        curve.append(Float(raw[0].x))
        curve.append(Float(raw[0].y))
        var last = 0
        for i in 1..<raw.count {
            if i < raw.count - 1 && raw[i] - raw[i - 1] == raw[i + 1] - raw[i] { continue }
            appendLine(raw[last], raw[i], to: &curve)
            last = i
        }
    }

    private func appendCurved(_ lattice: [Point], closed: Bool, shift: [Int: Point], kernel: [Double], to curve: inout [Float]) {
        var raw = lattice
        let last = raw.count - 1
        if !closed {
            if let move = shift[vertex(lattice[0])] { raw[0] = raw[0] + move }
            if let move = shift[vertex(lattice[last])] { raw[last] = raw[last] + move }
        }
        let points = smoothed(raw, closed: closed, kernel: kernel)
        curve.append(Float(points[0].x))
        curve.append(Float(points[0].y))
        if last == 1 {
            appendLine(points[0], points[1], to: &curve)
            return
        }
        let corners = self.corners(points)
        var startTangent = CurveFitter.tangent(points, 0, step: 1, from: 0, to: last)
        var endTangent = CurveFitter.tangent(points, last, step: -1, from: 0, to: last)
        if closed {
            // The seam of an island must not show.
            let f = 3 < last ? 3 : last - 1
            let across = (points[f] - points[last - f]).unit
            if !across.isZero {
                startTangent = across
                endTangent = across * -1
            }
        }
        var from = 0
        for i in 1...last where corners[i] || i == last {
            let end = i == last ? endTangent : CurveFitter.tangent(points, i, step: -1, from: from, to: i)
            CurveFitter.fit(points, from: from, to: i, startTangent: startTangent, endTangent: end, tolerance: tolerance, output: &curve)
            from = i
            if i < last { startTangent = CurveFitter.tangent(points, i, step: 1, from: i, to: last) }
        }
    }

    /// Gaussian along the arc. Open ends are mirrored through their end point, so they stay where they are.
    private func smoothed(_ raw: [Point], closed: Bool, kernel: [Double]) -> [Point] {
        let last = raw.count - 1
        func sample(_ j: Int) -> Point {
            if closed { return raw[((j % last) + last) % last] }
            if j < 0 { return raw[0] * 2 - raw[min(last, -j)] }
            if j > last { return raw[last] * 2 - raw[max(0, 2 * last - j)] }
            return raw[j]
        }
        var out = raw
        for i in 0...last {
            if !closed && (i == 0 || i == last) { continue }
            var sum = raw[i] * kernel[0]
            for q in 1..<kernel.count {
                sum = sum + sample(i - q) * kernel[q]
                sum = sum + sample(i + q) * kernel[q]
            }
            var move = sum - raw[i]
            let length = move.length
            if length > limit { move = move * (limit / length) }
            out[i] = raw[i] + move
        }
        return out
    }

    /// Sharp turns, for example on buildings, stay sharp.
    private func corners(_ points: [Point]) -> [Bool] {
        let n = points.count, reach = 4
        var cut = [Bool](repeating: false, count: n)
        if n <= 2 * reach { return cut }
        var turn = [Double](repeating: 2, count: n)
        for i in reach..<(n - reach) {
            turn[i] = (points[i] - points[i - reach]).unit.dot((points[i + reach] - points[i]).unit)
        }
        for i in reach..<(n - reach) where turn[i] < 0.55 {
            var sharpest = true
            for q in max(reach, i - reach)...min(n - reach - 1, i + reach) where q != i {
                if turn[q] < turn[i] || (turn[q] == turn[i] && q < i) {
                    sharpest = false
                    break
                }
            }
            cut[i] = sharpest
        }
        return cut
    }
}
