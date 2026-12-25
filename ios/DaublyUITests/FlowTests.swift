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
        let refuse: XCUIElement = XCUIApplication(bundleIdentifier: "com.apple.springboard").buttons.matching(NSPredicate(format: "label BEGINSWITH 'Don'")).firstMatch
        let isAsked: Bool = refuse.waitForExistence(timeout: 180)
        keepPicture("timelapse_permission_question")
        XCTAssertTrue(isAsked)
        refuse.tap()
        XCTAssertTrue(app.staticTexts["Allow Daubly to add photos in the Settings app."].waitForExistence(timeout: 120))
        keepPicture("timelapse_without_permission")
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
