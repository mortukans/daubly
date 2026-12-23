import Foundation

/// The .daubly file: compact, versioned, about 50 to 150 KB per picture. The layout is described in reference/canvas_file.py,
/// which writes the built-in pictures.
public enum CanvasCoding {
    public static let version: UInt8 = 1

    public enum Problem: Error, Equatable {
        case notACanvas
        case unknownVersion(Int)
        case damaged
    }

    private static let magic: [UInt8] = [0x44, 0x41, 0x55, 0x42]
    /// Nothing the app writes comes near this. Protects against absurd sizes in a damaged file.
    private static let maximumPayload = 64 * 1024 * 1024

    // MARK: Writing

    public static func encode(_ canvas: PaintCanvas) throws -> Data {
        let payload = self.payload(canvas)
        var out = Data(magic)
        out.append(version)
        var writer = ByteWriter()
        writer.u32(payload.count)
        out.append(contentsOf: writer.bytes)
        let packed = try (Data(payload) as NSData).compressed(using: .zlib)
        out.append(packed as Data)
        return out
    }

    private static func payload(_ canvas: PaintCanvas) -> [UInt8] {
        var out = ByteWriter()
        out.u16(canvas.width)
        out.u16(canvas.height)
        out.u8(canvas.palette.count)
        out.u16(canvas.regionCount)
        out.u32(canvas.arcCount)
        out.u32(canvas.ringRegion.count)
        for color in canvas.palette { out.bytes += [color.red, color.green, color.blue] }
        out.bytes += canvas.regionColors
        for arc in 0..<canvas.arcCount {
            let from = Int(canvas.curveStart[arc]), to = Int(canvas.curveStart[arc + 1])
            out.u8(canvas.arcIsBorder[arc] ? 1 : 0)
            out.u16((to - from - 2) / 6)
            for i in from..<to { out.fixed(canvas.curve[i]) }
        }
        for ring in 0..<canvas.ringRegion.count {
            let from = Int(canvas.ringStart[ring]), to = Int(canvas.ringStart[ring + 1])
            out.u16(Int(canvas.ringRegion[ring]))
            out.u32(to - from)
            for i in from..<to { out.u32(Int(canvas.ringArcs[i])) }
        }
        for region in 0..<canvas.regionCount {
            let spots = canvas.spots(of: region)
            out.u8(spots.count)
            for spot in spots {
                out.fixed(spot.x)
                out.fixed(spot.y)
                out.fixed(spot.radius)
            }
        }
        var i = 0
        let map = canvas.regionMap
        while i < map.count {
            var j = i + 1
            while j < map.count && map[j] == map[i] { j += 1 }
            out.varint(Int(map[i]))
            out.varint(j - i)
            i = j
        }
        return out.bytes
    }

    // MARK: Reading

    public static func decode(_ data: Data) throws -> PaintCanvas {
        let head = [UInt8](data.prefix(9))
        guard head.count == 9, Array(head[0..<4]) == magic else { throw Problem.notACanvas }
        guard head[4] == version else { throw Problem.unknownVersion(Int(head[4])) }
        var size = 0
        for i in 0..<4 { size |= Int(head[5 + i]) << (8 * i) }
        guard size > 0, size <= maximumPayload else { throw Problem.damaged }
        let packed = Data(data.dropFirst(9))
        guard let raw = try? (packed as NSData).decompressed(using: .zlib) as Data, raw.count == size else { throw Problem.damaged }
        return try read([UInt8](raw))
    }

    private static func read(_ bytes: [UInt8]) throws -> PaintCanvas {
        var input = ByteReader(bytes)
        let width = try input.u16(), height = try input.u16()
        let colors = try input.u8(), regions = try input.u16()
        let arcs = try input.u32(), rings = try input.u32()
        guard width > 0, height > 0, colors > 0, regions > 0, arcs > 0, rings >= regions, arcs < bytes.count, rings < bytes.count else { throw Problem.damaged }
        var palette = [RGBColor]()
        for _ in 0..<colors {
            let red = try input.u8(), green = try input.u8(), blue = try input.u8()
            palette.append(RGBColor(red: UInt8(red), green: UInt8(green), blue: UInt8(blue)))
        }
        var regionColors = [UInt8]()
        for _ in 0..<regions {
            let color = try input.u8()
            guard color < colors else { throw Problem.damaged }
            regionColors.append(UInt8(color))
        }
        var curveStart = [Int32](), curve = [Float](), border = [Bool]()
        for _ in 0..<arcs {
            curveStart.append(Int32(curve.count))
            let flag = try input.u8()
            border.append(flag == 1)
            let cubics = try input.u16()
            guard cubics > 0 else { throw Problem.damaged }
            for _ in 0..<(2 + cubics * 6) {
                let value = try input.fixed()
                curve.append(value)
            }
        }
        curveStart.append(Int32(curve.count))
        var ringRegion = [Int32](), ringStart = [Int32](), ringArcs = [Int32]()
        for _ in 0..<rings {
            let region = try input.u16(), count = try input.u32()
            guard region < regions, count > 0, count < bytes.count else { throw Problem.damaged }
            ringRegion.append(Int32(region))
            ringStart.append(Int32(ringArcs.count))
            for _ in 0..<count {
                let value = try input.u32()
                guard value >> 1 < arcs else { throw Problem.damaged }
                ringArcs.append(Int32(value))
            }
        }
        ringStart.append(Int32(ringArcs.count))
        var spotStart = [Int32](), spots = [NumberSpot]()
        for _ in 0..<regions {
            spotStart.append(Int32(spots.count))
            let count = try input.u8()
            for _ in 0..<count {
                let x = try input.fixed(), y = try input.fixed(), radius = try input.fixed()
                spots.append(NumberSpot(x: x, y: y, radius: radius))
            }
        }
        spotStart.append(Int32(spots.count))
        let map = try readMap(&input, pixels: width * height, regions: regions)
        return PaintCanvas(width: width, height: height, palette: palette, regionColors: regionColors, regionMap: map,
                           curveStart: curveStart, curve: curve, arcIsBorder: border,
                           ringRegion: ringRegion, ringStart: ringStart, ringArcs: ringArcs, spotStart: spotStart, spots: spots)
    }

    private static func readMap(_ input: inout ByteReader, pixels: Int, regions: Int) throws -> [UInt16] {
        var map = [UInt16]()
        map.reserveCapacity(pixels)
        while map.count < pixels {
            let region = try input.varint(), run = try input.varint()
            guard region < regions, run > 0, run <= pixels - map.count else { throw Problem.damaged }
            map.append(contentsOf: repeatElement(UInt16(region), count: run))
        }
        return map
    }
}

/// Little endian.
struct ByteWriter {
    var bytes: [UInt8] = []

    mutating func u8(_ value: Int) { bytes.append(UInt8(truncatingIfNeeded: value)) }

    mutating func u16(_ value: Int) {
        u8(value)
        u8(value >> 8)
    }

    mutating func u32(_ value: Int) {
        u16(value)
        u16(value >> 16)
    }

    /// 1/32 of a picture pixel in 16 bits.
    mutating func fixed(_ value: Float) {
        let scaled = (Double(value) * 32 + 0.5).rounded(.down)
        u16(Int(min(32767, max(-32768, scaled))))
    }

    mutating func varint(_ value: Int) {
        var rest = value
        while rest > 127 {
            u8(rest & 127 | 128)
            rest >>= 7
        }
        u8(rest)
    }
}

/// Never reads past the end: a damaged file throws instead.
struct ByteReader {
    private let bytes: [UInt8]
    private var position = 0

    init(_ bytes: [UInt8]) {
        self.bytes = bytes
    }

    mutating func u8() throws -> Int {
        guard position < bytes.count else { throw CanvasCoding.Problem.damaged }
        defer { position += 1 }
        return Int(bytes[position])
    }

    mutating func u16() throws -> Int {
        let low = try u8(), high = try u8()
        return low | high << 8
    }

    mutating func u32() throws -> Int {
        let low = try u16(), high = try u16()
        return low | high << 16
    }

    mutating func fixed() throws -> Float {
        let raw = try u16()
        return Float(raw > 32767 ? raw - 65536 : raw) / 32
    }

    mutating func varint() throws -> Int {
        var value = 0, shift = 0
        while true {
            let byte = try u8()
            value |= (byte & 127) << shift
            if byte < 128 { return value }
            shift += 7
            guard shift < 35 else { throw CanvasCoding.Problem.damaged }
        }
    }
}
