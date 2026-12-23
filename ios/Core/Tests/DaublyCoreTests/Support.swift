import XCTest
@testable import DaublyCore

/// Darwin has an old QuickDraw `Point` as well.
typealias Point = DaublyCore.Point
/// Same clash for the QuickDraw color of the macOS SDK.
typealias RGBColor = DaublyCore.RGBColor

enum Fixture {
    static func url(_ name: String) throws -> URL {
        let parts = name.split(separator: ".").map(String.init)
        let found = Bundle.module.url(forResource: parts[0], withExtension: parts[1], subdirectory: "Fixtures")
        return try XCTUnwrap(found, "missing fixture \(name)")
    }

    static func load<T: Decodable>(_ type: T.Type, _ name: String) throws -> T {
        try JSONDecoder().decode(type, from: Data(contentsOf: url(name)))
    }

    static func sampleCanvas() throws -> PaintCanvas {
        try CanvasCoding.decode(Data(contentsOf: url("sample.daubly")))
    }
}

extension Data {
    func int32s() -> [Int32] {
        let bytes = [UInt8](self)
        return stride(from: 0, to: bytes.count - 3, by: 4).map { i in
            var raw: UInt32 = 0
            for k in 0..<4 { raw |= UInt32(bytes[i + k]) << UInt32(8 * k) }
            return Int32(bitPattern: raw)
        }
    }

    func floats() -> [Float] {
        int32s().map { Float(bitPattern: UInt32(bitPattern: $0)) }
    }
}

/// Fills outlines sample by sample. Slow and simple on purpose: it checks the drawing code's promise independently of Core Graphics.
struct CoverageCheck {
    var gaps = 0
    var overlaps = 0
    var moved = 0
    var samples = 0

    init(_ canvas: PaintCanvas, perPixel k: Int = 2) {
        let w = canvas.width * k, h = canvas.height * k
        var cover = [Int](repeating: 0, count: w * h)
        var owner = [Int](repeating: -1, count: w * h)
        for region in 0..<canvas.regionCount {
            for (index, winding) in Self.winding(canvas, region, k, w, h) where winding != 0 {
                cover[index] += 1
                owner[index] = region
            }
        }
        samples = w * h
        gaps = cover.filter { $0 == 0 }.count
        overlaps = cover.filter { $0 > 1 }.count
        for y in 0..<canvas.height {
            for x in 0..<canvas.width where owner[(y * k + k / 2) * w + x * k + k / 2] != Int(canvas.regionMap[y * canvas.width + x]) { moved += 1 }
        }
    }

    private static func winding(_ canvas: PaintCanvas, _ region: Int, _ k: Int, _ w: Int, _ h: Int) -> [Int: Int] {
        var crossings = [Int: [(x: Double, sign: Int)]]()
        for (a, b) in segments(canvas, region) where a.y != b.y {
            let (top, bottom, sign) = a.y < b.y ? (a, b, 1) : (b, a, -1)
            let from = max(0, Int((top.y * Double(k) - 0.5).rounded(.up))), to = min(h, Int((bottom.y * Double(k) - 0.5).rounded(.up)))
            for row in stride(from: from, to: to, by: 1) {
                let y = (Double(row) + 0.5) / Double(k)
                crossings[row, default: []].append((x: top.x + (y - top.y) * (bottom.x - top.x) / (bottom.y - top.y), sign: sign))
            }
        }
        var out = [Int: Int]()
        for (row, list) in crossings {
            let sorted = list.sorted { $0.x < $1.x }
            var winding = 0
            for (i, crossing) in sorted.enumerated() {
                winding += crossing.sign
                guard winding != 0, i + 1 < sorted.count else { continue }
                let from = max(0, Int((crossing.x * Double(k) - 0.5).rounded(.up))), to = min(w, Int((sorted[i + 1].x * Double(k) - 0.5).rounded(.up)))
                for column in stride(from: from, to: to, by: 1) { out[row * w + column] = winding }
            }
        }
        return out
    }

    static func segments(_ canvas: PaintCanvas, _ region: Int) -> [(Point, Point)] {
        var list = [(Point, Point)]()
        var start = Point(x: 0, y: 0), last = Point(x: 0, y: 0)
        canvas.forEachOutlineStep(of: region) { step in
            switch step {
            case .move(let p):
                start = p
                last = p
            case .curve(let a, let b, let c):
                let from = last
                for i in 1...8 {
                    let t = Double(i) / 8, s = 1 - t
                    let w0: Double = s * s * s, w1: Double = 3 * s * s * t, w2: Double = 3 * s * t * t, w3: Double = t * t * t
                    var p = Point(x: from.x * w0 + a.x * w1, y: from.y * w0 + a.y * w1)
                    p = i == 8 ? c : Point(x: p.x + b.x * w2 + c.x * w3, y: p.y + b.y * w2 + c.y * w3)
                    list.append((last, p))
                    last = p
                }
            case .close:
                XCTAssertEqual(last.x, start.x, accuracy: 0.05)
                XCTAssertEqual(last.y, start.y, accuracy: 0.05)
                list.append((last, start))
            }
        }
        return list
    }
}
