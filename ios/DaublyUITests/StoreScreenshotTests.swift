import XCTest

/// Saves one picture per screen, named like the PNG files in design/screens/png. Run with `make screenshots`.
final class StoreScreenshotTests: XCTestCase {
    /// What has to happen between the launch and the picture.
    private enum Step {
        /// Seconds. Pictures are drawn in the background, and a debug build needs its time for a conversion.
        case wait(Double)
        case zoomIn
        case tap(String)
        /// A text that begins like this, or a button with this name.
        case text(String)
        case button(String, Double)
    }

    private struct Shot {
        let file: String
        /// Value for `-screen`, see `DebugScreen`.
        let screen: String
        var arguments: [String] = []
        var steps: [Step] = [.wait(5)]
        var alsoDark = false
    }

    private let shots: [Shot] = [
        Shot(file: "01_onboarding_photo", screen: "onboarding"),
        Shot(file: "02_onboarding_paint", screen: "onboardingPaint"),
        Shot(file: "03_onboarding_choose", screen: "onboardingChoose", steps: [.wait(9)]),
        Shot(file: "04_gallery", screen: "gallery", alsoDark: true),
        Shot(file: "05_gallery_empty", screen: "empty"),
        Shot(file: "06_crop", screen: "crop"),
        Shot(file: "07_studio", screen: "studio", steps: [.wait(25)], alsoDark: true),
        Shot(file: "08_studio_numbers", screen: "studioNumbers", steps: [.wait(25)]),
        Shot(file: "09_studio_working", screen: "studio", steps: [.wait(1)]),
        Shot(file: "10_easel", screen: "easel", alsoDark: true),
        Shot(file: "11_easel_zoom", screen: "easel", steps: [.wait(4), .zoomIn, .wait(3)]),
        Shot(file: "12_easel_number_done", screen: "easelNumberDone", steps: [.text("Number ")]),
        Shot(file: "13_easel_patterns", screen: "easelPatterns", arguments: ["-settings.patterns", "YES"], steps: [.wait(4), .zoomIn, .wait(3)]),
        Shot(file: "14_brushes", screen: "easel", steps: [.wait(4), .tap("Brushes"), .wait(3)]),
        Shot(file: "15_finished", screen: "finished"),
        Shot(file: "16_timelapse", screen: "finished", steps: [.wait(4), .tap("timelapse"), .button("Pause", 180), .wait(4)]),
        Shot(file: "17_print_kit", screen: "printKit"),
        Shot(file: "18_paywall", screen: "paywall"),
        Shot(file: "19_settings", screen: "settings"),
        Shot(file: "20_limit_reached", screen: "limit"),
        Shot(file: "21_error_photo", screen: "error"),
        Shot(file: "22_pictures", screen: "pictures"),
        Shot(file: "23_picture_preview", screen: "preview")
    ]

    @MainActor
    func testLightScreens() { capture(shots, dark: false) }

    @MainActor
    func testDarkScreens() { capture(shots.filter(\.alsoDark), dark: true) }

    @MainActor
    private func capture(_ list: [Shot], dark: Bool) {
        XCUIDevice.shared.appearance = dark ? .dark : .light
        for shot in list {
            let app = XCUIApplication()
            // English, because some steps look for a text.
            app.launchArguments = ["-demoData", "-skipOnboarding", "-noAds", "-forceFree", "-AppleLanguages", "(en)", "-screen", shot.screen] + shot.arguments
            app.launch()
            let preparing: XCUIElement = app.activityIndicators["preparing"]
            if preparing.waitForExistence(timeout: 1) {
                let isGone = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == false"), object: preparing)
                XCTAssertEqual(XCTWaiter().wait(for: [isGone], timeout: 90), .completed)
            }
            for step in shot.steps { run(step, in: app, name: shot.file) }
            let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
            attachment.name = dark ? shot.file + "_dark" : shot.file
            attachment.lifetime = .keepAlways
            add(attachment)
            app.terminate()
        }
        XCUIDevice.shared.appearance = .light
    }

    @MainActor
    private func run(_ step: Step, in app: XCUIApplication, name: String) {
        switch step {
        case .wait(let seconds):
            Thread.sleep(forTimeInterval: seconds)
        case .zoomIn:
            let canvas: XCUIElement = app.descendants(matching: .any)["canvas"].firstMatch
            XCTAssertTrue(canvas.waitForExistence(timeout: 20), name)
            canvas.pinch(withScale: 2.6, velocity: 2)
        case .tap(let button):
            let target: XCUIElement = app.buttons[button].firstMatch
            XCTAssertTrue(target.waitForExistence(timeout: 20), name)
            target.tap()
        case .text(let beginning):
            let found: XCUIElement = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@", beginning)).firstMatch
            XCTAssertTrue(found.waitForExistence(timeout: 30), name)
        case .button(let label, let timeout):
            XCTAssertTrue(app.buttons[label].firstMatch.waitForExistence(timeout: timeout), name)
        }
    }
}
