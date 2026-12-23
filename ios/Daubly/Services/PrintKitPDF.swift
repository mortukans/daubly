import CoreGraphics
import DaublyCore
import UIKit

/// Everything for painting on real canvas: reference picture, colour list with amounts and mixing hints, and the numbered sheets as vectors.
/// Text is looked up before drawing starts, so the file can be made on any thread.
struct PrintKitPDF: @unchecked Sendable {
    struct Texts: Sendable {
        let title: String
        let size: String
        let colorsHeading: String
        let amountNote: String
        let steps: [String]
        let stepsHeading: String
        /// One per colour.
        let names: [String]
        let mixtures: [String]
        let amounts: [String]
        /// One per sheet.
        let sheets: [String]
        let ruler: String
        let footer: String
    }

    let art: CanvasArt
    let plan: PrintPlan
    let texts: Texts
    let brush: BrushStyle

    private static let ink = UIColor(red: 0.09, green: 0.10, blue: 0.17, alpha: 1)
    private static let soft = UIColor(red: 0.36, green: 0.40, blue: 0.52, alpha: 1)
    private static let margin: CGFloat = 42

    /// Writes the file. Returns its address in the temporary folder.
    func write() throws -> URL {
        let safe: String = String(texts.title.components(separatedBy: CharacterSet(charactersIn: "/\\:?%*|\"<>\n")).joined(separator: " ").prefix(50))
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(TemporaryFiles.prefix + safe + ".pdf")
        let page = CGRect(x: 0, y: 0, width: plan.pageWidth, height: plan.pageHeight)
        // The text pages stay upright even when the sheets lie on their side.
        let upright = CGRect(x: 0, y: 0, width: min(page.width, page.height), height: max(page.width, page.height))
        let format = UIGraphicsPDFRendererFormat()
        format.documentInfo = [kCGPDFContextTitle as String: texts.title, kCGPDFContextCreator as String: "Daubly"]
        try UIGraphicsPDFRenderer(bounds: upright, format: format).writePDF(to: url) { context in
            drawCover(context, page: upright)
            drawColors(context, page: upright)
            for (index, tile) in plan.tiles.enumerated() { drawSheet(context, page: page, tile: tile, index: index) }
        }
        return url
    }

    // MARK: Pages

    private func drawCover(_ context: UIGraphicsPDFRendererContext, page: CGRect) {
        context.beginPage(withBounds: page, pageInfo: [:])
        let width: CGFloat = page.width - 2 * Self.margin
        var y: CGFloat = Self.margin
        y += text(texts.title, font: Self.display(26), color: Self.ink, at: CGPoint(x: Self.margin, y: y), width: width) + 6
        y += text(texts.size, font: .systemFont(ofSize: 11.5), color: Self.soft, at: CGPoint(x: Self.margin, y: y), width: width) + 18
        let room = CGSize(width: width, height: page.height * 0.52)
        let scale: CGFloat = min(room.width / art.size.width, room.height / art.size.height)
        let size = CGSize(width: art.size.width * scale, height: art.size.height * scale)
        let frame = CGRect(x: (page.width - size.width) / 2, y: y, width: size.width, height: size.height)
        var look = SurfacePainter.Look()
        look.brush = brush
        let everything = [Bool](repeating: true, count: art.canvas.regionCount)
        if let picture = SurfaceRenderer.picture(art, painted: everything, look: look, longSide: 1400) { UIImage(cgImage: picture).draw(in: frame) }
        y = frame.maxY + 24
        y += text(texts.stepsHeading, font: Self.display(14), color: Self.ink, at: CGPoint(x: Self.margin, y: y), width: width) + 8
        for (index, step) in texts.steps.enumerated() {
            _ = text("\(index + 1)", font: .systemFont(ofSize: 11, weight: .bold), color: Self.ink, at: CGPoint(x: Self.margin, y: y), width: 16)
            y += text(step, font: .systemFont(ofSize: 11), color: Self.ink, at: CGPoint(x: Self.margin + 18, y: y), width: width - 18) + 5
        }
        footer(page)
    }

    private func drawColors(_ context: UIGraphicsPDFRendererContext, page: CGRect) {
        let columns = 2
        let gap: CGFloat = 20, rowHeight: CGFloat = 46
        let columnWidth: CGFloat = (page.width - 2 * Self.margin - gap) / CGFloat(columns)
        var index = 0
        while index < art.canvas.palette.count {
            context.beginPage(withBounds: page, pageInfo: [:])
            var y: CGFloat = Self.margin
            y += text(texts.colorsHeading, font: Self.display(20), color: Self.ink, at: CGPoint(x: Self.margin, y: y), width: page.width - 2 * Self.margin) + 6
            y += text(texts.amountNote, font: .systemFont(ofSize: 10), color: Self.soft, at: CGPoint(x: Self.margin, y: y), width: page.width - 2 * Self.margin) + 14
            let rows: Int = max(1, Int((page.height - Self.margin - 24 - y) / rowHeight))
            let onPage: Int = min(rows * columns, art.canvas.palette.count - index)
            let perColumn: Int = min(rows, (onPage + columns - 1) / columns)
            for offset in 0 ..< onPage {
                let column: Int = offset / perColumn, row: Int = offset % perColumn
                let origin = CGPoint(x: Self.margin + CGFloat(column) * (columnWidth + gap), y: y + CGFloat(row) * rowHeight)
                drawColor(index + offset, at: origin, width: columnWidth, in: context.cgContext)
            }
            footer(page)
            index += onPage
        }
    }

    private func drawColor(_ color: Int, at origin: CGPoint, width: CGFloat, in context: CGContext) {
        let swatch = CGRect(x: origin.x, y: origin.y, width: 34, height: 34)
        let paint: RGBColor = art.canvas.palette[color]
        UIColor(cgColor: paint.cgColor).setFill()
        UIBezierPath(roundedRect: swatch, cornerRadius: 7).fill()
        UIColor(white: 0, alpha: 0.18).setStroke()
        let outline = UIBezierPath(roundedRect: swatch.insetBy(dx: 0.25, dy: 0.25), cornerRadius: 7)
        outline.lineWidth = 0.5
        outline.stroke()
        let number = NSAttributedString(string: String(color + 1), attributes: [
            .font: UIFont.systemFont(ofSize: 14, weight: .bold), .foregroundColor: paint.prefersLightText ? UIColor.white : Self.ink
        ])
        let size: CGSize = number.size()
        number.draw(at: CGPoint(x: swatch.midX - size.width / 2, y: swatch.midY - size.height / 2))
        let left: CGFloat = swatch.maxX + 9
        let amount = NSAttributedString(string: texts.amounts[color], attributes: [.font: UIFont.systemFont(ofSize: 10, weight: .medium), .foregroundColor: Self.ink])
        amount.draw(at: CGPoint(x: origin.x + width - amount.size().width, y: origin.y + 1))
        let textWidth: CGFloat = width - (left - origin.x)
        _ = text(texts.names[color], font: .systemFont(ofSize: 11, weight: .semibold), color: Self.ink, at: CGPoint(x: left, y: origin.y),
                 width: textWidth - amount.size().width - 6, lines: 1)
        _ = text(texts.mixtures[color], font: .systemFont(ofSize: 8.5), color: Self.soft, at: CGPoint(x: left, y: origin.y + 15), width: textWidth, lines: 2)
    }

    private func drawSheet(_ context: UIGraphicsPDFRendererContext, page: CGRect, tile: PrintTile, index: Int) {
        context.beginPage(withBounds: page, pageInfo: [:])
        let graphics: CGContext = context.cgContext
        let source = CGRect(x: tile.source.minX, y: tile.source.minY, width: tile.source.width, height: tile.source.height)
        let scale = CGFloat(plan.scale)
        let target = CGRect(x: CGFloat(tile.originX), y: CGFloat(tile.originY), width: source.width * scale, height: source.height * scale)
        graphics.saveGState()
        graphics.clip(to: target)
        graphics.translateBy(x: target.minX, y: target.minY)
        graphics.scaleBy(x: scale, y: scale)
        graphics.translateBy(x: -source.minX, y: -source.minY)
        var look = SurfacePainter.Look()
        look.lineWidth = 0.45
        look.lineInPicture = 0
        look.smallestNumber = 3.6
        look.numberPreference = 0.7
        SurfacePainter(art: art, textures: .shared, look: look).drawOutline(in: graphics, rect: source, pointsPerPixel: scale)
        graphics.restoreGState()
        graphics.setStrokeColor(UIColor(white: 0.6, alpha: 1).cgColor)
        graphics.setLineWidth(0.45)
        graphics.stroke(target)
        glueMarks(tile, target: target, in: graphics)
        sheetCaption(index, page: page, in: graphics)
    }

    /// Dashed lines where the next sheet begins, so that both can be glued one over the other.
    private func glueMarks(_ tile: PrintTile, target: CGRect, in context: CGContext) {
        let overlap = CGFloat(PrintPlan.overlap)
        context.saveGState()
        context.setLineDash(phase: 0, lengths: [3, 3])
        context.setStrokeColor(UIColor(red: 0.94, green: 0.275, blue: 0.17, alpha: 1).cgColor)
        if tile.column < plan.columns - 1 {
            context.move(to: CGPoint(x: target.maxX - overlap, y: target.minY - 8))
            context.addLine(to: CGPoint(x: target.maxX - overlap, y: target.maxY + 8))
        }
        if tile.row < plan.rows - 1 {
            context.move(to: CGPoint(x: target.minX - 8, y: target.maxY - overlap))
            context.addLine(to: CGPoint(x: target.maxX + 8, y: target.maxY - overlap))
        }
        context.strokePath()
        context.restoreGState()
    }

    /// Sheet number and a ruler of 5 cm that shows whether the printer kept the size.
    private func sheetCaption(_ index: Int, page: CGRect, in context: CGContext) {
        let y: CGFloat = page.height - 20
        _ = text(texts.sheets[index], font: .systemFont(ofSize: 7.5), color: Self.soft, at: CGPoint(x: CGFloat(PrintPlan.margin), y: y), width: page.width / 2 - 40, lines: 1)
        let length: CGFloat = 5 * 72 / 2.54
        let right: CGFloat = page.width - CGFloat(PrintPlan.margin)
        context.setStrokeColor(Self.soft.cgColor)
        context.setLineWidth(0.6)
        context.move(to: CGPoint(x: right - length, y: y))
        context.addLine(to: CGPoint(x: right - length, y: y + 5))
        context.addLine(to: CGPoint(x: right, y: y + 5))
        context.addLine(to: CGPoint(x: right, y: y))
        context.strokePath()
        let label = NSAttributedString(string: texts.ruler, attributes: [.font: UIFont.systemFont(ofSize: 7.5), .foregroundColor: Self.soft])
        label.draw(at: CGPoint(x: right - length - label.size().width - 8, y: y - 2))
    }

    private func footer(_ page: CGRect) {
        _ = text(texts.footer, font: .systemFont(ofSize: 8.5), color: Self.soft, at: CGPoint(x: Self.margin, y: page.height - 30), width: page.width - 2 * Self.margin, lines: 1)
    }

    // MARK: Text

    private static func display(_ size: CGFloat) -> UIFont { UIFont(name: "Unbounded-SemiBold", size: size) ?? .systemFont(ofSize: size, weight: .bold) }

    /// Draws wrapped text and returns its height.
    private func text(_ string: String, font: UIFont, color: UIColor, at origin: CGPoint, width: CGFloat, lines: Int = 0) -> CGFloat {
        let style = NSMutableParagraphStyle()
        style.lineBreakMode = .byWordWrapping
        let content = NSAttributedString(string: string, attributes: [.font: font, .foregroundColor: color, .paragraphStyle: style])
        let options: NSStringDrawingOptions = [.usesLineFragmentOrigin, .truncatesLastVisibleLine]
        let limit: CGFloat = lines > 0 ? (font.lineHeight * CGFloat(lines)).rounded(.up) + 1 : 10_000
        let box: CGRect = content.boundingRect(with: CGSize(width: width, height: limit), options: options, context: nil)
        content.draw(with: CGRect(x: origin.x, y: origin.y, width: width, height: min(limit, box.height.rounded(.up) + 1)), options: options, context: nil)
        return box.height.rounded(.up)
    }
}
