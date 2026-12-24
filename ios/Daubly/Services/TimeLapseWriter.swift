import AVFoundation
import CoreGraphics
import DaublyCore
import UIKit

enum TimeLapseError: Error {
    case nothingPainted
    case writerFailed
}

/// Everything the film needs, copied out of the model so that it can be drawn on any thread.
struct TimeLapseRequest: @unchecked Sendable {
    let art: CanvasArt
    /// Regions in the order they were painted.
    let order: [Int]
    let brush: BrushStyle
    let frame: UIImage?
    let wall: UIImage?
    /// Small line at the bottom for the free version, nil with Pro.
    let mark: String?
}

/// Films a painting from the first to the last stroke: 1080 x 1920, about ten seconds, H.264.
final class TimeLapseWriter: @unchecked Sendable {
    static let size = CGSize(width: 1080, height: 1920)

    private let request: TimeLapseRequest
    private let plan: TimeLapsePlan
    private let painter: SurfacePainter
    private var painted: [Bool]
    /// Where the canvas lies in the film, y down.
    private let picture: CGRect
    private let scale: CGFloat
    private var finished = 0

    init(_ request: TimeLapseRequest) {
        self.request = request
        plan = TimeLapsePlan(count: request.order.count)
        var look = SurfacePainter.Look()
        look.brush = request.brush
        painter = SurfacePainter(art: request.art, textures: .shared, look: look)
        painted = [Bool](repeating: false, count: request.art.canvas.regionCount)
        let art: CGSize = request.art.size
        scale = min(860 / art.width, 1300 / art.height)
        let size = CGSize(width: art.width * scale, height: art.height * scale)
        let film: CGSize = TimeLapseWriter.size
        picture = CGRect(x: (film.width - size.width) / 2, y: (film.height - size.height) / 2 - 30, width: size.width, height: size.height)
    }

    /// Runs away from the main thread. Cancel the task to stop, the unfinished file is removed.
    func write(progress: @escaping @Sendable (Double) -> Void) async throws -> URL {
        guard plan.count > 0 else { throw TimeLapseError.nothingPainted }
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(TemporaryFiles.prefix + String(UUID().uuidString.prefix(6)) + ".mp4")
        do {
            try await film(to: url, progress: progress)
            return url
        } catch {
            try? FileManager.default.removeItem(at: url)
            throw error
        }
    }

    private func film(to url: URL, progress: @escaping @Sendable (Double) -> Void) async throws {
        let writer = try AVAssetWriter(outputURL: url, fileType: .mp4)
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: AVVideoCodecType.h264,
            AVVideoWidthKey: Int(Self.size.width),
            AVVideoHeightKey: Int(Self.size.height),
            // Without these the player guesses, and reds and greens shift a little.
            AVVideoColorPropertiesKey: [
                AVVideoColorPrimariesKey: AVVideoColorPrimaries_ITU_R_709_2,
                AVVideoTransferFunctionKey: AVVideoTransferFunction_ITU_R_709_2,
                AVVideoYCbCrMatrixKey: AVVideoYCbCrMatrix_ITU_R_709_2
            ],
            AVVideoCompressionPropertiesKey: [AVVideoAverageBitRateKey: 9_000_000]
        ])
        input.expectsMediaDataInRealTime = false
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: [
            kCVPixelBufferPixelFormatTypeKey as String: Int(kCVPixelFormatType_32BGRA),
            kCVPixelBufferWidthKey as String: Int(Self.size.width),
            kCVPixelBufferHeightKey as String: Int(Self.size.height),
            kCVPixelBufferCGBitmapContextCompatibilityKey as String: true
        ])
        guard writer.canAdd(input), let still = background(), let canvas = startCanvas() else { throw TimeLapseError.writerFailed }
        writer.add(input)
        guard writer.startWriting() else { throw writer.error ?? TimeLapseError.writerFailed }
        writer.startSession(atSourceTime: .zero)
        do {
            for frame in 0 ..< plan.frameCount {
                try Task.checkCancellation()
                while !input.isReadyForMoreMediaData {
                    guard writer.status == .writing else { throw writer.error ?? TimeLapseError.writerFailed }
                    try await Task.sleep(for: .milliseconds(4))
                }
                try autoreleasepool {
                    guard let buffer = nextBuffer(adaptor) else { throw TimeLapseError.writerFailed }
                    draw(at: Double(frame) / Double(plan.framesPerSecond), canvas: canvas, background: still, into: buffer)
                    let time = CMTime(value: CMTimeValue(frame), timescale: CMTimeScale(plan.framesPerSecond))
                    guard adaptor.append(buffer, withPresentationTime: time) else { throw writer.error ?? TimeLapseError.writerFailed }
                }
                if frame % 6 == 0 { progress(Double(frame) / Double(plan.frameCount)) }
            }
        } catch {
            // No markAsFinished here: it raises an exception when the writer has failed, for example in the background.
            writer.cancelWriting()
            throw error
        }
        input.markAsFinished()
        await writer.finishWriting()
        guard writer.status == .completed else { throw writer.error ?? TimeLapseError.writerFailed }
        progress(1)
    }

    private func nextBuffer(_ adaptor: AVAssetWriterInputPixelBufferAdaptor) -> CVPixelBuffer? {
        guard let pool = adaptor.pixelBufferPool else { return nil }
        var buffer: CVPixelBuffer?
        CVPixelBufferPoolCreatePixelBuffer(nil, pool, &buffer)
        return buffer
    }

    // MARK: Drawing

    /// The canvas bitmap that collects finished regions.
    private func startCanvas() -> CGContext? {
        let rect = CGRect(origin: .zero, size: request.art.size)
        guard let context = SurfaceRenderer.makeContext(rect: rect, scale: scale) else { return nil }
        painter.draw(in: context, rect: rect, painted: painted, pointsPerPixel: scale / 2.4)
        return context
    }

    /// Wall, frame and mark never change, so they are drawn once.
    private func background() -> CGImage? {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        format.preferredRange = .standard
        let image: UIImage = UIGraphicsImageRenderer(size: Self.size, format: format).image { context in
            let full = CGRect(origin: .zero, size: Self.size)
            UIColor(red: 0.91, green: 0.93, blue: 0.96, alpha: 1).setFill()
            context.fill(full)
            if let wall = request.wall {
                let fill: CGFloat = max(full.width / wall.size.width, full.height / wall.size.height)
                let size = CGSize(width: wall.size.width * fill, height: wall.size.height * fill)
                wall.draw(in: CGRect(x: (full.width - size.width) / 2, y: (full.height - size.height) / 2, width: size.width, height: size.height))
            }
            drawFrame(in: context.cgContext)
            drawMark()
        }
        return image.cgImage
    }

    private func drawFrame(in context: CGContext) {
        // The moulding is 16 pt wide in the asset. In the film it is drawn 2.4 times as large.
        let zoom: CGFloat = 2.4
        let outer: CGRect = picture.insetBy(dx: -16 * zoom + 2, dy: -16 * zoom + 2)
        context.saveGState()
        context.setShadow(offset: CGSize(width: 0, height: 26), blur: 60, color: UIColor(red: 0.05, green: 0.08, blue: 0.2, alpha: 0.45).cgColor)
        UIColor.white.setFill()
        context.fill(outer)
        context.restoreGState()
        guard let frame = request.frame else { return }
        Self.drawSlices(of: frame, in: outer, cap: FramedPictureMath.cap * zoom)
    }

    /// The nine parts of the moulding one by one. A resizable `UIImage` tears when it is drawn into a scaled context.
    private static func drawSlices(of frame: UIImage, in outer: CGRect, cap: CGFloat) {
        guard let source = frame.cgImage else { return }
        let width = CGFloat(source.width), height = CGFloat(source.height), inset: CGFloat = FramedPictureMath.cap * frame.scale
        let fromX: [CGFloat] = [0, inset, width - inset, width], fromY: [CGFloat] = [0, inset, height - inset, height]
        // Whole pixels, so that no hairline shows between two parts.
        let toX: [CGFloat] = [outer.minX, outer.minX + cap, outer.maxX - cap, outer.maxX].map { $0.rounded() }
        let toY: [CGFloat] = [outer.minY, outer.minY + cap, outer.maxY - cap, outer.maxY].map { $0.rounded() }
        for row in 0 ..< 3 {
            for column in 0 ..< 3 where row != 1 || column != 1 {
                let part = CGRect(x: fromX[column], y: fromY[row], width: fromX[column + 1] - fromX[column], height: fromY[row + 1] - fromY[row])
                let target = CGRect(x: toX[column], y: toY[row], width: toX[column + 1] - toX[column], height: toY[row + 1] - toY[row])
                if let slice = source.cropping(to: part) { UIImage(cgImage: slice).draw(in: target) }
            }
        }
    }

    /// Bottom right, like a signature.
    private func drawMark() {
        guard let mark = request.mark else { return }
        let font: UIFont = UIFont(name: "Unbounded-SemiBold", size: 30) ?? .systemFont(ofSize: 34, weight: .semibold)
        let text = NSAttributedString(string: mark, attributes: [.font: font, .foregroundColor: UIColor(red: 0.09, green: 0.1, blue: 0.17, alpha: 0.72), .kern: -1])
        let size: CGSize = text.size()
        text.draw(at: CGPoint(x: Self.size.width - size.width - 52, y: Self.size.height - size.height - 48))
    }

    private func draw(at time: Double, canvas: CGContext, background: CGImage, into buffer: CVPixelBuffer) {
        let done: Int = plan.finished(at: time), begun: Int = plan.started(at: time)
        while finished < done {
            let region: Int = request.order[finished]
            painted[region] = true
            painter.add(region, in: canvas, painted: painted, pointsPerPixel: scale / 2.4)
            finished += 1
        }
        CVPixelBufferLockBaseAddress(buffer, [])
        defer { CVPixelBufferUnlockBaseAddress(buffer, []) }
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(
                data: CVPixelBufferGetBaseAddress(buffer), width: CVPixelBufferGetWidth(buffer), height: CVPixelBufferGetHeight(buffer),
                bitsPerComponent: 8, bytesPerRow: CVPixelBufferGetBytesPerRow(buffer), space: space,
                bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue
              ) else { return }
        context.draw(background, in: CGRect(origin: .zero, size: Self.size))
        // The frame's inner shadow is part of the background, so the canvas leaves two pixels of it free.
        let flipped = CGRect(x: picture.minX, y: Self.size.height - picture.maxY, width: picture.width, height: picture.height)
        if let image = canvas.makeImage() { context.draw(image, in: flipped) }
        guard finished < begun else { return }
        context.saveGState()
        context.translateBy(x: 0, y: Self.size.height)
        context.scaleBy(x: 1, y: -1)
        context.translateBy(x: picture.minX, y: picture.minY)
        context.scaleBy(x: scale, y: scale)
        for index in finished ..< begun { flow(request.order[index], progress: plan.progress(of: index, at: time), in: context) }
        context.restoreGState()
    }

    /// A region that is just being painted: uncovered by a circle that grows from its middle.
    private func flow(_ region: Int, progress: Double, in context: CGContext) {
        let box: CGRect = request.art.regionBoxes[region]
        let centre: CGPoint = request.art.anchor(of: region)
        let reachX: CGFloat = max(centre.x - box.minX, box.maxX - centre.x), reachY: CGFloat = max(centre.y - box.minY, box.maxY - centre.y)
        let reach: CGFloat = hypot(reachX, reachY)
        let radius: CGFloat = reach * CGFloat(progress)
        context.saveGState()
        context.addEllipse(in: CGRect(x: centre.x - radius, y: centre.y - radius, width: radius * 2, height: radius * 2))
        context.clip()
        painter.paint(region, in: context)
        context.restoreGState()
    }
}
