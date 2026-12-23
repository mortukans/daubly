import CoreGraphics
import DaublyCore
import Foundation
import ImageIO
import UIKit
import UniformTypeIdentifiers

enum PhotoError: Error {
    case unreadable
}

/// Reads photos small enough to work with, upright and without loading the full size into memory.
enum PhotoLoader {
    static let longestSide = 2400
    /// Longest side of the cut-out that is kept with a painting and goes into the converter.
    static let keptSide = 1400
    /// Small cut-outs are enlarged softly to the working size. The converter alone would only repeat their pixels, and stairs would show.
    static let smallestSide = 1000

    static func downsample(_ data: Data) throws -> UIImage {
        let sourceOptions = [kCGImageSourceShouldCache: false] as CFDictionary
        guard let source = CGImageSourceCreateWithData(data as CFData, sourceOptions) else { throw PhotoError.unreadable }
        let options = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: longestSide
        ] as [CFString: Any] as CFDictionary
        guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options) else { throw PhotoError.unreadable }
        return UIImage(cgImage: image)
    }

    /// Cuts out a part given in unit coordinates (0 to 1, origin top left) and limits its size.
    static func crop(_ image: UIImage, to unitRect: CGRect) -> CGImage? {
        guard let source = image.cgImage else { return nil }
        let full = CGRect(x: 0, y: 0, width: source.width, height: source.height)
        let rect = CGRect(
            x: unitRect.minX * full.width, y: unitRect.minY * full.height,
            width: unitRect.width * full.width, height: unitRect.height * full.height
        ).integral.intersection(full)
        guard rect.width >= 1, rect.height >= 1, let part = source.cropping(to: rect) else { return nil }
        let longest: CGFloat = max(rect.width, rect.height)
        let scale: CGFloat = longest < CGFloat(smallestSide) ? CGFloat(smallestSide) / longest : min(1, CGFloat(keptSide) / longest)
        return redraw(part, width: max(1, Int((rect.width * scale).rounded())), height: max(1, Int((rect.height * scale).rounded())))
    }

    /// The picture as sRGB bytes for the converter.
    static func pixels(_ image: CGImage) -> PixelImage? {
        guard let copy = redraw(image, width: image.width, height: image.height), let data = copy.dataProvider?.data as Data? else { return nil }
        let width: Int = copy.width, height: Int = copy.height, stride: Int = copy.bytesPerRow
        guard stride >= width * 4, data.count >= stride * (height - 1) + width * 4 else { return nil }
        if stride == width * 4 { return PixelImage(width: width, height: height, rgba: [UInt8](data.prefix(stride * height))) }
        var bytes = [UInt8]()
        bytes.reserveCapacity(width * height * 4)
        for y in 0 ..< height { bytes.append(contentsOf: data[(data.startIndex + y * stride) ..< (data.startIndex + y * stride + width * 4)]) }
        return PixelImage(width: width, height: height, rgba: bytes)
    }

    /// Always RGBA, 8 bits, sRGB, premultiplied, whatever the source was.
    private static func redraw(_ image: CGImage, width: Int, height: Int) -> CGImage? {
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(
                data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4, space: space,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
              ) else { return nil }
        context.interpolationQuality = .high
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        return context.makeImage()
    }

    static func jpeg(_ image: CGImage, quality: CGFloat = 0.86) -> Data? { UIImage(cgImage: image).jpegData(compressionQuality: quality) }

    static func png(_ image: CGImage) -> Data? { UIImage(cgImage: image).pngData() }
}
