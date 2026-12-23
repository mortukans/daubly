import Foundation

/// Paper for the print kit. Sizes in PostScript points, portrait.
public enum PaperSize: String, CaseIterable, Codable, Sendable {
    case a4
    case a3
    case letter

    public var width: Double {
        switch self {
        case .a4: return 595.28
        case .a3: return 841.89
        case .letter: return 612
        }
    }

    public var height: Double {
        switch self {
        case .a4: return 841.89
        case .a3: return 1190.55
        case .letter: return 792
        }
    }
}

/// One sheet of the canvas.
public struct PrintTile: Equatable, Sendable {
    public let column: Int
    public let row: Int
    /// The part of the picture on this sheet, in picture pixels.
    public let source: Bounds
    /// Where its upper left corner lies on the sheet, in points.
    public let originX: Double
    public let originY: Double
}

/// Splits a canvas over sheets with an overlap for gluing.
public struct PrintPlan: Equatable, Sendable {
    /// White frame that every printer can handle, about 1 cm.
    public static let margin = 28.0
    /// Strip that appears on both neighbouring sheets, 1 cm.
    public static let overlap = 28.35
    static let pointsPerCentimetre = 72 / 2.54

    public let isLandscape: Bool
    public let pageWidth: Double
    public let pageHeight: Double
    public let columns: Int
    public let rows: Int
    /// Points per picture pixel.
    public let scale: Double
    public let tiles: [PrintTile]
    public let widthInCentimetres: Double
    public let heightInCentimetres: Double

    /// - Parameter sheets: how many sheets along the longer side of the picture, 1 to 4.
    /// The orientation with the larger picture wins; with equal size the one with fewer sheets.
    public init(pictureWidth: Int, pictureHeight: Int, paper: PaperSize, sheets: Int) {
        let along = min(4, max(1, sheets))
        let portrait = Self.fit(pictureWidth, pictureHeight, paper.width, paper.height, along)
        let landscape = Self.fit(pictureWidth, pictureHeight, paper.height, paper.width, along)
        let landscapeWins: Bool
        if abs(landscape.scale - portrait.scale) < 1e-6 {
            landscapeWins = landscape.columns * landscape.rows < portrait.columns * portrait.rows
        } else {
            landscapeWins = landscape.scale > portrait.scale
        }
        let best = landscapeWins ? landscape : portrait
        isLandscape = landscapeWins
        pageWidth = landscapeWins ? paper.height : paper.width
        pageHeight = landscapeWins ? paper.width : paper.height
        columns = best.columns
        rows = best.rows
        scale = best.scale
        tiles = Self.tiles(pictureWidth, pictureHeight, pageWidth, pageHeight, best.columns, best.rows, best.scale)
        widthInCentimetres = Double(pictureWidth) * best.scale / Self.pointsPerCentimetre
        heightInCentimetres = Double(pictureHeight) * best.scale / Self.pointsPerCentimetre
    }

    /// Room for the picture on `count` sheets in a row.
    private static func room(_ page: Double, _ count: Int) -> Double {
        let single = page - 2 * margin
        return single + Double(count - 1) * (single - overlap)
    }

    private static func fit(_ w: Int, _ h: Int, _ pageW: Double, _ pageH: Double, _ along: Int) -> (scale: Double, columns: Int, rows: Int) {
        let wide = w >= h
        let scaleAlong = wide ? room(pageW, along) / Double(w) : room(pageH, along) / Double(h)
        // The other direction may use as many sheets as it needs, but not more than along the long side.
        var across = 1
        let size = wide ? Double(h) : Double(w), page = wide ? pageH : pageW
        while across < along && room(page, across) < size * scaleAlong - 0.01 { across += 1 }
        let scale = min(scaleAlong, room(page, across) / size)
        return (scale, wide ? along : across, wide ? across : along)
    }

    private static func tiles(_ w: Int, _ h: Int, _ pageW: Double, _ pageH: Double, _ columns: Int, _ rows: Int, _ scale: Double) -> [PrintTile] {
        let innerW = pageW - 2 * margin, innerH = pageH - 2 * margin
        var tiles = [PrintTile]()
        for row in 0..<rows {
            for column in 0..<columns {
                let x0 = Double(column) * (innerW - overlap) / scale, y0 = Double(row) * (innerH - overlap) / scale
                let x1 = min(Double(w), x0 + innerW / scale), y1 = min(Double(h), y0 + innerH / scale)
                // A single sheet in one direction centres the picture.
                let left = columns == 1 ? (pageW - Double(w) * scale) / 2 : margin
                let top = rows == 1 ? (pageH - Double(h) * scale) / 2 : margin
                tiles.append(PrintTile(column: column, row: row, source: Bounds(minX: x0, minY: y0, maxX: x1, maxY: y1), originX: left, originY: top))
            }
        }
        return tiles
    }

    /// Millilitres of acrylic per colour for two coats, 1 ml for about 35 square centimetres, a fifth on top for the brush.
    /// Rounded up to half a millilitre, at least one. An estimate, and the kit says so.
    public func millilitres(canvas: PaintCanvas) -> [Double] {
        let perPixel = (scale / Self.pointsPerCentimetre) * (scale / Self.pointsPerCentimetre)
        return canvas.regionsByColor.map { regions in
            let pixels = regions.reduce(0) { $0 + canvas.areas[$1] }
            let exact = Double(pixels) * perPixel / 35 * 1.2
            return max(1, (exact * 2).rounded(.up) / 2)
        }
    }
}
