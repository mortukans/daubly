import XCTest
@testable import DaublyCore

private struct Rules: Decodable {
    struct Mixed: Decodable {
        struct Part: Decodable {
            let paint: String
            let parts: Int

            init(from decoder: Decoder) throws {
                var list = try decoder.unkeyedContainer()
                paint = try list.decode(String.self)
                parts = try list.decode(Int.self)
            }
        }
        let hex: String
        let parts: [Part]
    }
    struct Plan: Decodable {
        let width: Int
        let height: Int
        let paper: String
        let sheets: Int
        let landscape: Bool
        let scale: Double
        let columns: Int
        let rows: Int
        let tiles: [[Double]]
        let cm: [Double]
    }
    struct Hit: Decodable {
        let x: Double
        let y: Double
        let color: Int
        let tolerance: Double
        let kind: String
        let region: Int

        init(from decoder: Decoder) throws {
            var list = try decoder.unkeyedContainer()
            x = try list.decode(Double.self)
            y = try list.decode(Double.self)
            color = try list.decode(Int.self)
            tolerance = try list.decode(Double.self)
            kind = try list.decode(String.self)
            region = try list.decode(Int.self)
        }
    }
    let regions: Int
    let areas: [Int]
    let colors: [Int]
    let palette: [String]
    let spots: [[Double]]
    let painted: [Int]
    let hits: [Hit]
    let names: [String]
    let mixtures: [Mixed]
    let plans: [Plan]
    let millilitres: [Double]
    let lapse: [[Double]]
    let estimate: Double
}

final class CanvasTests: XCTestCase {
    private func hex(_ text: String) -> RGBColor { RGBColor(hex: UInt32(text, radix: 16) ?? 0) }

    // MARK: File

    func testReadsTheReferenceFile() throws {
        let rules = try Fixture.load(Rules.self, "rules.json")
        let canvas = try Fixture.sampleCanvas()
        XCTAssertEqual(canvas.regionCount, rules.regions)
        XCTAssertEqual(canvas.areas, rules.areas)
        XCTAssertEqual(canvas.regionColors.map { Int($0) }, rules.colors)
        XCTAssertEqual(canvas.palette, rules.palette.map { hex($0) })
        for region in 0..<canvas.regionCount {
            let spot = try XCTUnwrap(canvas.spots(of: region).first)
            XCTAssertEqual(Double(spot.x), rules.spots[region][0], accuracy: 0.04)
            XCTAssertEqual(Double(spot.y), rules.spots[region][1], accuracy: 0.04)
            XCTAssertEqual(Double(spot.radius), rules.spots[region][2], accuracy: 0.04)
        }
        let check = CoverageCheck(canvas)
        XCTAssertLessThan(Double(check.gaps + check.overlaps) / Double(check.samples), 4e-5)
    }

    func testRoundTrip() throws {
        let canvas = try Fixture.sampleCanvas()
        let data = try CanvasCoding.encode(canvas)
        XCTAssertEqual(try CanvasCoding.decode(data), canvas)
    }

    func testDamagedFilesThrow() throws {
        let data = try CanvasCoding.encode(Fixture.sampleCanvas())
        XCTAssertThrowsError(try CanvasCoding.decode(Data()))
        XCTAssertThrowsError(try CanvasCoding.decode(Data("hello world".utf8)))
        XCTAssertThrowsError(try CanvasCoding.decode(data.prefix(data.count / 2)))
        var newer = data
        newer[newer.startIndex + 4] = 9
        XCTAssertThrowsError(try CanvasCoding.decode(newer)) { XCTAssertEqual($0 as? CanvasCoding.Problem, .unknownVersion(9)) }
    }

    func testBoundsEncloseTheirRegion() throws {
        let canvas = try Fixture.sampleCanvas()
        for region in 0..<canvas.regionCount {
            let box = canvas.bounds[region]
            for (a, _) in CoverageCheck.segments(canvas, region) {
                XCTAssertGreaterThanOrEqual(a.x, box.minX - 0.001)
                XCTAssertLessThanOrEqual(a.x, box.maxX + 0.001)
                XCTAssertGreaterThanOrEqual(a.y, box.minY - 0.001)
                XCTAssertLessThanOrEqual(a.y, box.maxY + 0.001)
            }
        }
    }

    func testArcsKnowTheirSides() throws {
        let canvas = try Fixture.sampleCanvas()
        for region in 0..<canvas.regionCount {
            for arc in canvas.arcs(of: region) {
                let (a, b) = canvas.sides(ofArc: arc)
                XCTAssertTrue(a == region || b == region)
                XCTAssertNotEqual(a, b)
                XCTAssertEqual(b == nil, canvas.arcIsBorder[arc])
            }
        }
    }

    func testBrushDirections() throws {
        let canvas = try Fixture.sampleCanvas()
        let directions = BrushDirection.directions(for: canvas)
        XCTAssertEqual(directions.count, canvas.regionCount)
        for region in 0..<canvas.regionCount {
            let radius = canvas.spots(of: region).first?.radius ?? 0
            XCTAssertEqual(directions[region] == .dabs, radius < BrushDirection.smallRadius)
        }
        // xx, yy and xy moments of a wide, a tall and two slanted shapes.
        XCTAssertEqual(BrushDirection.direction(xx: 9, yy: 1, xy: 0), .horizontal)
        XCTAssertEqual(BrushDirection.direction(xx: 1, yy: 9, xy: 0), .vertical)
        XCTAssertEqual(BrushDirection.direction(xx: 5, yy: 5, xy: 4), .falling)
        XCTAssertEqual(BrushDirection.direction(xx: 5, yy: 5, xy: -4), .rising)
        XCTAssertEqual(BrushDirection.direction(region: 0, xx: 5, yy: 5, xy: 0), .rising)
        XCTAssertEqual(BrushDirection.direction(region: 1, xx: 5, yy: 5, xy: 0), .horizontal)
    }

    // MARK: Painting

    func testHitsMatchTheReference() throws {
        let rules = try Fixture.load(Rules.self, "rules.json")
        let canvas = try Fixture.sampleCanvas()
        var progress = PaintProgress(canvas: canvas)
        for region in rules.painted { XCTAssertTrue(progress.paint(region)) }
        for hit in rules.hits {
            let result = HitTester.test(Point(x: hit.x, y: hit.y), color: hit.color, tolerance: hit.tolerance, canvas: canvas, progress: progress)
            let expected: HitTester.Result
            switch hit.kind {
            case "hit": expected = .hit(hit.region)
            case "other": expected = .otherColor(region: hit.region)
            case "painted": expected = .painted(region: hit.region)
            default: expected = .outside
            }
            XCTAssertEqual(result, expected)
        }
    }

    func testStrokeOnlyTouchesTheSelectedColour() throws {
        let canvas = try Fixture.sampleCanvas()
        let progress = PaintProgress(canvas: canvas)
        let from = Point(x: 2, y: Double(canvas.height) / 2), to = Point(x: Double(canvas.width) - 2, y: Double(canvas.height) / 2)
        for color in 0..<canvas.palette.count {
            let regions = HitTester.stroke(from: from, to: to, radius: 5, color: color, canvas: canvas, progress: progress)
            XCTAssertEqual(Set(regions).count, regions.count)
            for region in regions { XCTAssertEqual(Int(canvas.regionColors[region]), color) }
            for x in 2..<(canvas.width - 2) {
                let region = Int(canvas.regionMap[(canvas.height / 2) * canvas.width + x])
                if Int(canvas.regionColors[region]) == color { XCTAssertTrue(regions.contains(region)) }
            }
        }
    }

    func testProgress() throws {
        let canvas = try Fixture.sampleCanvas()
        var progress = PaintProgress(canvas: canvas)
        XCTAssertEqual(progress.percent, 0)
        XCTAssertEqual(progress.nextOpenColor(after: -1), 0)
        XCTAssertEqual(progress.nextOpenColor(after: canvas.palette.count - 1), 0)
        XCTAssertNil(progress.undo())
        XCTAssertFalse(progress.paint(-1))
        XCTAssertFalse(progress.paint(canvas.regionCount))
        XCTAssertTrue(progress.paint(3))
        XCTAssertFalse(progress.paint(3))
        XCTAssertGreaterThanOrEqual(progress.percent, 1)
        XCTAssertEqual(progress.undo(), 3)
        XCTAssertEqual(progress, PaintProgress(canvas: canvas))
        for color in 0..<canvas.palette.count {
            XCTAssertFalse(progress.isDone(color: color))
            for region in canvas.regionsByColor[color] { XCTAssertTrue(progress.paint(region)) }
            XCTAssertTrue(progress.isDone(color: color))
            XCTAssertEqual(progress.nextOpenColor(after: color), color + 1 < canvas.palette.count ? color + 1 : nil)
        }
        XCTAssertTrue(progress.isComplete)
        XCTAssertEqual(progress.percent, 100)
        progress.startOver()
        XCTAssertEqual(progress.left, canvas.regionsByColor.map { $0.count })
    }

    func testHints() throws {
        let canvas = try Fixture.sampleCanvas()
        var progress = PaintProgress(canvas: canvas)
        for _ in 0..<PaintProgress.freeHints { XCTAssertTrue(progress.useHint()) }
        XCTAssertFalse(progress.useHint())
        progress.earnHints()
        XCTAssertEqual(progress.hintsLeft, PaintProgress.hintsPerReward)
        let color = 0
        let largest = try XCTUnwrap(progress.largestOpen(color: color, canvas: canvas))
        XCTAssertEqual(canvas.areas[largest], canvas.regionsByColor[color].map { canvas.areas[$0] }.max())
        let spot = try XCTUnwrap(canvas.spots(of: largest).first)
        XCTAssertEqual(progress.nearestOpen(color: color, to: Point(x: Double(spot.x), y: Double(spot.y)), canvas: canvas), largest)
        for region in canvas.regionsByColor[color] { progress.paint(region) }
        XCTAssertNil(progress.nearestOpen(color: color, to: Point(x: 0, y: 0), canvas: canvas))
    }

    func testSavingProgress() throws {
        let canvas = try Fixture.sampleCanvas()
        var progress = PaintProgress(canvas: canvas)
        for region in [5, 1, 4] { progress.paint(region) }
        _ = progress.useHint()
        progress.earnHints(5)
        progress.seconds = 75
        let data = progress.encoded()
        XCTAssertEqual(PaintProgress(data, canvas: canvas), progress)
        XCTAssertNil(PaintProgress(Data(data.dropLast()), canvas: canvas))
        XCTAssertNil(PaintProgress(Data([1, 1, 0]), canvas: canvas))
    }

    // MARK: Rules

    func testNamesAndMixtures() throws {
        let rules = try Fixture.load(Rules.self, "rules.json")
        XCTAssertEqual(PaintNames.names(for: rules.palette.map { hex($0) }).map { $0.id }, rules.names)
        XCTAssertEqual(Set(PaintNames.all.map { $0.id }).count, PaintNames.all.count)
        let mixer = PaintMixer()
        for item in rules.mixtures {
            let mixture = mixer.mixture(for: hex(item.hex))
            XCTAssertEqual(mixture.parts.map { $0.paint.id }, item.parts.map { $0.paint }, item.hex)
            XCTAssertEqual(mixture.parts.map { $0.parts }, item.parts.map { $0.parts }, item.hex)
        }
    }

    func testPrintPlans() throws {
        let rules = try Fixture.load(Rules.self, "rules.json")
        for item in rules.plans {
            let paper = try XCTUnwrap(PaperSize(rawValue: item.paper))
            let plan = PrintPlan(pictureWidth: item.width, pictureHeight: item.height, paper: paper, sheets: item.sheets)
            XCTAssertEqual(plan.isLandscape, item.landscape)
            XCTAssertEqual(plan.columns, item.columns)
            XCTAssertEqual(plan.rows, item.rows)
            XCTAssertEqual(plan.scale, item.scale, accuracy: 1e-9)
            XCTAssertEqual(plan.widthInCentimetres, item.cm[0], accuracy: 1e-6)
            XCTAssertEqual(plan.heightInCentimetres, item.cm[1], accuracy: 1e-6)
            XCTAssertEqual(plan.tiles.count, item.tiles.count)
            for (tile, expected) in zip(plan.tiles, item.tiles) {
                let values = [Double(tile.column), Double(tile.row), tile.source.minX, tile.source.minY, tile.source.maxX, tile.source.maxY, tile.originX, tile.originY]
                for (value, wanted) in zip(values, expected) { XCTAssertEqual(value, wanted, accuracy: 1e-6) }
                // Nothing leaves the printable area.
                XCTAssertGreaterThanOrEqual(tile.originX, PrintPlan.margin - 0.001)
                XCTAssertLessThanOrEqual(tile.originX + tile.source.width * plan.scale, plan.pageWidth - PrintPlan.margin + 0.001)
                XCTAssertLessThanOrEqual(tile.originY + tile.source.height * plan.scale, plan.pageHeight - PrintPlan.margin + 0.001)
            }
            XCTAssertEqual(plan.tiles.map { $0.source.maxX }.max() ?? 0, Double(item.width), accuracy: 0.001)
            XCTAssertEqual(plan.tiles.map { $0.source.maxY }.max() ?? 0, Double(item.height), accuracy: 0.001)
        }
        let canvas = try Fixture.sampleCanvas()
        let plan = PrintPlan(pictureWidth: canvas.width, pictureHeight: canvas.height, paper: .a4, sheets: 1)
        XCTAssertEqual(plan.millilitres(canvas: canvas), rules.millilitres)
    }

    func testTimeLapse() throws {
        let rules = try Fixture.load(Rules.self, "rules.json")
        for row in rules.lapse {
            XCTAssertEqual(TimeLapsePlan(count: Int(row[0])).start(of: Int(row[1])), row[2], accuracy: 1e-9)
        }
        let plan = TimeLapsePlan(count: 137)
        XCTAssertEqual(plan.duration, 10, accuracy: 1e-9)
        XCTAssertEqual(plan.frameCount, 300)
        for i in 1..<137 { XCTAssertGreaterThan(plan.start(of: i), plan.start(of: i - 1)) }
        XCTAssertEqual(plan.finished(at: 0), 0)
        XCTAssertEqual(plan.started(at: plan.intro), 0)
        XCTAssertEqual(plan.finished(at: plan.intro + plan.painting + 0.001), 137)
        for frame in stride(from: 0.0, through: 10, by: 0.37) {
            let done = plan.finished(at: frame), begun = plan.started(at: frame)
            XCTAssertLessThanOrEqual(done, begun)
            if done > 0 { XCTAssertEqual(plan.progress(of: done - 1, at: frame), 1) }
            if begun < 137 { XCTAssertEqual(plan.progress(of: begun, at: frame), 0) }
        }
        XCTAssertEqual(TimeLapsePlan(count: 0).finished(at: 5), 0)
    }

    func testNumbersAndTime() throws {
        let rules = try Fixture.load(Rules.self, "rules.json")
        let canvas = try Fixture.sampleCanvas()
        XCTAssertEqual(PaintingTime.estimate(canvas: canvas), rules.estimate, accuracy: 0.001)
        XCTAssertEqual(PaintingTime.minutes(20), 1)
        XCTAssertEqual(PaintingTime.minutes(630), 11)
        XCTAssertNil(NumberScale.visibleFontSize(radius: 3, digits: 2, scale: 0.4))
        XCTAssertEqual(NumberScale.visibleFontSize(radius: 300, digits: 1, scale: 1), NumberScale.largest)
        XCTAssertGreaterThan(NumberScale.fontSize(radius: 4, digits: 1, scale: 2), NumberScale.fontSize(radius: 4, digits: 2, scale: 2))
    }
}

final class SubjectMaskTests: XCTestCase {
    func testNothingToEmphasise() {
        XCTAssertNil(SubjectMaskBuilder.build(width: 20, height: 10, foreground: nil, faces: [], focus: 1))
        XCTAssertNil(SubjectMaskBuilder.build(width: 20, height: 10, foreground: [UInt8](repeating: 255, count: 200), faces: [], focus: 0))
        XCTAssertNil(SubjectMaskBuilder.build(width: 20, height: 10, foreground: [1, 2, 3], faces: [], focus: 1))
    }

    func testThreeLevels() throws {
        let w = 200, h = 100
        var foreground = [UInt8](repeating: 0, count: w * h)
        for y in 0..<h { for x in 100..<w { foreground[y * w + x] = 255 } }
        let face = Bounds(minX: 140, minY: 30, maxX: 180, maxY: 70)
        let mask = try XCTUnwrap(SubjectMaskBuilder.build(width: w, height: h, foreground: foreground, faces: [face], focus: 1))
        XCTAssertEqual(mask.values[50 * w + 20], 0)
        XCTAssertEqual(mask.values[10 * w + 120], 128)
        XCTAssertEqual(mask.values[50 * w + 160], 255)
        let half = try XCTUnwrap(SubjectMaskBuilder.build(width: w, height: h, foreground: foreground, faces: [], focus: 0.5))
        XCTAssertEqual(half.values[50 * w + 20], 64)
        // A face partly outside the picture must not crash.
        XCTAssertNotNil(SubjectMaskBuilder.build(width: w, height: h, foreground: nil, faces: [Bounds(minX: -30, minY: -10, maxX: 20, maxY: 500)], focus: 0))
    }
}
