import CoreGraphics
import CoreVideo
import DaublyCore
import Foundation
import Vision

/// What stands out in a photo: the main subject and the faces in it, of people, cats and dogs. Found on the phone, nothing is sent anywhere.
struct SubjectInfo: Sendable {
    let width: Int
    let height: Int
    /// 0 to 255 per working pixel, nil when Vision found no clear subject. Most simulators never find one.
    let foreground: [UInt8]?
    let faces: [Bounds]

    var hasSubject: Bool { foreground != nil }

    func mask(focus: Double) -> SubjectMask? {
        SubjectMaskBuilder.build(width: width, height: height, foreground: foreground, faces: faces, focus: focus)
    }
}

enum SubjectFinder {
    /// Never fails: without a result every part of the photo is treated alike.
    static func find(in image: CGImage, width: Int, height: Int) -> SubjectInfo {
        SubjectInfo(
            width: width, height: height, foreground: foreground(of: image, width: width, height: height),
            faces: humanFaces(in: image, width: width, height: height) + animalFaces(in: image, width: width, height: height)
        )
    }

    private static func foreground(of image: CGImage, width: Int, height: Int) -> [UInt8]? {
        let request = VNGenerateForegroundInstanceMaskRequest()
        let handler = VNImageRequestHandler(cgImage: image, options: [:])
        guard (try? handler.perform([request])) != nil, let result = request.results?.first, !result.allInstances.isEmpty,
              let buffer = try? result.generateScaledMaskForImage(forInstances: result.allInstances, from: handler) else { return nil }
        return sample(buffer, width: width, height: height)
    }

    /// Nearest neighbour is enough, the mask is softened later. The buffer holds one 32-bit float per pixel.
    private static func sample(_ buffer: CVPixelBuffer, width: Int, height: Int) -> [UInt8]? {
        guard CVPixelBufferGetPixelFormatType(buffer) == kCVPixelFormatType_OneComponent32Float else { return nil }
        CVPixelBufferLockBaseAddress(buffer, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(buffer, .readOnly) }
        guard let base = CVPixelBufferGetBaseAddress(buffer) else { return nil }
        let sourceWidth: Int = CVPixelBufferGetWidth(buffer), sourceHeight: Int = CVPixelBufferGetHeight(buffer)
        let rowBytes: Int = CVPixelBufferGetBytesPerRow(buffer)
        var out = [UInt8](repeating: 0, count: width * height)
        var inside = 0
        for y in 0 ..< height {
            let row = base.advanced(by: min(sourceHeight - 1, y * sourceHeight / height) * rowBytes).assumingMemoryBound(to: Float32.self)
            for x in 0 ..< width {
                let value: Float32 = min(1, max(0, row[min(sourceWidth - 1, x * sourceWidth / width)]))
                out[y * width + x] = UInt8(value * 255)
                if value > 0.5 { inside += 1 }
            }
        }
        // A mask that covers nothing or everything does not help.
        let share: Double = Double(inside) / Double(width * height)
        return share > 0.01 && share < 0.97 ? out : nil
    }

    private static func humanFaces(in image: CGImage, width: Int, height: Int) -> [Bounds] {
        let request = VNDetectFaceRectanglesRequest()
        guard (try? VNImageRequestHandler(cgImage: image, options: [:]).perform([request])) != nil else { return [] }
        // Vision's box ends at the eyebrows and the chin. Hair and ears belong to a likeness.
        return (request.results ?? []).map { grown($0.boundingBox, by: 0.22, width: width, height: height) }
    }

    private static func animalFaces(in image: CGImage, width: Int, height: Int) -> [Bounds] {
        let request = VNDetectAnimalBodyPoseRequest()
        guard (try? VNImageRequestHandler(cgImage: image, options: [:]).perform([request])) != nil else { return [] }
        return (request.results ?? []).compactMap { pose in
            guard let points = try? pose.recognizedPoints(.head) else { return nil }
            let sure: [CGPoint] = points.values.filter { $0.confidence > 0.3 }.map { $0.location }
            guard sure.count >= 3, let x0 = sure.map({ $0.x }).min(), let x1 = sure.map({ $0.x }).max(),
                  let y0 = sure.map({ $0.y }).min(), let y1 = sure.map({ $0.y }).max() else { return nil }
            return grown(CGRect(x: x0, y: y0, width: x1 - x0, height: y1 - y0), by: 0.3, width: width, height: height)
        }
    }

    /// From Vision's unit square (origin bottom left) to working pixels, with some room around it.
    private static func grown(_ box: CGRect, by amount: CGFloat, width: Int, height: Int) -> Bounds {
        let wide: CGRect = box.insetBy(dx: -box.width * amount, dy: -box.height * amount)
        return Bounds(
            minX: Double(wide.minX) * Double(width), minY: Double(1 - wide.maxY) * Double(height),
            maxX: Double(wide.maxX) * Double(width), maxY: Double(1 - wide.minY) * Double(height)
        )
    }
}
