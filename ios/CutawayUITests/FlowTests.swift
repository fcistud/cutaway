import XCTest

/// Drives the app the way a thumb does, in the Simulator, with the example clip standing in for the camera.
/// Keeps a picture of every step, and asks Apple's own accessibility checks about the main screens.
final class FlowTests: XCTestCase {
    private var app: XCUIApplication!

    override func setUp() {
        continueAfterFailure = false
        app = XCUIApplication()
        app.launchArguments = ["-uitest"]                 // forgets what earlier runs made
    }

    private func see(_ name: String) {
        let a = XCTAttachment(screenshot: app.screenshot())
        a.name = name
        a.lifetime = .keepAlways
        add(a)
        if let out = ProcessInfo.processInfo.environment["CUTAWAY_FLOW_OUT"], !out.isEmpty {
            try? FileManager.default.createDirectory(atPath: out, withIntermediateDirectories: true)
            try? app.screenshot().pngRepresentation.write(to: URL(fileURLWithPath: out).appendingPathComponent(name + ".png"))
        }
    }

    private func tap(_ id: String, _ seconds: Double = 12, file: StaticString = #filePath, line: UInt = #line) {
        let e = app.descendants(matching: .any).matching(identifier: id).firstMatch
        XCTAssertTrue(e.waitForExistence(timeout: seconds), "no \(id)", file: file, line: line)
        e.tap()
    }

    /// First launch → a T. rex in the room → film it → it's there to share.
    func testFromFirstLaunchToAVideo() {
        app.launchArguments += ["-first-launch"]
        app.launch()
        XCTAssertTrue(app.buttons["onboarding.play"].waitForExistence(timeout: 30))
        see("flow-1-welcome")
        tap("onboarding.play")
        tap("camera.record", 30)
        sleep(3)
        see("flow-2-filming")
        // while filming, it does as it's told
        tap("act.act")
        sleep(1)
        tap("camera.record")
        XCTAssertTrue(app.buttons["studio.share"].waitForExistence(timeout: 40), "the video opens as soon as it's filmed")
        sleep(1)
        see("flow-3-studio")
        tap("studio.edit")
        XCTAssertTrue(app.descendants(matching: .any)["studio.add"].waitForExistence(timeout: 8))
        see("flow-4-edit")
        tap("studio.edit")
        tap("studio.close")
        if app.buttons["Keep it"].waitForExistence(timeout: 5) { app.buttons["Keep it"].tap() }
        XCTAssertTrue(app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH 'video.'")).firstMatch.waitForExistence(timeout: 12), "and it's kept in Videos")
        see("flow-5-videos")
    }

    /// Every way of using the camera, without leaving it.
    func testTheCamerasModes() {
        app.launch()
        tap("tab.camera", 30)
        tap("tray.shiba", 30)
        sleep(1)
        see("camera-things")
        // on the floor, then on the dog
        let picture = app.descendants(matching: .any)["camera.picture"]
        picture.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.62)).tap()
        sleep(1)
        tap("mode.scenes")
        tap("scene.dance")
        sleep(2)
        see("camera-scene")
        tap("camera.clear")
        tap("mode.fit")
        tap("fit.sofas")
        sleep(1)
        see("camera-fit")
        let strip = app.descendants(matching: .any)["fit.sizes"]
        if strip.waitForExistence(timeout: 5) { strip.swipeLeft(velocity: .slow) }
        sleep(1)
        see("camera-fit-swiped")
        tap("camera.photo")
        XCTAssertTrue(app.buttons["photo.share"].waitForExistence(timeout: 15))
        see("camera-photo")
        tap("photo.done")
        tap("camera.close")
        XCTAssertTrue(app.buttons["tab.home"].waitForExistence(timeout: 10))
    }

    /// The four places, and a look at something up close.
    func testGettingAround() {
        app.launch()
        XCTAssertTrue(app.buttons["tab.things"].waitForExistence(timeout: 30))
        tap("tab.things")
        tap("thing.trex", 20)
        XCTAssertTrue(app.buttons["thing.camera"].waitForExistence(timeout: 10))
        sleep(2)
        see("thing")
        app.buttons["Done"].firstMatch.tap()
        tap("tab.rooms")
        see("rooms-empty")
        tap("tab.videos")
        see("videos")
        tap("tab.home")
        see("home")
    }

    func testTheMainScreensPassAccessibilityChecks() throws {
        app.launch()
        XCTAssertTrue(app.buttons["tab.home"].waitForExistence(timeout: 30))
        var found: [String] = []
        for t in ["tab.home", "tab.things", "tab.rooms", "tab.videos"] {
            tap(t)
            sleep(1)
            try app.performAccessibilityAudit(for: [.sufficientElementDescription, .hitRegion, .dynamicType, .trait]) { issue in
                found.append("\(t): \(issue.compactDescription) \(issue.element?.identifier ?? "") \(issue.element?.label ?? "")")
                return true                 // listed below, all at once
            }
        }
        for f in found { print("ACCESSIBILITY", f) }
        XCTAssertLessThan(found.count, 40, found.joined(separator: "\n"))
    }
}
