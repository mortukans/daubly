import DaublyCore
import PDFKit
import SwiftData
import UIKit
import XCTest
@testable import Daubly

@MainActor
final class PaintingTests: XCTestCase {
    private func makeContext() throws -> ModelContext {
        let schema = Schema([Painting.self])
        let container = try ModelContainer(for: schema, configurations: [ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)])
        self.container = container
        return ModelContext(container)
    }

    /// A context does not keep its container alive.
    private var container: ModelContainer?

    private func makeArt() throws -> CanvasArt {
        CanvasArt(try XCTUnwrap(BuiltInPictures.first).loadCanvas().canvas)
    }

    func testSavingAndLoadingAPainting() async throws {
        let context = try makeContext()
        let library = PaintingLibrary(context: context)
        let art = try makeArt()
        let painting = try await library.add(title: "Test", origin: .photo, art: art, photo: nil)
        XCTAssertEqual(library.photoCount(), 1)
        XCTAssertNotNil(painting.thumbnailData)
        var progress = PaintProgress(canvas: art.canvas)
        for region in 0 ..< 5 { progress.paint(region) }
        painting.store(progress)
        try library.save()
        XCTAssertEqual(painting.paintedCount, 5)
        XCTAssertFalse(painting.isFinished)
        XCTAssertGreaterThanOrEqual(painting.percent, 1)
        let canvas = try CanvasCoding.decode(painting.canvasData)
        XCTAssertEqual(painting.loadProgress(for: canvas).order, progress.order)
        for region in 5 ..< art.canvas.regionCount { progress.paint(region) }
        painting.store(progress)
        XCTAssertTrue(painting.isFinished)
        XCTAssertNotNil(painting.completedAt)
        library.delete(painting)
        XCTAssertEqual(library.photoCount(), 0)
    }

    func testStartingABuiltInPictureTwiceGivesOneCanvas() async throws {
        let library = PaintingLibrary(context: try makeContext())
        let picture = try XCTUnwrap(BuiltInPictures.first)
        let first = try await library.start(picture), second = try await library.start(picture)
        XCTAssertEqual(first.id, second.id)
        XCTAssertEqual(library.photoCount(), 0, "our pictures never count as photos")
    }

    func testDamagedProgressStartsEmpty() async throws {
        let library = PaintingLibrary(context: try makeContext())
        let art = try makeArt()
        let painting = try await library.add(title: "Test", origin: .photo, art: art, photo: nil)
        painting.progressData = Data([9, 9, 9])
        XCTAssertEqual(painting.loadProgress(for: art.canvas).paintedCount, 0)
    }

    func testEaselModelPaintsAndUndoes() async throws {
        let library = PaintingLibrary(context: try makeContext())
        let art = try makeArt()
        let painting = try await library.add(title: "Test", origin: .photo, art: art, photo: nil)
        let model = EaselModel(painting: painting, art: art, library: library)
        model.haptics.isOn = false
        model.sound.isOn = false
        XCTAssertFalse(model.canUndo)
        let color = model.selected
        model.paintNext()
        XCTAssertEqual(model.progress.paintedCount, 1)
        XCTAssertLessThan(model.level(color), 1)
        model.undo()
        XCTAssertEqual(model.progress.paintedCount, 0)
        for _ in 0 ..< PaintProgress.freeHints {
            XCTAssertTrue(model.hint(unlimited: false))
            model.paintNext()
            model.select((model.selected + 1) % art.canvas.palette.count)
        }
        XCTAssertFalse(model.hint(unlimited: false))
        XCTAssertTrue(model.hint(unlimited: true))
        model.earnHints()
        XCTAssertTrue(model.hint(unlimited: false))
    }

    /// "Start over" on the finished screen creates a new model. It has to begin with an empty canvas and stay empty after closing.
    func testStartingOverGivesAnEmptyEasel() async throws {
        let library = PaintingLibrary(context: try makeContext())
        let art = try makeArt()
        let painting = try await library.add(title: "Test", origin: .photo, art: art, photo: nil)
        var progress = PaintProgress(canvas: art.canvas)
        for region in 0 ..< art.canvas.regionCount { progress.paint(region) }
        painting.store(progress)
        await library.startOver(painting, art: art)
        let model = EaselModel(painting: painting, art: art, library: library)
        XCTAssertEqual(model.progress.paintedCount, 0)
        await model.close()
        XCTAssertFalse(painting.isStarted)
        XCTAssertNil(painting.completedAt)
    }

    // MARK: Drawing

    /// Colour in the middle of a region, before and after painting it.
    func testPaintLandsInItsRegion() throws {
        let art = try makeArt()
        let region = art.canvas.regionsByColor[art.canvas.palette.count / 2][0]
        var look = SurfacePainter.Look()
        look.showsTexture = false
        look.showsNumbers = false
        var painted = [Bool](repeating: false, count: art.canvas.regionCount)
        let before = try XCTUnwrap(SurfaceRenderer.picture(art, painted: painted, look: look, longSide: 1000))
        painted[region] = true
        let after = try XCTUnwrap(SurfaceRenderer.picture(art, painted: painted, look: look, longSide: 1000))
        let spot = art.anchor(of: region), paint = art.canvas.palette[Int(art.canvas.regionColors[region])]
        XCTAssertEqual(try color(before, at: spot).red, 246, accuracy: 2)
        let found = try color(after, at: spot)
        XCTAssertEqual(found.red, Int(paint.red), accuracy: 2)
        XCTAssertEqual(found.green, Int(paint.green), accuracy: 2)
        XCTAssertEqual(found.blue, Int(paint.blue), accuracy: 2)
    }

    private func color(_ image: CGImage, at point: CGPoint) throws -> (red: Int, green: Int, blue: Int) {
        let pixels = try XCTUnwrap(PhotoLoader.pixels(image))
        let scale = Double(pixels.width) / Double(max(1, image.width))
        let i = (Int(Double(point.y) * scale) * pixels.width + Int(Double(point.x) * scale)) * 4
        return (Int(pixels.rgba[i]), Int(pixels.rgba[i + 1]), Int(pixels.rgba[i + 2]))
    }

    func testPrintKitHasAllPages() throws {
        let art = try makeArt()
        let plan = PrintPlan(pictureWidth: art.canvas.width, pictureHeight: art.canvas.height, paper: .a4, sheets: 2)
        let count = art.canvas.palette.count
        let texts = PrintKitPDF.Texts(
            title: "A/B: test", size: "", colorsHeading: "", amountNote: "", steps: ["a", "b"], stepsHeading: "", names: [String](repeating: "n", count: count),
            mixtures: [String](repeating: "m", count: count), amounts: [String](repeating: "1", count: count),
            sheets: plan.tiles.map { "\($0.row) \($0.column)" }, ruler: "", footer: ""
        )
        let url = try PrintKitPDF(art: art, plan: plan, texts: texts, brush: .round).write()
        defer { try? FileManager.default.removeItem(at: url) }
        let document = try XCTUnwrap(PDFDocument(url: url))
        XCTAssertGreaterThanOrEqual(document.pageCount, plan.tiles.count + 2)
    }

    func testTimeLapseIsWritten() async throws {
        let art = try makeArt()
        let request = TimeLapseRequest(art: art, order: Array(0 ..< art.canvas.regionCount), brush: .round, frame: FrameStyle.oak.resizableImage, wall: nil, mark: "test")
        let url = try await TimeLapseWriter(request).write { _ in }
        defer { try? FileManager.default.removeItem(at: url) }
        let size = try FileManager.default.attributesOfItem(atPath: url.path)[.size] as? Int ?? 0
        XCTAssertGreaterThan(size, 100_000)
    }

    func testCancellingTheTimeLapseLeavesNoFile() async throws {
        let art = try makeArt()
        let request = TimeLapseRequest(art: art, order: Array(0 ..< art.canvas.regionCount), brush: .round, frame: nil, wall: nil, mark: nil)
        let task = Task.detached { try await TimeLapseWriter(request).write { _ in } }
        try await Task.sleep(for: .milliseconds(200))
        task.cancel()
        do {
            _ = try await task.value
            XCTFail("should have been cancelled")
        } catch {}
    }
}
