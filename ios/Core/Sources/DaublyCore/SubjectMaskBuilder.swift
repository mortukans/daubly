import Foundation

/// Turns what Vision found into the mask the converter understands.
public enum SubjectMaskBuilder {
    /// - Parameters:
    ///   - width: working width, see `ConversionSettings.workingSize`.
    ///   - height: working height.
    ///   - foreground: 0 to 255 per pixel in the working size, or nil when no subject was found.
    ///   - faces: rectangles around faces, of people or animals, in working pixels.
    ///   - focus: 0 treats everything alike, 1 calms the background as much as possible.
    /// - Returns: nil when there is nothing to emphasise.
    public static func build(width: Int, height: Int, foreground: [UInt8]?, faces: [Bounds], focus: Double) -> SubjectMask? {
        let strength = min(1, max(0, focus))
        let subject = foreground.flatMap { $0.count == width * height ? $0 : nil }
        guard width > 0, height > 0, (subject != nil && strength > 0) || !faces.isEmpty else { return nil }
        var values = [UInt8](repeating: 128, count: width * height)
        if let subject {
            for i in 0..<values.count { values[i] = UInt8(128 - 128 * strength * (1 - Double(subject[i]) / 255)) }
        }
        for face in faces {
            let cx = (face.minX + face.maxX) / 2, cy = (face.minY + face.maxY) / 2
            let rx = max(1, face.width / 2), ry = max(1, face.height / 2)
            let x0 = max(0, Int(face.minX)), x1 = min(width - 1, Int(face.maxX)), y0 = max(0, Int(face.minY)), y1 = min(height - 1, Int(face.maxY))
            guard x0 <= x1, y0 <= y1 else { continue }
            for y in y0...y1 {
                for x in x0...x1 {
                    let u = (Double(x) + 0.5 - cx) / rx, v = (Double(y) + 0.5 - cy) / ry
                    if u * u + v * v <= 1 { values[y * width + x] = 255 }
                }
            }
        }
        soften(&values, width: width, height: height, radius: max(1, max(width, height) / 100))
        return SubjectMask(width: width, height: height, values: values)
    }

    /// Two box blurs, so the change in detail has no visible edge.
    private static func soften(_ values: inout [UInt8], width w: Int, height h: Int, radius: Int) {
        for _ in 0..<2 {
            for y in 0..<h { blur(&values, start: y * w, step: 1, count: w, radius: radius) }
            for x in 0..<w { blur(&values, start: x, step: w, count: h, radius: radius) }
        }
    }

    private static func blur(_ values: inout [UInt8], start: Int, step: Int, count: Int, radius: Int) {
        let line = (0..<count).map { Int(values[start + $0 * step]) }
        var sum = 0, inside = 0
        for x in (-radius)..<count {
            if x + radius < count {
                sum += line[x + radius]
                inside += 1
            }
            if x - radius - 1 >= 0 {
                sum -= line[x - radius - 1]
                inside -= 1
            }
            if x >= 0 { values[start + x * step] = UInt8(sum / inside) }
        }
    }
}
