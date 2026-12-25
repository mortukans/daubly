import XCTest

/// Walks the main paths with demo data and without ads.
final class FlowTests: XCTestCase {
    override func setUp() { continueAfterFailure = false }

    @MainActor
    private func launch(_ arguments: [String]) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-noAds"] + arguments
        app.launch()
        return app
    }

    @MainActor
    private func keepPicture(_ name: String) {
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    @MainActor
    func testOnboardingPaintsThreeAreas() {
        let app = launch(["-forceFree", "-settings.onboarded", "NO"])
        let start: XCUIElement = app.buttons["tryIt"]
        XCTAssertTrue(start.waitForExistence(timeout: 20))
        let ready = XCTNSPredicateExpectation(predicate: NSPredicate(format: "isEnabled == true"), object: start)
        XCTAssertEqual(XCTWaiter().wait(for: [ready], timeout: 20), .completed)
        start.tap()
        // Strokes across the whole picture hit the glowing areas wherever they are.
        let canvas: XCUIElement = app.descendants(matching: .any)["onboardingCanvas"].firstMatch
        XCTAssertTrue(canvas.waitForExistence(timeout: 5))
        let look: XCUIElement = app.buttons["lookAround"]
        for step in 1 ... 9 where !look.exists {
            let y: CGFloat = CGFloat(step) / 10
            canvas.coordinate(withNormalizedOffset: CGVector(dx: 0.1, dy: y)).press(forDuration: 0.12, thenDragTo: canvas.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: y)))
        }
        XCTAssertTrue(look.waitForExistence(timeout: 10))
        Thread.sleep(forTimeInterval: 5)
        keepPicture("onboarding_after_painting")
        look.tap()
        XCTAssertTrue(app.buttons["newFromPhoto"].waitForExistence(timeout: 5))
    }

    @MainActor
    func testPaintingAndComingBack() {
        let app = launch(["-demoData", "-skipOnboarding", "-forceFree"])
        let card: XCUIElement = app.descendants(matching: .any)["painting"].firstMatch
        XCTAssertTrue(card.waitForExistence(timeout: 60))
        card.tap()
        let tips: XCUIElement = app.buttons["closeTips"]
        if tips.waitForExistence(timeout: 8) { tips.tap() }
        let canvas: XCUIElement = app.descendants(matching: .any)["canvas"].firstMatch
        XCTAssertTrue(canvas.waitForExistence(timeout: 10))
        let pot: XCUIElement = app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH 'pot_' AND isSelected == true")).firstMatch
        XCTAssertTrue(pot.waitForExistence(timeout: 5))
        let before: String = pot.value as? String ?? ""
        for step in 2 ... 8 {
            let y: CGFloat = 0.12 + CGFloat(step) * 0.06
            canvas.coordinate(withNormalizedOffset: CGVector(dx: 0.08, dy: y)).press(forDuration: 0.12, thenDragTo: canvas.coordinate(withNormalizedOffset: CGVector(dx: 0.92, dy: y)))
        }
        XCTAssertNotEqual(pot.value as? String ?? "", before, "dragging over the canvas should have painted something")
        keepPicture("easel_after_painting")
        app.buttons["back"].tap()
        XCTAssertTrue(app.buttons["newFromPhoto"].waitForExistence(timeout: 10))
    }

    @MainActor
    func testHintsRunOutAndOfferAWay() {
        let app = launch(["-demoData", "-skipOnboarding", "-forceFree", "-AppleLanguages", "(en)", "-screen", "easel"])
        let hint: XCUIElement = app.buttons["hint"]
        XCTAssertTrue(hint.waitForExistence(timeout: 60))
        // The demo picture has its first numbers finished, so begin at the chosen one. Every hint asks for the next number:
        // asking twice for the same area is free.
        let chosen: XCUIElement = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'pot_' AND isSelected == true")).firstMatch
        XCTAssertTrue(chosen.waitForExistence(timeout: 20))
        let first: Int = Int(chosen.identifier.dropFirst(4)) ?? 0
        XCTAssertGreaterThan(first, 0)
        for used in 0 ..< 3 {
            XCTAssertEqual(hint.value as? String, "\(3 - used) left")
            hint.tap()
            XCTAssertEqual(hint.value as? String, "\(2 - used) left")
            XCTAssertFalse(app.buttons["Close"].exists, "nothing is offered while there are hints")
            let next: XCUIElement = app.buttons["pot_\(first + used + 1)"]
            next.tap()
            XCTAssertTrue(next.isSelected)
        }
        hint.tap()
        XCTAssertTrue(app.buttons["Close"].waitForExistence(timeout: 20))
        XCTAssertTrue(app.staticTexts["No hints left"].firstMatch.exists)
        keepPicture("hints_used_up")
    }

    /// A real painting in the real database, and the app killed without a warning.
    @MainActor
    func testPaintIsStillThereAfterKillingTheApp() {
        let arguments = ["-skipOnboarding", "-forceFree", "-AppleLanguages", "(en)"]
        var app = launch(arguments)
        let picture: XCUIElement = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'picture_'")).firstMatch
        XCTAssertTrue(picture.waitForExistence(timeout: 60))
        picture.tap()
        let start: XCUIElement = app.buttons["startPainting"]
        XCTAssertTrue(start.waitForExistence(timeout: 20))
        start.tap()
        let tips: XCUIElement = app.buttons["closeTips"]
        if tips.waitForExistence(timeout: 15) { tips.tap() }
        let canvas: XCUIElement = app.descendants(matching: .any)["canvas"].firstMatch
        XCTAssertTrue(canvas.waitForExistence(timeout: 20))
        for y in [0.25, 0.35, 0.45, 0.55] {
            canvas.coordinate(withNormalizedOffset: CGVector(dx: 0.08, dy: y)).press(forDuration: 0.12, thenDragTo: canvas.coordinate(withNormalizedOffset: CGVector(dx: 0.92, dy: y)))
        }
        // The last strokes are written three seconds later at the latest.
        Thread.sleep(forTimeInterval: 5)
        let selected = NSPredicate(format: "identifier BEGINSWITH 'pot_' AND isSelected == true")
        let pot: XCUIElement = app.descendants(matching: .any).matching(selected).firstMatch
        let name: String = pot.identifier, left: String = pot.value as? String ?? "", percent: String = app.staticTexts["percent"].label
        XCTAssertNotEqual(percent, "0%")
        app.terminate()
        app = launch(arguments)
        let card: XCUIElement = app.descendants(matching: .any)["painting"].firstMatch
        XCTAssertTrue(card.waitForExistence(timeout: 60))
        card.tap()
        let again: XCUIElement = app.descendants(matching: .any).matching(selected).firstMatch
        XCTAssertTrue(again.waitForExistence(timeout: 30))
        keepPicture("easel_after_kill")
        XCTAssertEqual(again.identifier, name)
        XCTAssertEqual(again.value as? String ?? "", left)
        XCTAssertEqual(app.staticTexts["percent"].label, percent)
    }

    /// iOS stops the encoder of an app in the background. The film has to be there anyway, and a refused photo permission needs an explanation.
    /// The test script has switched the permission off before (simctl privacy revoke photos-add): the simulator does not reliably show Apple's question.
    @MainActor
    func testTimeLapseAfterLeavingTheAppAndWithoutPhotoPermission() {
        let app = launch(["-demoData", "-skipOnboarding", "-forceFree", "-AppleLanguages", "(en)", "-screen", "finished"])
        let film: XCUIElement = app.buttons["timelapse"]
        XCTAssertTrue(film.waitForExistence(timeout: 60))
        let ready = XCTNSPredicateExpectation(predicate: NSPredicate(format: "isEnabled == true"), object: film)
        XCTAssertEqual(XCTWaiter().wait(for: [ready], timeout: 30), .completed)
        film.tap()
        Thread.sleep(forTimeInterval: 2)
        XCUIDevice.shared.press(.home)
        Thread.sleep(forTimeInterval: 8)
        app.activate()
        let save: XCUIElement = app.buttons["Save to Photos"]
        XCTAssertTrue(save.waitForExistence(timeout: 300))
        save.tap()
        XCTAssertTrue(app.staticTexts["Allow Daubly to add photos in the Settings app."].waitForExistence(timeout: 120))
        keepPicture("timelapse_without_permission")
    }

    /// Red, green and blue of 16 x 28 points of the film, taken from the screen.
    @MainActor
    private func filmPixels(_ film: XCUIElement) -> [UInt8] {
        let screen: UIImage = XCUIScreen.main.screenshot().image
        guard let image = screen.cgImage else { return [] }
        let scale = CGFloat(image.width) / XCUIApplication().frame.width
        let box: CGRect = film.frame.insetBy(dx: film.frame.width * 0.15, dy: film.frame.height * 0.2)
        guard let part = image.cropping(to: CGRect(x: box.minX * scale, y: box.minY * scale, width: box.width * scale, height: box.height * scale)) else { return [] }
        var bytes = [UInt8](repeating: 0, count: 16 * 28 * 4)
        let context = CGContext(data: &bytes, width: 16, height: 28, bitsPerComponent: 8, bytesPerRow: 64, space: CGColorSpaceCreateDeviceRGB(),
                                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        context?.draw(part, in: CGRect(x: 0, y: 0, width: 16, height: 28))
        return bytes
    }

    /// Seconds until the picture in the film changes, nil when it stands still. White never changes either.
    /// The film stands still for less than three of its ten seconds.
    @MainActor
    private func secondsUntilFilmMoves(_ film: XCUIElement, limit: TimeInterval) -> TimeInterval? {
        let begin = Date()
        var before: [UInt8] = filmPixels(film)
        while Date().timeIntervalSince(begin) < limit {
            Thread.sleep(forTimeInterval: 1)
            let now: [UInt8] = filmPixels(film)
            let changed: Int = zip(before, now).filter { abs(Int($0) - Int($1)) > 24 }.count
            if changed > 12 { return Date().timeIntervalSince(begin) }
            before = now
        }
        return nil
    }

    @MainActor
    private func makeFilm(leaving: Bool) -> (app: XCUIApplication, film: XCUIElement) {
        let app = launch(["-demoData", "-skipOnboarding", "-forceFree", "-AppleLanguages", "(en)", "-screen", "finished"])
        let make: XCUIElement = app.buttons["timelapse"]
        XCTAssertTrue(make.waitForExistence(timeout: 60))
        let ready = XCTNSPredicateExpectation(predicate: NSPredicate(format: "isEnabled == true"), object: make)
        XCTAssertEqual(XCTWaiter().wait(for: [ready], timeout: 30), .completed)
        make.tap()
        if leaving {
            Thread.sleep(forTimeInterval: 2)
            XCUIDevice.shared.press(.home)
            Thread.sleep(forTimeInterval: 8)
            app.activate()
        }
        let film: XCUIElement = app.buttons["Pause"]
        XCTAssertTrue(film.waitForExistence(timeout: 300))
        return (app, film)
    }

    /// For comparison: nobody leaves.
    @MainActor
    func testFilmPreviewPlays() {
        let (_, film) = makeFilm(leaving: false)
        let seconds = secondsUntilFilmMoves(film, limit: 90)
        print("FILM without leaving moves after \(seconds.map { "\($0)" } ?? "never")")
        keepPicture("film_preview")
        XCTAssertNotNil(seconds)
    }

    @MainActor
    func testFilmPreviewPlaysAfterLeavingDuringTheExport() {
        let (_, film) = makeFilm(leaving: true)
        let seconds = secondsUntilFilmMoves(film, limit: 90)
        print("FILM left during export moves after \(seconds.map { "\($0)" } ?? "never")")
        keepPicture("film_preview_left_during_export")
        XCTAssertNotNil(seconds)
    }

    /// iOS pauses a film when its app goes to the background.
    @MainActor
    func testFilmPreviewPlaysOnAfterLeavingWhileItPlays() {
        let (app, film) = makeFilm(leaving: false)
        XCTAssertNotNil(secondsUntilFilmMoves(film, limit: 90))
        XCUIDevice.shared.press(.home)
        Thread.sleep(forTimeInterval: 6)
        app.activate()
        XCTAssertTrue(film.waitForExistence(timeout: 30))
        Thread.sleep(forTimeInterval: 2)
        let seconds = secondsUntilFilmMoves(film, limit: 40)
        print("FILM left while playing moves after \(seconds.map { "\($0)" } ?? "never")")
        keepPicture("film_preview_left_while_playing")
        XCTAssertNotNil(seconds)
    }

    @MainActor
    func testStudioMakesACanvas() {
        let app = launch(["-demoData", "-skipOnboarding", "-forcePro", "-screen", "studio"])
        let start: XCUIElement = app.buttons["startPainting"]
        XCTAssertTrue(start.waitForExistence(timeout: 60))
        // Debug builds convert slowly.
        let ready = XCTNSPredicateExpectation(predicate: NSPredicate(format: "isEnabled == true"), object: start)
        XCTAssertEqual(XCTWaiter().wait(for: [ready], timeout: 120), .completed)
    }

    @MainActor
    func testPrintKitNeedsProOrAnAd() {
        let app = launch(["-demoData", "-skipOnboarding", "-forceFree", "-screen", "printKit"])
        let make: XCUIElement = app.buttons["makePDF"]
        XCTAssertTrue(make.waitForExistence(timeout: 60))
        let ready = XCTNSPredicateExpectation(predicate: NSPredicate(format: "isEnabled == true"), object: make)
        XCTAssertEqual(XCTWaiter().wait(for: [ready], timeout: 20), .completed)
        make.tap()
        XCTAssertTrue(app.buttons["Close"].waitForExistence(timeout: 5))
    }

    @MainActor
    func testPrintKitOpensFromTheEasel() {
        let app = launch(["-demoData", "-skipOnboarding", "-forceFree"])
        let card: XCUIElement = app.descendants(matching: .any)["painting"].firstMatch
        XCTAssertTrue(card.waitForExistence(timeout: 60))
        card.tap()
        let tips: XCUIElement = app.buttons["closeTips"]
        if tips.waitForExistence(timeout: 8) { tips.tap() }
        let kit: XCUIElement = app.buttons["printKit"].firstMatch
        XCTAssertTrue(kit.waitForExistence(timeout: 10))
        kit.tap()
        XCTAssertTrue(app.buttons["makePDF"].waitForExistence(timeout: 10))
        app.buttons["back"].firstMatch.tap()
        XCTAssertTrue(app.descendants(matching: .any)["canvas"].firstMatch.waitForExistence(timeout: 10))
    }

    @MainActor
    func testPaywallClosesAtOnce() {
        let app = launch(["-demoData", "-skipOnboarding", "-forceFree"])
        XCTAssertTrue(app.buttons["newFromPhoto"].waitForExistence(timeout: 60))
        app.buttons["Settings"].tap()
        app.buttons["proCard"].tap()
        let close: XCUIElement = app.buttons["closePaywall"]
        XCTAssertTrue(close.waitForExistence(timeout: 5))
        close.tap()
        XCTAssertTrue(app.buttons["proCard"].waitForExistence(timeout: 5))
    }
}
