import DaublyCore
import UIKit
import XCTest
@testable import Daubly

@MainActor
final class PlanAndContentTests: XCTestCase {
    func testFreePlan() {
        let free = PlanLimits(isPro: false), pro = PlanLimits(isPro: true)
        XCTAssertTrue(free.canAddPhoto(existing: 2, extra: 0))
        XCTAssertFalse(free.canAddPhoto(existing: 3, extra: 0))
        XCTAssertTrue(free.canAddPhoto(existing: 3, extra: 1))
        XCTAssertTrue(pro.canAddPhoto(existing: 300, extra: 0))
        XCTAssertFalse(free.canPrint(credits: 0))
        XCTAssertTrue(free.canPrint(credits: 1))
        XCTAssertTrue(free.allows(.round))
        XCTAssertFalse(free.allows(.dabs))
        let wish = ConversionSettings(colorCount: 60, detail: 3)
        XCTAssertEqual(free.clamped(wish).colorCount, 16)
        XCTAssertEqual(free.clamped(wish).detail, PlanLimits.freeDetail)
        XCTAssertEqual(pro.clamped(wish).colorCount, 40)
        XCTAssertEqual(pro.clamped(wish).detail, 1)
    }

    func testEveryBuiltInPictureOpens() throws {
        XCTAssertFalse(BuiltInPictures.all.isEmpty)
        for picture in BuiltInPictures.all {
            let canvas = try picture.loadCanvas().canvas
            XCTAssertEqual(canvas.width, picture.width, picture.id)
            XCTAssertEqual(canvas.regionCount, picture.regions, picture.id)
            XCTAssertEqual(canvas.palette.count, picture.colors, picture.id)
            XCTAssertEqual(PaintingTime.minutes(PaintingTime.estimate(canvas: canvas)), picture.minutes, picture.id)
            XCTAssertNotNil(UIImage(named: picture.imageName), picture.id)
            XCTAssertNotEqual(picture.title, "picture." + picture.id, "no title")
        }
        let first = try XCTUnwrap(BuiltInPictures.first)
        XCTAssertNotNil(UIImage(named: first.photoName))
    }

    func testEveryPaintHasAName() {
        for paint in PaintNames.all { XCTAssertNotEqual(PaintText.name(paint), "paint." + paint.id) }
        for paint in BasicPaint.allCases { XCTAssertNotEqual(PaintText.name(paint), "basic." + paint.id) }
        let single = PaintMixer().mixture(for: BasicPaint.white.rgb)
        XCTAssertEqual(PaintText.mixture(single), PaintText.name(BasicPaint.white))
    }

    func testFontsAreBundled() {
        for name in ["Unbounded-Medium", "Unbounded-SemiBold", "Unbounded-Bold"] { XCTAssertNotNil(UIFont(name: name, size: 12), name) }
    }

    func testTexturesAndSoundsAreBundled() {
        for name in ["canvas_shade", "canvas_light", "stroke_a_shade", "stroke_b_light", "stroke_c_shade", "stroke_d_light", "brush_dab_1", "brush_dab_3"] {
            XCTAssertEqual(UIImage(named: name)?.cgImage.map { $0.width >= 256 }, true, name)
        }
        for name in ["brush_1", "brush_2", "brush_3", "lid", "varnish"] {
            XCTAssertNotNil(Bundle.main.url(forResource: name, withExtension: "wav"), name)
        }
    }

    func testCropBoxKeepsItsShape() {
        var box = CropBox(photoRatio: 1.5, shape: .square)
        XCTAssertEqual(box.rect.width * 1.5, box.rect.height, accuracy: 0.0001)
        box.drag(.bottomRight, to: CGPoint(x: 5, y: 5))
        XCTAssertLessThanOrEqual(box.rect.maxX, 1.0001)
        XCTAssertLessThanOrEqual(box.rect.maxY, 1.0001)
        XCTAssertEqual(box.rect.width * 1.5, box.rect.height, accuracy: 0.0001)
        let start = box.rect
        box.move(from: start, by: CGSize(width: -9, height: -9))
        XCTAssertEqual(box.rect.origin, .zero)
        XCTAssertEqual(box.rect.size, start.size)
        box.select(.fourFive)
        XCTAssertEqual(box.rect.width * 1.5 / box.rect.height, 0.8, accuracy: 0.0001)
        box.select(.original)
        XCTAssertEqual(box.rect.width, box.rect.height, accuracy: 0.0001)
    }
}
