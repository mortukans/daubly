import XCTest
@testable import DaublyCore

/// The whole conversion against the reference in reference/daubly_core.c.
final class PipelineTests: XCTestCase {
    private struct File: Decodable {
        struct Case: Decodable {
            let colors: Int
            let detail: Double
            let longEdge: Int
            let mask: Data?
            let width: Int
            let height: Int
            let regions: Int
            let palette: [String]
            let label: Data
            let original: [[Double]]
            let smooth: [[Double]]
            let smallestArea: Int
            let smallestRadius: Double
        }
        let width: Int
        let height: Int
        let rgba: Data
        let cases: [Case]
    }

    private func image(_ file: File) throws -> PixelImage {
        try XCTUnwrap(PixelImage(width: file.width, height: file.height, rgba: [UInt8](file.rgba)))
    }

    func testStagesMatchTheReference() throws {
        let file = try Fixture.load(File.self, "pipeline.json")
        let picture = try image(file)
        for item in file.cases {
            let settings = ConversionSettings(colorCount: item.colors, detail: item.detail, longEdge: item.longEdge)
            let source = ConversionPipeline.prepare(picture, settings: settings)
            XCTAssertEqual(source.width, item.width)
            XCTAssertEqual(source.height, item.height)
            for row in item.original {
                let i = (Int(row[1]) * source.width + Int(row[0])) * 3
                for c in 0..<3 { XCTAssertEqual(Double(source.lab[i + c]), row[2 + c], accuracy: 1e-4) }
            }
            let mask = item.mask.flatMap { SubjectMask(width: item.width, height: item.height, values: [UInt8]($0)) }
            let tuning = ConversionTuning(detail: item.detail)
            let plane = LabPlane(width: source.width, height: source.height)
            for i in 0..<source.lab.count { plane.p[i] = source.lab[i] }
            Preparation.tone(plane, tuning)
            Preparation.blur(plane, passes: tuning.blur)
            Preparation.smooth(plane, mask: mask, tuning) {}
            for radius in tuning.crisp { Preparation.crisp(plane, radius: radius) }
            for row in item.smooth {
                let i = (Int(row[1]) * source.width + Int(row[0])) * 3
                for c in 0..<3 { XCTAssertEqual(Double(plane.p[i + c]), row[2 + c], accuracy: 2e-3, "colours \(item.colors)") }
            }
            withExtendedLifetime(plane) {}
        }
    }

    func testCanvasMatchesTheReference() throws {
        let file = try Fixture.load(File.self, "pipeline.json")
        let picture = try image(file)
        for item in file.cases {
            let settings = ConversionSettings(colorCount: item.colors, detail: item.detail, longEdge: item.longEdge)
            let source = ConversionPipeline.prepare(picture, settings: settings)
            let mask = item.mask.flatMap { SubjectMask(width: item.width, height: item.height, values: [UInt8]($0)) }
            let canvas = ConversionPipeline.convert(source, mask: mask, settings: settings) { _ in }
            XCTAssertEqual(canvas.palette.count, item.palette.count)
            XCTAssertLessThanOrEqual(abs(canvas.regionCount - item.regions), max(3, item.regions / 20))
            for (color, hex) in zip(canvas.palette, item.palette) {
                let expected = RGBColor(hex: UInt32(hex, radix: 16) ?? 0)
                XCTAssertLessThan(ColorMath.distanceSquared(ColorMath.lab(color), ColorMath.lab(expected)), 0.02 * 0.02)
            }
            // Rounding in the last bit may move a border pixel. Two in a hundred is generous.
            let expected = [UInt8](item.label)
            var different = 0
            for i in 0..<expected.count where canvas.regionColors[Int(canvas.regionMap[i])] != expected[i] { different += 1 }
            XCTAssertLessThan(Double(different) / Double(expected.count), 0.02)
        }
    }

    func testEveryRegionIsPaintable() throws {
        let file = try Fixture.load(File.self, "pipeline.json")
        let picture = try image(file)
        for detail in [0.0, 0.4, 1.0] {
            let settings = ConversionSettings(colorCount: 14, detail: detail, longEdge: 320)
            let canvas = ConversionPipeline.convert(ConversionPipeline.prepare(picture, settings: settings), mask: nil, settings: settings) { _ in }
            let tuning = ConversionTuning(detail: detail)
            for region in 0..<canvas.regionCount where canvas.regionCount > 1 {
                XCTAssertGreaterThanOrEqual(Float(canvas.areas[region]), tuning.minimumArea)
                let spot = try XCTUnwrap(canvas.spots(of: region).first)
                XCTAssertGreaterThanOrEqual(spot.radius, tuning.minimumRadius - 0.01)
                XCTAssertEqual(canvas.region(atX: Double(spot.x), y: Double(spot.y)), region)
            }
            let check = CoverageCheck(canvas)
            XCTAssertLessThan(Double(check.gaps) / Double(check.samples), 2e-5)
            XCTAssertLessThan(Double(check.overlaps) / Double(check.samples), 2e-5)
            XCTAssertLessThan(Double(check.moved) / Double(canvas.regionMap.count), 0.07)
        }
    }

    func testLightToDarkAndNoTwoAlike() throws {
        let file = try Fixture.load(File.self, "pipeline.json")
        let settings = ConversionSettings(colorCount: 20, detail: 0.7, longEdge: 240)
        let canvas = ConversionPipeline.convert(ConversionPipeline.prepare(try image(file), settings: settings), mask: nil, settings: settings) { _ in }
        let labs = canvas.palette.map { ColorMath.lab($0) }
        // Engine and reference sort before the colours are fitted into sRGB. Fitting a strong colour can move its lightness by about 0.015.
        for i in 1..<labs.count { XCTAssertGreaterThanOrEqual(labs[i - 1].l + 0.02, labs[i].l) }
        XCTAssertEqual(Set(canvas.palette).count, canvas.palette.count)
        XCTAssertEqual(Set(canvas.regionColors.map { Int($0) }), Set(0..<canvas.palette.count))
    }

    func testStrangePictures() throws {
        for (w, h) in [(8, 8), (40, 9), (30, 300)] {
            for kind in 0..<3 {
                var random = SplitMix64(seed: UInt64(w * 7 + kind))
                var bytes = [UInt8]()
                for _ in 0..<(w * h) {
                    let grey = kind == 0 ? UInt8(90) : UInt8(truncatingIfNeeded: random.next())
                    // Kind 2 is fully transparent.
                    bytes += kind == 2 ? [0, 0, 0, 0] : [grey, grey, UInt8(kind * 100), 255]
                }
                let picture = try XCTUnwrap(PixelImage(width: w, height: h, rgba: bytes))
                let settings = ConversionSettings(colorCount: 12, detail: 1, longEdge: max(w, h))
                let canvas = ConversionPipeline.convert(ConversionPipeline.prepare(picture, settings: settings), mask: nil, settings: settings) { _ in }
                XCTAssertGreaterThan(canvas.regionCount, 0)
                XCTAssertEqual(canvas.areas.reduce(0, +), canvas.width * canvas.height)
                if kind != 1 { XCTAssertEqual(canvas.regionCount, 1) }
            }
        }
    }

    func testCancelling() throws {
        struct Stop: Error {}
        let file = try Fixture.load(File.self, "pipeline.json")
        let settings = ConversionSettings(colorCount: 12, detail: 0.5, longEdge: 200)
        let source = ConversionPipeline.prepare(try image(file), settings: settings)
        XCTAssertThrowsError(try ConversionPipeline.convert(source, mask: nil, settings: settings) { progress in
            if progress > 0.5 { throw Stop() }
        })
        var last = -1.0
        _ = ConversionPipeline.convert(source, mask: nil, settings: settings) { progress in
            XCTAssertGreaterThanOrEqual(progress, 0)
            last = progress
        }
        XCTAssertEqual(last, 1)
    }

    func testSpeedOfAFullPicture() throws {
        let file = try Fixture.load(File.self, "pipeline.json")
        let settings = ConversionSettings(colorCount: 24, detail: 0.5)
        let source = ConversionPipeline.prepare(try image(file), settings: settings)
        // Prints the time. The target is below 3 s in a release build on a recent iPhone.
        measure(metrics: [XCTClockMetric(), XCTMemoryMetric()], options: {
            let options = XCTMeasureOptions()
            options.iterationCount = 1
            return options
        }()) {
            _ = ConversionPipeline.convert(source, mask: nil, settings: settings) { _ in }
        }
    }
}
