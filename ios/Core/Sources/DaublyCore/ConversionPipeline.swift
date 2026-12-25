import Foundation

/// Photo in, canvas out. Runs on any thread, needs well under 250 MB for a 1,000 px picture.
public enum ConversionPipeline {
    /// The part that does not depend on the sliders. Keep it to make slider changes faster.
    public struct Source: Sendable {
        public let width: Int
        public let height: Int
        /// OKLab, three floats per pixel.
        let lab: [Float]
    }

    /// Scales the photo to the working size.
    public static func prepare(_ image: PixelImage, settings: ConversionSettings) -> Source {
        let size = settings.workingSize(width: image.width, height: image.height)
        let plane = Preparation.resample(image, width: size.width, height: size.height)
        defer { withExtendedLifetime(plane) {} }
        return Source(width: size.width, height: size.height, lab: plane.values.array(count: size.width * size.height * 3))
    }

    /// Converts a prepared photo.
    /// - Parameters:
    ///   - mask: must have the size of `source`, otherwise it is ignored.
    ///   - checkpoint: called often with the progress from 0 to 1. Throw from it to cancel.
    public static func convert(_ source: Source, mask: SubjectMask?, settings: ConversionSettings, checkpoint: (Double) throws -> Void) rethrows -> PaintCanvas {
        let tuning = ConversionTuning(detail: settings.detail)
        let mask = mask.flatMap { $0.width == source.width && $0.height == source.height ? $0 : nil }
        let plane = LabPlane(width: source.width, height: source.height)
        source.lab.withUnsafeBufferPointer { values in
            for i in 0..<min(values.count, plane.values.count) { plane.p[i] = values[i] }
        }
        try checkpoint(0.02)
        Preparation.tone(plane, tuning)
        Preparation.blur(plane, passes: tuning.blur)
        try checkpoint(0.08)
        try Preparation.smooth(plane, mask: mask, tuning) { try checkpoint(0.12) }
        for radius in tuning.crisp {
            Preparation.crisp(plane, radius: radius)
            try checkpoint(0.2)
        }
        let wanted = min(ConversionSettings.colorRange.upperBound, max(2, settings.colorCount))
        let palette = PaletteBuilder.build(plane, mask: mask, wanted: wanted, tuning: tuning, seed: settings.seed)
        try checkpoint(0.25)
        let builder = RegionBuilder(plane, palette: palette, mask: mask, tuning: tuning)
        try builder.run { try checkpoint(0.25 + 0.6 * $0) }
        let canvas = try assemble(builder, plane: plane, palette: palette, tuning: tuning, checkpoint: checkpoint)
        try checkpoint(1)
        return canvas
    }

    private static func assemble(_ builder: RegionBuilder, plane: LabPlane, palette: [Lab], tuning: ConversionTuning,
                                 checkpoint: (Double) throws -> Void) rethrows -> PaintCanvas {
        let w = plane.width, h = plane.height, n = plane.count
        let colors = finalPalette(plane, label: builder.label, palette: palette)
        let graph = ContourTracer.trace(builder.region.p, width: w, height: h)
        try checkpoint(0.9)
        let smoother = ArcSmoother(graph: graph, width: w, height: h, sigma: tuning.curveSigma, tolerance: tuning.curveTolerance, limit: tuning.curveLimit)
        let curves = smoother.run()
        try checkpoint(0.95)
        let labels = LabelPlacer.place(builder.region.p, width: w, height: h, count: builder.regionCount, spacing: tuning.labelSpacing)
        var regionColors = [UInt8](repeating: 0, count: builder.regionCount)
        var map = [UInt16](repeating: 0, count: n)
        for i in 0..<n {
            let region = Int(builder.region.p[i])
            map[i] = UInt16(region)
            regionColors[region] = colors.newIndex[Int(builder.label.p[i])]
        }
        withExtendedLifetime(builder) {}
        return PaintCanvas(width: w, height: h, palette: colors.palette, regionColors: regionColors, regionMap: map,
                           curveStart: curves.start, curve: curves.curve, arcIsBorder: graph.arcIsBorder,
                           ringRegion: graph.ringRegion, ringStart: graph.ringStart, ringArcs: graph.ringArcs,
                           spotStart: labels.start, spots: labels.spots)
    }

    /// Drops colours nobody uses and moves each colour towards the mean of what it really covers.
    private static func finalPalette(_ plane: LabPlane, label: Plane<UInt8>, palette: [Lab]) -> (palette: [RGBColor], newIndex: [UInt8]) {
        var sums = [Double](repeating: 0, count: palette.count * 4)
        sums.withUnsafeMutableBufferPointer { sum in
            for i in 0..<plane.count {
                let c = Int(label.p[i]) * 4, p = plane.p + i * 3
                sum[c] += 1
                sum[c + 1] += Double(p[0])
                sum[c + 2] += Double(p[1])
                sum[c + 3] += Double(p[2])
            }
        }
        var used = [(old: Int, l: Double, a: Double, b: Double)]()
        for (i, color) in palette.enumerated() where sums[i * 4] > 0 {
            let count = sums[i * 4]
            let l = 0.35 * Double(color.l) + 0.65 * sums[i * 4 + 1] / count
            let a = 0.35 * Double(color.a) + 0.65 * sums[i * 4 + 2] / count
            let b = 0.35 * Double(color.b) + 0.65 * sums[i * 4 + 3] / count
            used.append((old: i, l: l, a: a, b: b))
        }
        used.sort { $0.l != $1.l ? $0.l > $1.l : $0.old < $1.old }
        let paints = lightToDark(used.map { (old: $0.old, color: ColorMath.rgb(Lab(l: Float($0.l), a: Float($0.a), b: Float($0.b)))) })
        var newIndex = [UInt8](repeating: 0, count: palette.count)
        for (new, paint) in paints.enumerated() { newIndex[paint.old] = UInt8(new) }
        return (paints.map { $0.color }, newIndex)
    }

    /// A strong colour changes its lightness when it is fitted into sRGB, and the painter sees the fitted one.
    /// Steps nobody can see keep the order of the reference.
    private static func lightToDark(_ paints: [(old: Int, color: RGBColor)]) -> [(old: Int, color: RGBColor)] {
        let invisible: Float = 0.004
        var out = paints.map { (paint: $0, l: ColorMath.lab($0.color).l) }
        for i in stride(from: 1, to: out.count, by: 1) {
            let value = out[i]
            var j = i - 1
            while j >= 0 && out[j].l + invisible < value.l {
                out[j + 1] = out[j]
                j -= 1
            }
            out[j + 1] = value
        }
        return out.map { $0.paint }
    }
}
