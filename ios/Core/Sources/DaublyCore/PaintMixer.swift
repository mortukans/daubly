import Foundation

/// Ten paints that every craft shop sells. The app looks up the display name as "basic.<id>".
public enum BasicPaint: Int, CaseIterable, Sendable {
    case white, black, lemon, ochre, vermilion, crimson, ultramarine, cyan, green, umber

    public var id: String {
        switch self {
        case .white: return "white"
        case .black: return "black"
        case .lemon: return "lemon"
        case .ochre: return "ochre"
        case .vermilion: return "vermilion"
        case .crimson: return "crimson"
        case .ultramarine: return "ultramarine"
        case .cyan: return "cyan"
        case .green: return "green"
        case .umber: return "umber"
        }
    }

    public var rgb: RGBColor {
        switch self {
        case .white: return RGBColor(hex: 0xF8F7F2)
        case .black: return RGBColor(hex: 0x1B1B1D)
        case .lemon: return RGBColor(hex: 0xFFDD1F)
        case .ochre: return RGBColor(hex: 0xC98A2B)
        case .vermilion: return RGBColor(hex: 0xE23A22)
        case .crimson: return RGBColor(hex: 0xA8163E)
        case .ultramarine: return RGBColor(hex: 0x23329B)
        case .cyan: return RGBColor(hex: 0x0088C2)
        case .green: return RGBColor(hex: 0x0B7A55)
        case .umber: return RGBColor(hex: 0x5A3A26)
        }
    }

    /// How strongly a paint takes over a mixture. White is weak, black is strong.
    var strength: Double {
        switch self {
        case .white: return 1
        case .black: return 2.2
        case .lemon, .ochre: return 1.2
        case .vermilion, .crimson, .umber: return 1.6
        case .ultramarine, .cyan, .green: return 1.8
        }
    }
}

/// "3 parts white, 1 part ochre": a starting point for mixing, not a recipe.
public struct PaintMixture: Equatable, Sendable {
    public struct Part: Equatable, Sendable {
        public let paint: BasicPaint
        public let parts: Int
    }

    /// Largest share first.
    public let parts: [Part]
    public let result: RGBColor
}

/// Finds simple mixtures. Mixes in reflectance with a weighted geometric mean, which keeps blue and yellow green.
public struct PaintMixer: Sendable {
    private struct Candidate: Sendable {
        let paints: [Int]
        let parts: [Int]
        let lab: Lab
        let penalty: Float
    }

    private let candidates: [Candidate]

    public init() {
        var list = [Candidate]()
        let paints = BasicPaint.allCases
        let logs = paints.map { Self.logReflectance($0.rgb) }
        func add(_ chosen: [Int], _ parts: [Int]) {
            let lab = Self.mix(chosen, parts, logs: logs, paints: paints)
            let penalty = 0.008 * Float(chosen.count - 1) + 0.0007 * Float(parts.reduce(0, +))
            list.append(Candidate(paints: chosen, parts: parts, lab: lab, penalty: penalty))
        }
        for i in 0..<paints.count { add([i], [1]) }
        for i in 0..<paints.count {
            for j in (i + 1)..<max(i + 1, paints.count) {
                for a in 1...8 {
                    for b in 1...8 where Self.gcd(a, b) == 1 && min(a, b) <= 3 { add([i, j], [a, b]) }
                }
            }
        }
        for i in 0..<paints.count {
            for j in (i + 1)..<max(i + 1, paints.count) {
                for k in (j + 1)..<max(j + 1, paints.count) {
                    for a in 1...5 {
                        for b in 1...3 {
                            for c in 1...3 where Self.gcd(Self.gcd(a, b), c) == 1 { add([i, j, k], [a, b, c]) }
                        }
                    }
                }
            }
        }
        candidates = list
    }

    public func mixture(for color: RGBColor) -> PaintMixture {
        let target = ColorMath.lab(color)
        var best = Float.greatestFiniteMagnitude
        var index = 0
        for (i, candidate) in candidates.enumerated() {
            let cost = ColorMath.distanceSquared(target, candidate.lab).squareRoot() + candidate.penalty
            if cost < best {
                best = cost
                index = i
            }
        }
        let hit = candidates[index]
        var parts = zip(hit.paints, hit.parts).map { PaintMixture.Part(paint: BasicPaint.allCases[$0], parts: $1) }
        parts.sort { $0.parts != $1.parts ? $0.parts > $1.parts : $0.paint.rawValue < $1.paint.rawValue }
        return PaintMixture(parts: parts, result: ColorMath.rgb(hit.lab))
    }

    private static func gcd(_ a: Int, _ b: Int) -> Int {
        var x = a, y = b
        while y != 0 { (x, y) = (y, x % y) }
        return x
    }

    private static func logReflectance(_ color: RGBColor) -> [Double] {
        [color.red, color.green, color.blue].map { log(max(0.012, ColorMath.linear[Int($0)])) }
    }

    private static func mix(_ chosen: [Int], _ parts: [Int], logs: [[Double]], paints: [BasicPaint]) -> Lab {
        var sum = [0.0, 0.0, 0.0]
        var total = 0.0
        for (i, paint) in chosen.enumerated() {
            let weight = Double(parts[i]) * paints[paint].strength
            total += weight
            for c in 0..<3 { sum[c] += weight * logs[paint][c] }
        }
        return ColorMath.lab(linearRed: exp(sum[0] / total), green: exp(sum[1] / total), blue: exp(sum[2] / total))
    }
}
