import Foundation

/// Stage 1: from a photo to a calm, slightly stronger picture in OKLab.
enum Preparation {
    /// Long edge `longEdge`, same proportions, never below 8 pixels.
    static func workingSize(width: Int, height: Int, longEdge: Int) -> (width: Int, height: Int) {
        let k = Double(longEdge) / Double(max(width, height))
        let w = Int((Double(width) * k + 0.5).rounded(.down))
        let h = Int((Double(height) * k + 0.5).rounded(.down))
        return (max(8, w), max(8, h))
    }

    // MARK: Resampling

    /// Area average in linear light. Transparent parts lie on white paper.
    static func resample(_ image: PixelImage, width dw: Int, height dh: Int) -> LabPlane {
        let out = LabPlane(width: dw, height: dh)
        let sw = image.width, sh = image.height
        let sx = Double(sw) / Double(dw), sy = Double(sh) / Double(dh)
        let row = Plane<Double>(count: dw * 3, repeating: 0)
        defer { withExtendedLifetime(row) {} }
        image.rgba.withUnsafeBufferPointer { bytes in
            ColorMath.linear.withUnsafeBufferPointer { table in
                guard let src = bytes.baseAddress, let linear = table.baseAddress else { return }
                for y in 0..<dh {
                    let y0 = Double(y) * sy, y1 = Double(y + 1) * sy
                    for i in 0..<(dw * 3) { row.p[i] = 0 }
                    var weight = 0.0
                    for j in Int(y0)..<min(sh, Int(y1.rounded(.up))) {
                        let wy = min(y1, Double(j + 1)) - max(y0, Double(j))
                        if wy <= 0 { continue }
                        weight += wy
                        addRow(src + j * sw * 4, sourceWidth: sw, scale: sx, weight: wy, linear: linear, to: row.p, width: dw)
                    }
                    for x in 0..<dw {
                        let lab = ColorMath.lab(linearRed: row.p[x * 3] / weight, green: row.p[x * 3 + 1] / weight, blue: row.p[x * 3 + 2] / weight)
                        let q = out.p + (y * dw + x) * 3
                        q[0] = lab.l
                        q[1] = lab.a
                        q[2] = lab.b
                    }
                }
            }
        }
        return out
    }

    private static func addRow(_ src: UnsafePointer<UInt8>, sourceWidth sw: Int, scale sx: Double, weight wy: Double,
                               linear: UnsafePointer<Double>, to row: UnsafeMutablePointer<Double>, width dw: Int) {
        for x in 0..<dw {
            let x0 = Double(x) * sx, x1 = Double(x + 1) * sx
            var r = 0.0, g = 0.0, b = 0.0, w = 0.0
            for i in Int(x0)..<min(sw, Int(x1.rounded(.up))) {
                let wx = min(x1, Double(i + 1)) - max(x0, Double(i))
                if wx <= 0 { continue }
                let p = src + i * 4
                let white = 255 - Int(p[3])
                r += wx * linear[min(255, Int(p[0]) + white)]
                g += wx * linear[min(255, Int(p[1]) + white)]
                b += wx * linear[min(255, Int(p[2]) + white)]
                w += wx
            }
            row[x * 3] += wy * r / w
            row[x * 3 + 1] += wy * g / w
            row[x * 3 + 2] += wy * b / w
        }
    }

    // MARK: Tone

    /// Half-strength levels, a little more colour, and local contrast on lightness only,
    /// so that eyes and mouths survive a small palette.
    static func tone(_ plane: LabPlane, _ tuning: ConversionTuning) {
        let n = plane.count, w = plane.width, h = plane.height, lab = plane.p
        var histogram = [Int](repeating: 0, count: 1024)
        for i in 0..<n { histogram[min(1023, max(0, Int(lab[i * 3] * 1023)))] += 1 }
        let cut = n / 200
        var low = 0, high = 1023, sum = 0
        while low < 1023 {
            sum += histogram[low]
            if sum > cut { break }
            low += 1
        }
        sum = 0
        while high > 0 {
            sum += histogram[high]
            if sum > cut { break }
            high -= 1
        }
        var a = Float(low) / 1023, b = Float(high) / 1023
        if b - a < 0.25 {
            let middle = (a + b) / 2
            a = middle - 0.125
            b = middle + 0.125
        }
        let targetA = min(a, a + (0.12 - a) * tuning.levels)
        let targetB = max(b, b + (0.97 - b) * tuning.levels)
        let k = (targetB - targetA) / (b - a)
        for i in 0..<n {
            let old = lab[i * 3]
            let new = min(1, max(0, targetA + (old - a) * k))
            // Shadows that get lighter keep their strength of colour.
            let ratio: Float = old > 0.02 ? min(1.8, max(1, new / old)) : 1
            // Colours that are strong already stay as they are, otherwise they would turn neon.
            let x = lab[i * 3 + 1], y = lab[i * 3 + 2]
            let strong: Float = min(1, max(0, ((x * x + y * y).squareRoot() - 0.14) / 0.12))
            let boost: Float = tuning.vivid * (1 + 0.7 * (ratio - 1)) - 1
            let gain = 1 + boost * (1 - strong)
            lab[i * 3] = new
            lab[i * 3 + 1] *= gain
            lab[i * 3 + 2] *= gain
        }
        localContrast(lab, width: w, height: h, amount: tuning.local, limit: tuning.localLimit, radius: tuning.localRadius)
    }

    private static func localContrast(_ lab: UnsafeMutablePointer<Float>, width w: Int, height h: Int, amount: Float, limit: Float, radius: Int) {
        let n = w * h
        let light = Plane<Float>(count: n, repeating: 0), spare = Plane<Float>(count: n, repeating: 0)
        defer { withExtendedLifetime((light, spare)) {} }
        for i in 0..<n { light.p[i] = lab[i * 3] }
        for _ in 0..<3 {
            for y in 0..<h { boxBlur(from: light.p + y * w, to: spare.p + y * w, count: w, stride: 1, radius: radius) }
            for x in 0..<w { boxBlur(from: spare.p + x, to: light.p + x, count: h, stride: w, radius: radius) }
        }
        for i in 0..<n {
            let difference = min(limit, max(-limit, (lab[i * 3] - light.p[i]) * amount))
            lab[i * 3] = min(1, max(0, lab[i * 3] + difference))
        }
    }

    /// Running mean along one line.
    private static func boxBlur(from src: UnsafeMutablePointer<Float>, to dst: UnsafeMutablePointer<Float>, count n: Int, stride: Int, radius: Int) {
        var sum = 0.0
        var inside = 0
        for x in (-radius)..<n {
            let enter = x + radius, leave = x - radius - 1
            if enter < n {
                sum += Double(src[enter * stride])
                inside += 1
            }
            if leave >= 0 {
                sum -= Double(src[leave * stride])
                inside -= 1
            }
            if x >= 0 { dst[x * stride] = Float(sum / Double(inside)) }
        }
    }

    // MARK: Small blur

    /// Separable 1-2-1 blur.
    static func blur(_ plane: LabPlane, passes: Int) {
        let w = plane.width, h = plane.height, lab = plane.p
        let line = Plane<Float>(count: 3 * max(w, h), repeating: 0)
        defer { withExtendedLifetime(line) {} }
        for _ in 0..<passes {
            for y in 0..<h { blurLine(lab + y * w * 3, count: w, step: 3, line: line.p) }
            for x in 0..<w { blurLine(lab + x * 3, count: h, step: w * 3, line: line.p) }
        }
    }

    private static func blurLine(_ q: UnsafeMutablePointer<Float>, count n: Int, step: Int, line: UnsafeMutablePointer<Float>) {
        for i in 0..<n {
            line[i * 3] = q[i * step]
            line[i * 3 + 1] = q[i * step + 1]
            line[i * 3 + 2] = q[i * step + 2]
        }
        for i in 0..<n {
            let a = i > 0 ? i - 1 : 0, b = i < n - 1 ? i + 1 : i
            for c in 0..<3 {
                q[i * step + c] = 0.25 * line[a * 3 + c] + 0.5 * line[i * 3 + c] + 0.25 * line[b * 3 + c]
            }
        }
    }

    // MARK: Edge-preserving smoothing

    /// Domain transform in its recursive form. Outside the subject the same edge counts less, so the background gets calmer.
    static func smooth(_ plane: LabPlane, mask: SubjectMask?, _ tuning: ConversionTuning, checkpoint: () throws -> Void) rethrows {
        let w = plane.width, h = plane.height, lab = plane.p
        let dx = Plane<Float>(count: w * h, repeating: 1), dy = Plane<Float>(count: w * h, repeating: 1)
        defer { withExtendedLifetime((dx, dy)) {} }
        let k = tuning.sigmaS / tuning.sigmaR
        for y in 0..<h {
            for x in 0..<w {
                let i = y * w + x
                let e: Float = mask.map { SubjectMask.weight(Float($0.values[i]), low: tuning.calm, high: 1.5) } ?? 1
                if x > 0 { dx.p[i] = 1 + k * step(lab + i * 3, lab + (i - 1) * 3) * e }
                if y > 0 { dy.p[i] = 1 + k * step(lab + i * 3, lab + (i - w) * 3) * e }
            }
        }
        let rounds = tuning.rounds
        for round in 1...rounds {
            try checkpoint()
            let sigma = Double(tuning.sigmaS) * 3.0.squareRoot() * pow(2.0, Double(rounds - round)) / (pow(4.0, Double(rounds)) - 1).squareRoot()
            let la = Float(-(2.0.squareRoot()) / sigma)
            for y in 0..<h {
                let q = lab + y * w * 3, d = dx.p + y * w
                for x in stride(from: 1, to: w, by: 1) { pull(q + x * 3, towards: q + (x - 1) * 3, expf(la * d[x])) }
                for x in stride(from: w - 2, through: 0, by: -1) { pull(q + x * 3, towards: q + (x + 1) * 3, expf(la * d[x + 1])) }
            }
            for y in stride(from: 1, to: h, by: 1) {
                let q = lab + y * w * 3, d = dy.p + y * w
                for x in 0..<w { pull(q + x * 3, towards: q + (x - w) * 3, expf(la * d[x])) }
            }
            for y in stride(from: h - 2, through: 0, by: -1) {
                let q = lab + y * w * 3, d = dy.p + (y + 1) * w
                for x in 0..<w { pull(q + x * 3, towards: q + (x + w) * 3, expf(la * d[x])) }
            }
        }
    }

    @inline(__always)
    private static func step(_ p: UnsafeMutablePointer<Float>, _ q: UnsafeMutablePointer<Float>) -> Float {
        abs(p[0] - q[0]) + 1.6 * (abs(p[1] - q[1]) + abs(p[2] - q[2]))
    }

    @inline(__always)
    private static func pull(_ q: UnsafeMutablePointer<Float>, towards u: UnsafeMutablePointer<Float>, _ v: Float) {
        q[0] += v * (u[0] - q[0])
        q[1] += v * (u[1] - q[1])
        q[2] += v * (u[2] - q[2])
    }

    // MARK: Crisp edges

    /// Kuwahara filter with four quadrants on summed tables: a soft edge snaps to one side,
    /// so no thin in-between rings appear along it.
    static func crisp(_ plane: LabPlane, radius: Int) {
        let w = plane.width, h = plane.height, lab = plane.p, stride = w + 1
        let table = Plane<Double>(count: stride * (h + 1) * 4, repeating: 0)
        defer { withExtendedLifetime(table) {} }
        let t = table.p, hue = Double(ColorMath.hueWeight)
        for y in 0..<h {
            var r0 = 0.0, r1 = 0.0, r2 = 0.0, r3 = 0.0
            for x in 0..<w {
                let p = lab + (y * w + x) * 3
                let l = Double(p[0]), a = Double(p[1]), b = Double(p[2])
                r0 += l
                r1 += a
                r2 += b
                r3 += l * l + hue * (a * a + b * b)
                let q = t + ((y + 1) * stride + x + 1) * 4, u = t + (y * stride + x + 1) * 4
                q[0] = u[0] + r0
                q[1] = u[1] + r1
                q[2] = u[2] + r2
                q[3] = u[3] + r3
            }
        }
        for y in 0..<h {
            for x in 0..<w {
                var best = Double.greatestFiniteMagnitude
                var m0 = 0.0, m1 = 0.0, m2 = 0.0
                for quadrant in 0..<4 {
                    let right = quadrant & 1 != 0, below = quadrant & 2 != 0
                    let x0 = max(0, right ? x : x - radius), x1 = min(w - 1, right ? x + radius : x)
                    let y0 = max(0, below ? y : y - radius), y1 = min(h - 1, below ? y + radius : y)
                    let a = t + (y0 * stride + x0) * 4, b = t + (y0 * stride + x1 + 1) * 4
                    let c = t + ((y1 + 1) * stride + x0) * 4, d = t + ((y1 + 1) * stride + x1 + 1) * 4
                    let k = 1.0 / Double((x1 - x0 + 1) * (y1 - y0 + 1))
                    let v0 = (d[0] - b[0] - c[0] + a[0]) * k
                    let v1 = (d[1] - b[1] - c[1] + a[1]) * k
                    let v2 = (d[2] - b[2] - c[2] + a[2]) * k
                    let v3 = (d[3] - b[3] - c[3] + a[3]) * k
                    let variance = v3 - v0 * v0 - hue * (v1 * v1 + v2 * v2)
                    if variance < best - 1e-9 {
                        best = variance
                        m0 = v0
                        m1 = v1
                        m2 = v2
                    }
                }
                let p = lab + (y * w + x) * 3
                p[0] = Float(m0)
                p[1] = Float(m1)
                p[2] = Float(m2)
            }
        }
    }
}
