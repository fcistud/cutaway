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

    /// First launch → a T. rex in the room → film it → change it → it's kept.
    func testFromFirstLaunchToAVideo() {
        app.launchArguments += ["-first-launch"]
        app.launch()
        XCTAssertTrue(app.buttons["onboarding.play"].waitForExistence(timeout: 30))
        see("flow-1-welcome")
        tap("onboarding.play")
        tap("camera.record", 30)
        see("flow-2-filming")
        // stop, unless the example clip has already come to its end
        let stop = app.buttons["camera.record"]
        if !app.buttons["studio.share"].exists, stop.exists, stop.isHittable { stop.tap() }
        XCTAssertTrue(app.buttons["studio.share"].waitForExistence(timeout: 40), "the video opens as soon as it's filmed")
        see("flow-3-studio")
        tap("studio.edit")
        XCTAssertTrue(app.descendants(matching: .any)["studio.add"].waitForExistence(timeout: 12))
        see("flow-4-edit")
        tap("studio.edit")
        tap("studio.close")
        // back at the camera, with the video at hand; closing that shows it with the others
        XCTAssertTrue(app.buttons["camera.last"].waitForExistence(timeout: 20))
        see("flow-5-camera-again")
        tap("camera.close")
        XCTAssertTrue(app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH 'video.'")).firstMatch.waitForExistence(timeout: 20), "and it's kept in Videos")
        see("flow-6-videos")
    }

    /// Every way of using the camera, without leaving it.
    func testTheCamerasModes() {
        app.launch()
        tap("tab.camera", 30)
        tap("tray.shiba", 30)
        see("camera-things")
        // on the floor
        let picture = app.descendants(matching: .any).matching(identifier: "camera.picture").firstMatch
        picture.coordinate(withNormalizedOffset: CGVector(dx: 0.35, dy: 0.62)).tap()
        see("camera-walk")
        tap("mode.scenes")
        tap("scene.dance")
        sleep(2)
        see("camera-scene")
        tap("camera.clear")
        tap("mode.fit")
        tap("fit.sofas")
        sleep(1)
        see("camera-fit")
        let strip = app.descendants(matching: .any).matching(identifier: "fit.sizes").firstMatch
        if strip.waitForExistence(timeout: 5) { strip.swipeLeft(velocity: .slow) }
        sleep(1)
        see("camera-fit-swiped")
        tap("camera.photo")
        XCTAssertTrue(app.buttons["photo.share"].waitForExistence(timeout: 20))
        see("camera-photo")
        tap("photo.done")
        tap("camera.close")
        XCTAssertTrue(app.buttons["tab.home"].waitForExistence(timeout: 20))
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

    /// Sizes are typed on a number pad, which has no Return key.
    func testTypingASize() {
        app.launch()
        tap("tab.rooms", 30)
        let example = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Look around the example flat'")).firstMatch
        XCTAssertTrue(example.waitForExistence(timeout: 12))
        example.tap()
        tap("room.fit")
        let width = app.textFields["own.width"], depth = app.textFields["own.depth"]
        XCTAssertTrue(app.descendants(matching: .any)["fit.category.beds"].waitForExistence(timeout: 12))
        for _ in 0..<10 where !(width.exists && width.isHittable) { app.swipeUp() }
        width.tap()
        width.typeText("61")
        depth.tap()
        depth.typeText("43.5")
        XCTAssertTrue(app.buttons["keyboard.done"].waitForExistence(timeout: 5))
        see("own-size-typed")
        app.buttons["keyboard.done"].tap()
        tap("own.add")
        XCTAssertTrue(app.descendants(matching: .any)["fit.verdict"].waitForExistence(timeout: 20), "it's in the room, with a verdict")
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS '61 ×'")).firstMatch.waitForExistence(timeout: 5), "at the size that was typed")
        see("own-size-in-the-room")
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
        XCTAssertTrue(found.isEmpty, found.joined(separator: "\n"))

        // the camera too, with something in it and something picked
        tap("tab.camera")
        XCTAssertTrue(app.buttons["camera.record"].waitForExistence(timeout: 40))
        sleep(3)
        try app.performAccessibilityAudit(for: [.sufficientElementDescription, .hitRegion, .trait]) { issue in
            found.append("camera: \(issue.compactDescription) \(issue.element?.identifier ?? "") \(issue.element?.label ?? "")")
            return true
        }
        for f in found { print("ACCESSIBILITY", f) }
        XCTAssertLessThan(found.count, 6, found.joined(separator: "\n"))
    }
}
