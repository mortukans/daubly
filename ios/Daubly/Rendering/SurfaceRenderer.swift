import CoreGraphics
import DaublyCore
import Foundation

/// A finished picture of a part of the canvas.
struct SurfaceImage: @unchecked Sendable {
    let image: CGImage
    /// Where it belongs, in picture pixels.
    let rect: CGRect
}

/// Keeps two bitmaps of the canvas up to date on its own queue:
/// a soft one of the whole picture that is always there, and a sharp one of the part on screen.
/// The main thread only ever swaps finished images, so scrolling and pinching never wait for drawing.
final class SurfaceRenderer: @unchecked Sendable {
    /// Bitmap pixels per picture pixel of the soft picture.
    static let softScale: CGFloat = 1.6
    /// Upper limit for the sharp bitmap, about 24 MB.
    private static let maximumPixels: CGFloat = 6_000_000

    private let queue = DispatchQueue(label: "com.daubly.surface", qos: .userInteractive)
    private let art: CanvasArt
    private var painter: SurfacePainter
    private var painted: [Bool]
    private var soft: CGContext?
    private var sharp: CGContext?
    private var sharpRect: CGRect = .zero
    private var sharpPoints: CGFloat = 1
    /// Requests that were overtaken by a newer one are skipped.
    private let lock = NSLock()
    private var newestRequest = 0
    /// Fresh paint that waits while an earlier batch is drawn. Main thread only.
    private var waiting: [(regions: [Int], completion: (SurfaceImage?) -> Void)] = []
    private var isAdding = false

    init(art: CanvasArt, painted: [Bool], look: SurfacePainter.Look) {
        self.art = art
        self.painted = painted
        painter = SurfacePainter(art: art, textures: .shared, look: look)
    }

    private var softPoints: CGFloat { 0.4 }

    // MARK: Whole pictures

    /// Draws the soft picture. The completion runs on the main queue.
    func renderSoft(completion: @escaping (SurfaceImage) -> Void) {
        queue.async { [self] in
            if soft == nil {
                let whole = CGRect(origin: .zero, size: art.size)
                guard let context = Self.makeContext(rect: whole, scale: Self.softScale) else { return }
                softPainter.draw(in: context, rect: whole, painted: painted, pointsPerPixel: softPoints)
                soft = context
            }
            guard let image = soft?.makeImage() else { return }
            let result = SurfaceImage(image: image, rect: CGRect(origin: .zero, size: art.size))
            DispatchQueue.main.async { completion(result) }
        }
    }

    /// Numbers would be a blur in the soft picture.
    private var softPainter: SurfacePainter {
        var copy = painter
        copy.look.showsNumbers = false
        return copy
    }

    /// Draws the visible part at screen resolution.
    /// - Parameters:
    ///   - rect: in picture pixels.
    ///   - pointsPerPixel: the zoom.
    ///   - displayScale: 2 or 3.
    ///   - completion: always runs, on the main queue. Nil when the request was overtaken or there was no memory for the bitmap.
    func renderSharp(rect: CGRect, pointsPerPixel: CGFloat, displayScale: CGFloat, completion: @escaping (SurfaceImage?) -> Void) {
        lock.lock()
        newestRequest += 1
        let request: Int = newestRequest
        lock.unlock()
        queue.async { [self] in
            var result: SurfaceImage?
            defer {
                let finished: SurfaceImage? = result
                DispatchQueue.main.async { completion(finished) }
            }
            lock.lock()
            let isStale: Bool = request != newestRequest
            lock.unlock()
            if isStale { return }
            let area: CGRect = rect.integral.intersection(CGRect(origin: .zero, size: art.size))
            guard area.width >= 1, area.height >= 1 else { return }
            var scale: CGFloat = pointsPerPixel * displayScale
            let pixels: CGFloat = area.width * area.height * scale * scale
            if pixels > Self.maximumPixels { scale *= (Self.maximumPixels / pixels).squareRoot() }
            guard let context = Self.makeContext(rect: area, scale: scale) else { return }
            painter.draw(in: context, rect: area, painted: painted, pointsPerPixel: pointsPerPixel)
            sharp = context
            sharpRect = area
            sharpPoints = pointsPerPixel
            result = context.makeImage().map { SurfaceImage(image: $0, rect: area) }
        }
    }

    // MARK: Changes

    /// Paints regions into both bitmaps. The completion gets the new sharp picture on the main queue, or nil when nothing sharp exists yet.
    /// Every new picture is a copy of the whole sharp bitmap, up to 24 MB. A quick stroke finishes dozens of regions at nearly
    /// the same moment, so everything that arrives while one picture is made shares the next one. Call on the main thread.
    func add(_ regions: [Int], completion: @escaping (SurfaceImage?) -> Void) {
        waiting.append((regions: regions, completion: completion))
        if !isAdding { addWaiting() }
    }

    private func addWaiting() {
        guard !waiting.isEmpty else { return }
        let batch = waiting
        waiting = []
        isAdding = true
        draw(batch.flatMap { $0.regions }) { [weak self] picture in
            for item in batch { item.completion(picture) }
            self?.isAdding = false
            self?.addWaiting()
        }
    }

    private func draw(_ regions: [Int], completion: @escaping (SurfaceImage?) -> Void) {
        queue.async { [self] in
            for region in regions { painted[region] = true }
            for region in regions {
                if let soft { softPainter.add(region, in: soft, painted: painted, pointsPerPixel: softPoints) }
                if let sharp, art.regionBoxes[region].intersects(sharpRect) {
                    painter.add(region, in: sharp, painted: painted, pointsPerPixel: sharpPoints)
                }
            }
            deliverSharp(completion)
        }
    }

    /// Takes regions off again and redraws what lies below. Call on the main thread.
    func remove(_ regions: [Int], completion: @escaping (SurfaceImage?) -> Void) {
        // Paint that is still waiting was there first.
        addWaiting()
        queue.async { [self] in
            for region in regions { painted[region] = false }
            for region in regions {
                let box: CGRect = art.regionBoxes[region].insetBy(dx: -2, dy: -2)
                if let soft { softPainter.draw(in: soft, rect: box, painted: painted, pointsPerPixel: softPoints) }
                if let sharp, box.intersects(sharpRect) {
                    painter.draw(in: sharp, rect: box.intersection(sharpRect), painted: painted, pointsPerPixel: sharpPoints)
                }
            }
            deliverSharp(completion)
        }
    }

    private func deliverSharp(_ completion: @escaping (SurfaceImage?) -> Void) {
        let image: CGImage? = sharp?.makeImage()
        let result: SurfaceImage? = image.map { SurfaceImage(image: $0, rect: sharpRect) }
        DispatchQueue.main.async { completion(result) }
    }

    /// One painted region on a transparent ground, for the flow animation. Nil when there is no memory for it.
    func cutOut(_ region: Int, pointsPerPixel: CGFloat, displayScale: CGFloat, completion: @escaping (SurfaceImage?) -> Void) {
        queue.async { [self] in
            let rect: CGRect = art.regionBoxes[region].insetBy(dx: -1, dy: -1).integral
            var scale: CGFloat = pointsPerPixel * displayScale
            let pixels: CGFloat = rect.width * rect.height * scale * scale
            // Most of a region that is larger than the screen is not visible anyway.
            if pixels > 2_500_000 { scale *= (2_500_000 / pixels).squareRoot() }
            var result: SurfaceImage?
            if let context = Self.makeContext(rect: rect, scale: scale) {
                painter.paint(region, in: context)
                result = context.makeImage().map { SurfaceImage(image: $0, rect: rect) }
            }
            DispatchQueue.main.async { completion(result) }
        }
    }

    func setLook(_ look: SurfacePainter.Look) {
        queue.async { [self] in
            painter.look = look
            soft = nil
            sharp = nil
        }
    }

    // MARK: Contexts

    /// A bitmap whose user space is picture pixels, y down, with `rect` filling it.
    static func makeContext(rect: CGRect, scale: CGFloat) -> CGContext? {
        let width: Int = max(1, Int((rect.width * scale).rounded(.up))), height: Int = max(1, Int((rect.height * scale).rounded(.up)))
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(
                data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0, space: space,
                bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue
              ) else { return nil }
        context.interpolationQuality = .medium
        context.translateBy(x: 0, y: CGFloat(height))
        context.scaleBy(x: CGFloat(width) / rect.width, y: -CGFloat(height) / rect.height)
        context.translateBy(x: -rect.minX, y: -rect.minY)
        return context
    }

    /// A complete picture in one call, for thumbnails and exports. Blocks the calling thread.
    static func picture(_ art: CanvasArt, painted: [Bool], look: SurfacePainter.Look, longSide: CGFloat, pointsPerPixel: CGFloat? = nil) -> CGImage? {
        let rect = CGRect(origin: .zero, size: art.size)
        let scale: CGFloat = longSide / max(art.size.width, art.size.height)
        guard let context = makeContext(rect: rect, scale: scale) else { return nil }
        let painter = SurfacePainter(art: art, textures: .shared, look: look)
        painter.draw(in: context, rect: rect, painted: painted, pointsPerPixel: pointsPerPixel ?? scale)
        return context.makeImage()
    }
}
