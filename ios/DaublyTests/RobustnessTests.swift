import AVFoundation
import CoreImage
import DaublyCore
import ImageIO
import SwiftData
import UIKit
import UniformTypeIdentifiers
import XCTest
@testable import Daubly

/// Photos of every kind, and the easel when many things happen at once.
@MainActor
final class RobustnessTests: XCTestCase {
    // MARK: Photos

    /// Red in the upper left quarter, blue in the lower right one, green elsewhere.
    private func picture(width: Int, height: Int) throws -> CGImage {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.preferredRange = .standard
        format.opaque = true
        let image = UIGraphicsImageRenderer(size: CGSize(width: width, height: height), format: format).image { context in
            UIColor.green.setFill()
            context.fill(CGRect(x: 0, y: 0, width: width, height: height))
            UIColor.red.setFill()
            context.fill(CGRect(x: 0, y: 0, width: width / 2, height: height / 2))
            UIColor.blue.setFill()
            context.fill(CGRect(x: width / 2, y: height / 2, width: width / 2, height: height / 2))
        }
        return try XCTUnwrap(image.cgImage)
    }

    private func file(_ image: CGImage, type: UTType, orientation: Int = 1) throws -> Data {
        let data = NSMutableData()
        let target = try XCTUnwrap(CGImageDestinationCreateWithData(data, type.identifier as CFString, 1, nil), "no encoder for \(type)")
        CGImageDestinationAddImage(target, image, [kCGImagePropertyOrientation: orientation] as CFDictionary)
        XCTAssertTrue(CGImageDestinationFinalize(target), "\(type)")
        return data as Data
    }

    private func color(_ image: CGImage, _ x: Double, _ y: Double) throws -> [Int] {
        let pixels = try XCTUnwrap(PhotoLoader.pixels(image))
        let i = (Int(y * Double(pixels.height)) * pixels.width + Int(x * Double(pixels.width))) * 4
        return [Int(pixels.rgba[i]), Int(pixels.rgba[i + 1]), Int(pixels.rgba[i + 2])]
    }

    /// Most memory this process has used so far, in MB.
    private func peakMemory() -> Int {
        var info = task_vm_info_data_t()
        var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<natural_t>.size)
        let result = withUnsafeMutablePointer(to: &info) { pointer in
            pointer.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count) }
        }
        return result == KERN_SUCCESS ? Int(info.ledger_phys_footprint_peak) / 1_048_576 : -1
    }

    func testA48MegapixelPhotoOpensSmall() throws {
        let data: Data = try autoreleasepool { try file(try picture(width: 8064, height: 6048), type: .jpeg) }
        let before = peakMemory()
        let image = try PhotoLoader.downsample(data)
        print("48 MP: peak before \(before) MB, after \(peakMemory()) MB")
        XCTAssertEqual(image.size.width, 2400, accuracy: 1)
        XCTAssertEqual(image.size.height, 1800, accuracy: 1)
        let part = try XCTUnwrap(PhotoLoader.crop(image, to: CGRect(x: 0, y: 0, width: 1, height: 1)))
        XCTAssertEqual(max(part.width, part.height), PhotoLoader.keptSide)
    }

    func testHeicAndTurnedPhotosAreUpright() throws {
        for type in [UTType.heic, .jpeg, .png] {
            let image = try PhotoLoader.downsample(try file(try picture(width: 1200, height: 800), type: type))
            XCTAssertEqual(image.size, CGSize(width: 1200, height: 800), "\(type)")
            let corner = try color(try XCTUnwrap(image.cgImage), 0.1, 0.1)
            XCTAssertGreaterThan(corner[0], 200, "\(type)")
            XCTAssertLessThan(corner[2], 90, "\(type)")
        }
        // 6: the camera was held upright. The stored upper left corner belongs to the upper right.
        let turned = try PhotoLoader.downsample(try file(try picture(width: 1200, height: 800), type: .jpeg, orientation: 6))
        XCTAssertEqual(turned.size, CGSize(width: 800, height: 1200))
        XCTAssertGreaterThan(try color(try XCTUnwrap(turned.cgImage), 0.9, 0.1)[0], 200)
        XCTAssertGreaterThan(try color(try XCTUnwrap(turned.cgImage), 0.1, 0.9)[2], 200)
    }

    func testTransparentPicturesLieOnWhite() throws {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = false
        let image = UIGraphicsImageRenderer(size: CGSize(width: 1200, height: 1200), format: format).image { context in
            UIColor.red.setFill()
            context.fill(CGRect(x: 400, y: 400, width: 400, height: 400))
        }
        let loaded = try PhotoLoader.downsample(try XCTUnwrap(image.pngData()))
        let part = try XCTUnwrap(PhotoLoader.crop(loaded, to: CGRect(x: 0, y: 0, width: 1, height: 1)))
        let stored = try XCTUnwrap(UIImage(data: try XCTUnwrap(PhotoLoader.jpeg(part)))?.cgImage)
        for channel in try color(stored, 0.05, 0.05) { XCTAssertGreaterThan(channel, 245) }
        XCTAssertGreaterThan(try color(stored, 0.5, 0.5)[0], 200)
    }

    func testDamagedPhotosAreRefused() throws {
        XCTAssertThrowsError(try PhotoLoader.downsample(Data()))
        XCTAssertThrowsError(try PhotoLoader.downsample(Data([1, 2, 3, 4])))
        XCTAssertThrowsError(try PhotoLoader.downsample(Data("no picture".utf8)))
    }

    /// A panorama and a long screenshot, from the file to the painted canvas.
    func testVeryWideAndVeryTallPhotosBecomeCanvases() async throws {
        for (width, height) in [(12000, 2400), (1000, 9000)] {
            let image = try PhotoLoader.downsample(try file(try picture(width: width, height: height), type: .jpeg))
            XCTAssertEqual(image.size.width / image.size.height, CGFloat(width) / CGFloat(height), accuracy: 0.02)
            XCTAssertGreaterThanOrEqual(min(image.size.width, image.size.height), 660, "too few pixels for a square cut-out")
            XCTAssertLessThanOrEqual(max(image.size.width, image.size.height), 6000)
            let crop = CropModel(photo: image)
            for box in [crop.box.rect, CGRect(x: 0, y: 0, width: 1, height: 1)] {
                let part = try XCTUnwrap(PhotoLoader.crop(image, to: box))
                let art = try await ConversionEngine(image: part).convert(ConversionSettings(colorCount: 8, detail: 0.5), focus: 0.5) { _ in }
                XCTAssertGreaterThan(art.canvas.regionCount, 1)
                XCTAssertEqual(Double(art.size.width / art.size.height), Double(part.width) / Double(part.height), accuracy: 0.05 * Double(part.width) / Double(part.height))
                let all = [Bool](repeating: true, count: art.canvas.regionCount)
                XCTAssertNotNil(PaintingLibrary.thumbnail(art, painted: all, brush: .round))
                let request = TimeLapseRequest(art: art, order: Array(0 ..< art.canvas.regionCount), brush: .round, frame: FrameStyle.oak.resizableImage, wall: nil, mark: nil)
                let url = try await TimeLapseWriter(request).write { _ in }
                try FileManager.default.removeItem(at: url)
            }
        }
    }

    // MARK: Saving

    /// The progress has to be in the file, not only in memory: a second container on the same file stands for the next launch.
    func testPaintSurvivesTheEndOfTheApp() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let schema = Schema([Painting.self]), url = folder.appendingPathComponent("test.store")
        let art = CanvasArt(try XCTUnwrap(BuiltInPictures.first).loadCanvas().canvas)
        let first = try ModelContainer(for: schema, configurations: [ModelConfiguration(schema: schema, url: url)])
        let library = PaintingLibrary(context: ModelContext(first))
        let painting = try await library.add(title: "Test", origin: .photo, art: art, photo: nil)
        let model = EaselModel(painting: painting, art: art, library: library)
        model.haptics.isOn = false
        model.sound.isOn = false
        for _ in 0 ..< 50 {
            if model.progress.isDone(color: model.selected), let next = model.progress.nextOpenColor(after: model.selected) { model.select(next) }
            model.paintNext()
        }
        XCTAssertEqual(model.progress.paintedCount, 50)
        // What the easel does as soon as the app is no longer in front.
        model.save()
        let second = try ModelContainer(for: schema, configurations: [ModelConfiguration(schema: schema, url: url)])
        let found = try XCTUnwrap(try ModelContext(second).fetch(FetchDescriptor<Painting>()).first)
        XCTAssertEqual(found.loadProgress(for: art.canvas).order, model.progress.order)
    }

    // MARK: Film preview

    private func waitUntil(_ limit: Double = 20, _ isTrue: () -> Bool) async throws -> Bool {
        for _ in 0 ..< Int(limit * 10) {
            if isTrue() { return true }
            try await Task.sleep(for: .milliseconds(100))
        }
        return isTrue()
    }

    /// The system has paused the film, or it could not be loaded while the app was away.
    func testFilmWakesUpAfterTheAppWasAway() async throws {
        let art = CanvasArt(try XCTUnwrap(BuiltInPictures.first).loadCanvas().canvas)
        let request = TimeLapseRequest(art: art, order: Array(0 ..< 20), brush: .round, frame: nil, wall: nil, mark: nil)
        let made = try await TimeLapseWriter(request).write { _ in }
        let place = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".mp4")
        defer { for url in [made, place] { try? FileManager.default.removeItem(at: url) } }

        // Nothing there yet: the item fails for good.
        let player = AVPlayer(url: place)
        player.isMuted = true
        player.play()
        let hasFailed = try await waitUntil { player.currentItem?.status == .failed }
        XCTAssertTrue(hasFailed)
        try FileManager.default.moveItem(at: made, to: place)
        FilmPlayer.wake(player, isPlaying: true)
        let isReady = try await waitUntil { player.currentItem?.status == .readyToPlay }
        XCTAssertTrue(isReady)
        XCTAssertGreaterThan(player.rate, 0)

        player.pause()
        let item = player.currentItem
        FilmPlayer.wake(player, isPlaying: false)
        XCTAssertEqual(player.rate, 0, "the painter had paused it")
        FilmPlayer.wake(player, isPlaying: true)
        XCTAssertGreaterThan(player.rate, 0)
        XCTAssertTrue(player.currentItem === item, "a healthy film is not loaded again")
        player.pause()
    }

    // MARK: Drawing while zoomed in

    private func sharp(_ renderer: SurfaceRenderer, _ art: CanvasArt) async -> SurfaceImage? {
        await withCheckedContinuation { continuation in
            renderer.renderSharp(rect: CGRect(origin: .zero, size: art.size), pointsPerPixel: 0.5, displayScale: 3) { continuation.resume(returning: $0) }
        }
    }

    /// Forty regions that dry at the same moment must not cost forty copies of the bitmap.
    func testManyRegionsShareOnePicture() async throws {
        let art = CanvasArt(try XCTUnwrap(BuiltInPictures.first).loadCanvas().canvas)
        var look = SurfacePainter.Look()
        look.showsTexture = false
        let renderer = SurfaceRenderer(art: art, painted: [Bool](repeating: false, count: art.canvas.regionCount), look: look)
        let start = await sharp(renderer, art)
        XCTAssertNotNil(start)
        let regions = Array(0 ..< 40)
        var pictures = [SurfaceImage]()
        let done = expectation(description: "all regions")
        done.expectedFulfillmentCount = regions.count
        for region in regions {
            renderer.add([region]) { picture in
                if let picture { pictures.append(picture) }
                done.fulfill()
            }
        }
        await fulfillment(of: [done], timeout: 60)
        XCTAssertEqual(pictures.count, regions.count)
        XCTAssertLessThanOrEqual(Set(pictures.map { ObjectIdentifier($0.image) }).count, 3)
        let last = try XCTUnwrap(pictures.last?.image)
        for region in regions {
            let spot = art.anchor(of: region), paint = art.canvas.palette[Int(art.canvas.regionColors[region])]
            let found = try color(last, Double(spot.x / art.size.width), Double(spot.y / art.size.height))
            XCTAssertEqual(found[0], Int(paint.red), accuracy: 3)
            XCTAssertEqual(found[1], Int(paint.green), accuracy: 3)
            XCTAssertEqual(found[2], Int(paint.blue), accuracy: 3)
        }
    }

    /// Undo right after a stroke: the paint that still waits must not come back on top of it.
    func testUndoWinsOverWaitingPaint() async throws {
        let art = CanvasArt(try XCTUnwrap(BuiltInPictures.first).loadCanvas().canvas)
        var look = SurfacePainter.Look()
        look.showsTexture = false
        look.showsNumbers = false
        let renderer = SurfaceRenderer(art: art, painted: [Bool](repeating: false, count: art.canvas.regionCount), look: look)
        _ = await sharp(renderer, art)
        let region = 1
        renderer.add([0]) { _ in }
        renderer.add([region]) { _ in }
        let picture: SurfaceImage? = await withCheckedContinuation { continuation in
            renderer.remove([region]) { continuation.resume(returning: $0) }
        }
        let spot = art.anchor(of: region)
        let found = try color(try XCTUnwrap(picture).image, Double(spot.x / art.size.width), Double(spot.y / art.size.height))
        XCTAssertEqual(found[0], 246, accuracy: 3)
        XCTAssertEqual(found[2], 234, accuracy: 3)
    }

    /// The glow is drawn in every frame, so close up it may only hold what is near the screen, and all of it when zoomed out again.
    func testGlowStaysNearTheScreen() async throws {
        let art = CanvasArt(try XCTUnwrap(BuiltInPictures.first).loadCanvas().canvas)
        let view = EaselCanvasView(art: art, painted: [Bool](repeating: false, count: art.canvas.regionCount), look: SurfacePainter.Look())
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 390, height: 700))
        view.frame = window.bounds
        window.addSubview(view)
        window.isHidden = false
        view.layoutIfNeeded()
        let all = Array(0 ..< art.canvas.regionCount)
        view.setPulse(regions: all, color: art.colors[0], pattern: nil, reduceMotion: true)
        XCTAssertEqual(view.glowing.count, all.count)
        let small = try XCTUnwrap(all.min { art.canvas.areas[$0] < art.canvas.areas[$1] })
        view.reveal(small, animated: false)
        for _ in 0 ..< 100 where view.glowing.count == all.count { try await Task.sleep(for: .milliseconds(100)) }
        XCTAssertLessThan(view.glowing.count, all.count / 2)
        XCTAssertTrue(view.glowing.contains(small))
        view.zoomToFit(animated: false)
        XCTAssertEqual(view.glowing.count, all.count)
    }

    /// Processor time of this process in seconds, all threads.
    private func processorTime() -> Double {
        var usage = rusage()
        getrusage(RUSAGE_SELF, &usage)
        return Double(usage.ru_utime.tv_sec + usage.ru_stime.tv_sec) + Double(usage.ru_utime.tv_usec + usage.ru_stime.tv_usec) / 1_000_000
    }

    /// Nothing moves but the glow, which the system animates. The app itself must not draw or lay out anything.
    func testZoomedEaselRestsWhenNobodyPaints() async throws {
        let art = CanvasArt(try XCTUnwrap(BuiltInPictures.first).loadCanvas().canvas)
        let view = EaselCanvasView(art: art, painted: [Bool](repeating: false, count: art.canvas.regionCount), look: SurfacePainter.Look())
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 390, height: 700))
        try await Task.sleep(for: .seconds(5))
        let idle = processorTime()
        try await Task.sleep(for: .seconds(5))
        let without = processorTime() - idle
        view.frame = window.bounds
        window.addSubview(view)
        window.isHidden = false
        view.layoutIfNeeded()
        view.setPulse(regions: Array(0 ..< art.canvas.regionCount), color: art.colors[0], pattern: nil, reduceMotion: false)
        view.reveal(0, animated: false)
        view.showHint(for: 0, reduceMotion: false)
        try await Task.sleep(for: .seconds(12))
        let start = processorTime()
        try await Task.sleep(for: .seconds(5))
        let with = processorTime() - start
        print("Processor time in 5 s: \(without) without the easel, \(with) with it")
        XCTAssertLessThan(with - without, 0.5)
    }
}
