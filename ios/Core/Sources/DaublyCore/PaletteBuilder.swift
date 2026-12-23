import Foundation

/// Stage 2: weighted k-means in OKLab on a histogram, with a third more colours than wanted,
/// then the least useful ones are merged.
enum PaletteBuilder {
    private static let bins = 40

    /// Colours as three floats each, sorted from light to dark.
    static func build(_ plane: LabPlane, mask: SubjectMask?, wanted: Int, tuning: ConversionTuning, seed: UInt64) -> [Lab] {
        let (points, weights) = histogram(plane, mask: mask)
        let m = weights.count
        let k = min(m, wanted + (wanted + 2) / 3)
        guard k > 0 else { return [Lab(l: 1, a: 0, b: 0)] }
        var random = SplitMix64(seed: seed)
        var best = [Lab]()
        var bestError = Double.greatestFiniteMagnitude
        for _ in 0..<tuning.restarts {
            var centers = seeds(points, weights, count: k, random: &random)
            let error = refine(&centers, points: points, weights: weights)
            if error < bestError {
                bestError = error
                best = centers
            }
        }
        merge(&best, points: points, weights: weights, wanted: wanted, minimumDistance: tuning.minimumDistance)
        return sortedLightToDark(best)
    }

    /// Stable insertion sort, so equal lightness keeps its order.
    static func sortedLightToDark(_ colors: [Lab]) -> [Lab] {
        var out = colors
        for i in stride(from: 1, to: out.count, by: 1) {
            let value = out[i]
            var j = i - 1
            while j >= 0 && out[j].l < value.l {
                out[j + 1] = out[j]
                j -= 1
            }
            out[j + 1] = value
        }
        return out
    }

    private static func histogram(_ plane: LabPlane, mask: SubjectMask?) -> ([Lab], [Double]) {
        let table = Plane<Double>(count: bins * bins * bins * 4, repeating: 0)
        defer { withExtendedLifetime(table) {} }
        let size = Float(bins), lab = plane.p
        for i in 0..<plane.count {
            let p = lab + i * 3
            let l = min(bins - 1, max(0, Int(p[0] * size)))
            let a = min(bins - 1, max(0, Int((p[1] + 0.3) / 0.6 * size)))
            let b = min(bins - 1, max(0, Int((p[2] + 0.35) / 0.6 * size)))
            let w: Double = mask.map { Double(SubjectMask.weight(Float($0.values[i]), low: 0.4, high: 8)) } ?? 1
            let q = table.p + ((l * bins + a) * bins + b) * 4
            q[0] += w
            q[1] += w * Double(p[0])
            q[2] += w * Double(p[1])
            q[3] += w * Double(p[2])
        }
        var points = [Lab](), weights = [Double]()
        for i in 0..<(bins * bins * bins) {
            let q = table.p + i * 4
            if q[0] < 1 { continue }
            let color = Lab(l: Float(q[1] / q[0]), a: Float(q[2] / q[0]), b: Float(q[3] / q[0]))
            let chroma = (Double(color.a) * Double(color.a) + Double(color.b) * Double(color.b)).squareRoot()
            points.append(color)
            let darkness: Double = max(0, 0.35 - Double(color.l))
            let interest: Double = 1 + 3 * chroma + 0.8 * darkness
            weights.append(pow(q[0], 0.62) * interest)
        }
        return (points, weights)
    }

    /// k-means++ start.
    private static func seeds(_ points: [Lab], _ weights: [Double], count k: Int, random: inout SplitMix64) -> [Lab] {
        let m = points.count
        var total = 0.0
        for weight in weights { total += weight }
        var pick = random.unit() * total
        var j = 0
        while j < m - 1 && pick >= weights[j] {
            pick -= weights[j]
            j += 1
        }
        var centers = [points[j]]
        var nearest = points.map { Double(ColorMath.distanceSquared($0, points[j])) }
        while centers.count < k {
            total = 0
            for i in 0..<m { total += weights[i] * nearest[i] }
            pick = random.unit() * total
            j = 0
            while j < m - 1 && pick >= weights[j] * nearest[j] {
                pick -= weights[j] * nearest[j]
                j += 1
            }
            let center = points[j]
            centers.append(center)
            for i in 0..<m { nearest[i] = min(nearest[i], Double(ColorMath.distanceSquared(points[i], center))) }
        }
        return centers
    }

    static func nearest(_ color: Lab, in colors: [Lab]) -> (index: Int, distanceSquared: Float) {
        var index = 0
        var best = Float.greatestFiniteMagnitude
        for i in 0..<colors.count {
            let d = ColorMath.distanceSquared(color, colors[i])
            if d < best {
                best = d
                index = i
            }
        }
        return (index, best)
    }

    private static func refine(_ centers: inout [Lab], points: [Lab], weights: [Double]) -> Double {
        let k = centers.count
        var error = 0.0
        for _ in 0..<24 {
            var sum = [Double](repeating: 0, count: k * 4)
            error = 0
            for i in 0..<points.count {
                let hit = nearest(points[i], in: centers)
                let w = weights[i], q = hit.index * 4
                error += w * Double(hit.distanceSquared)
                sum[q] += w
                sum[q + 1] += w * Double(points[i].l)
                sum[q + 2] += w * Double(points[i].a)
                sum[q + 3] += w * Double(points[i].b)
            }
            var moved = 0.0
            for f in 0..<k where sum[f * 4] > 0 {
                let w = sum[f * 4]
                let new = Lab(l: Float(sum[f * 4 + 1] / w), a: Float(sum[f * 4 + 2] / w), b: Float(sum[f * 4 + 3] / w))
                moved += Double(abs(new.l - centers[f].l)) + Double(abs(new.a - centers[f].a)) + Double(abs(new.b - centers[f].b))
                centers[f] = new
            }
            if moved < 1e-5 { break }
        }
        return error
    }

    /// First down to the wanted number, small or close colours first, then until no two are alike.
    private static func merge(_ colors: inout [Lab], points: [Lab], weights: [Double], wanted: Int, minimumDistance: Float) {
        var mass = [Double](repeating: 0, count: colors.count)
        for i in 0..<points.count { mass[nearest(points[i], in: colors).index] += weights[i] }
        while colors.count > 2 {
            var best = Float.greatestFiniteMagnitude
            var x = 0, y = 1
            let tooMany = colors.count > wanted
            for i in 0..<colors.count {
                for j in (i + 1)..<max(i + 1, colors.count) {
                    var d = ColorMath.distanceSquared(colors[i], colors[j])
                    if tooMany { d *= Float(mass[i] * mass[j] / max(mass[i] + mass[j], 1e-9)) }
                    if d < best {
                        best = d
                        x = i
                        y = j
                    }
                }
            }
            if !tooMany && best >= minimumDistance * minimumDistance { break }
            let total = max(mass[x] + mass[y], 1e-9)
            let u = Float(mass[x] / total), v = Float(mass[y] / total)
            colors[x] = Lab(l: colors[x].l * u + colors[y].l * v, a: colors[x].a * u + colors[y].a * v, b: colors[x].b * u + colors[y].b * v)
            mass[x] += mass[y]
            colors.remove(at: y)
            mass.remove(at: y)
        }
    }
}
