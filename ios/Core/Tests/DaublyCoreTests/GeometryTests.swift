import XCTest
@testable import DaublyCore

/// Components, distances, border graph, curves and number spots of a hand-made map.
final class GeometryTests: XCTestCase {
    private struct File: Decodable {
        let width: Int
        let height: Int
        let label: Data
        let region: Data
        let count: Int
        let distance: Data
        let latticeStart: [Int32]
        let lattice: [Int32]
        let closed: [Bool]
        let border: [Bool]
        let ringRegion: [Int32]
        let ringStart: [Int32]
        let ringArcs: [Int32]
        let curveStart: [Int32]
        let curve: [Double]
        let spotStart: [Int32]
        let spots: [[Double]]
    }

    func testComponentsAndDistances() throws {
        let file = try Fixture.load(File.self, "geometry.json")
        let label = [UInt8](file.label), expected = file.region.int32s()
        var region = [Int32](repeating: 0, count: label.count)
        let count = RegionBuilder.components(label, width: file.width, height: file.height, to: &region)
        XCTAssertEqual(count, file.count)
        XCTAssertEqual(region, expected)
        var distance = [Float](repeating: 0, count: label.count)
        DistanceTransform.insideRegions(expected, width: file.width, height: file.height, to: &distance)
        XCTAssertEqual(distance, file.distance.floats())
    }

    func testDistanceToASetAgainstBruteForce() {
        let w = 23, h = 17
        var random = SplitMix64(seed: 5)
        let set = (0..<(w * h)).map { _ in random.unit() < 0.04 ? UInt8(1) : UInt8(0) }
        var out = [Float](repeating: 0, count: w * h)
        DistanceTransform.toSet(set, width: w, height: h, to: &out)
        for i in 0..<(w * h) {
            var best = Int.max
            for j in 0..<(w * h) where set[j] == 1 {
                let dx = i % w - j % w, dy = i / w - j / w
                best = min(best, dx * dx + dy * dy)
            }
            XCTAssertEqual(out[i], Float(best))
        }
    }

    func testBorderGraph() throws {
        let file = try Fixture.load(File.self, "geometry.json")
        let graph = ContourTracer.trace(file.region.int32s(), width: file.width, height: file.height)
        XCTAssertEqual(graph.latticeStart, file.latticeStart)
        XCTAssertEqual(graph.lattice, file.lattice)
        XCTAssertEqual(graph.arcIsClosed, file.closed)
        XCTAssertEqual(graph.arcIsBorder, file.border)
        XCTAssertEqual(graph.ringRegion, file.ringRegion)
        XCTAssertEqual(graph.ringStart, file.ringStart)
        XCTAssertEqual(graph.ringArcs, file.ringArcs)
        // Inside the picture every arc is used exactly twice, once in each direction.
        var uses = [Int32: Int]()
        for arc in graph.ringArcs { uses[arc, default: 0] += 1 }
        for arc in 0..<graph.arcCount {
            XCTAssertEqual(uses[Int32(arc * 2)], 1)
            XCTAssertEqual(uses[Int32(arc * 2 + 1)], graph.arcIsBorder[arc] ? nil : 1)
        }
    }

    func testCurvesAndSpots() throws {
        let file = try Fixture.load(File.self, "geometry.json")
        let region = file.region.int32s()
        let graph = ContourTracer.trace(region, width: file.width, height: file.height)
        let tuning = ConversionTuning(detail: 0.5)
        let curves = ArcSmoother(graph: graph, width: file.width, height: file.height, sigma: tuning.curveSigma, tolerance: tuning.curveTolerance, limit: tuning.curveLimit).run()
        XCTAssertEqual(curves.start, file.curveStart)
        XCTAssertEqual(curves.curve.count, file.curve.count)
        for (value, expected) in zip(curves.curve, file.curve) { XCTAssertEqual(Double(value), expected, accuracy: 0.01) }
        let labels = LabelPlacer.place(region, width: file.width, height: file.height, count: file.count, spacing: 150)
        XCTAssertEqual(labels.start, file.spotStart)
        for (spot, expected) in zip(labels.spots, file.spots) {
            XCTAssertEqual(Double(spot.x), expected[0], accuracy: 0.001)
            XCTAssertEqual(Double(spot.y), expected[1], accuracy: 0.001)
            XCTAssertEqual(Double(spot.radius), expected[2], accuracy: 0.001)
        }
    }

    func testRadixSort() {
        var random = SplitMix64(seed: 11)
        for size in [0, 1, 2, 500] {
            var keys = (0..<size).map { _ in random.next() >> UInt64(size % 40) }
            let expected = keys.sorted()
            keys.withUnsafeMutableBufferPointer { buffer in
                if let base = buffer.baseAddress { RadixSort.sort(base, count: size) }
            }
            XCTAssertEqual(keys, expected)
        }
    }
}
