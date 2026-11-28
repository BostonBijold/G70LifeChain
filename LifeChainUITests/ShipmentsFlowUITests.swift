import XCTest

/// Drives the Shipments flow against the in-memory mock server: the three status sections with locations,
/// refusing to receive an ordered box, shipping it (and refusing a second ship), then receiving it.
/// Run with the simulator's location set (e.g. Kano) and location access granted, so the receive picks up a city.
@MainActor
final class ShipmentsFlowUITests: XCTestCase {
    private var app: XCUIApplication!

    override func setUp() async throws {
        continueAfterFailure = false
        app = XCUIApplication()
        app.launchArguments = ["-uiTestReset"]
        app.launch()
    }

    func testStatusesLocationsAndReceive() {
        app.buttons["Sign in"].tap()
        XCTAssertTrue(app.staticTexts["Ordered"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["In transit"].exists)
        XCTAssertTrue(app.staticTexts["At supplier: Lagos, Nigeria"].exists, "ordered box shows where it is")
        XCTAssertTrue(app.staticTexts["Last seen: Abuja, Nigeria"].exists, "in-transit box shows last location")
        snapshot("s1-shipments")

        // Box E is still ordered, so it can't be received yet.
        app.buttons["Receive box"].tap()
        app.buttons["Scan box"].tap()
        enterTag("04a1b2c3d4e505")
        XCTAssertTrue(app.staticTexts["Box has not shipped"].waitForExistence(timeout: 8))
        snapshot("s2-ordered-refused")
        goBack()

        // Ship Box E: ordered → in transit.
        app.buttons["Ship box"].tap()
        app.buttons["Scan box"].tap()
        enterTag("04a1b2c3d4e505")
        XCTAssertTrue(app.staticTexts["Box E shipped"].waitForExistence(timeout: 10))
        snapshot("s3-shipped")
        // Shipping it again is refused.
        app.buttons["Scan box"].tap()
        enterTag("04a1b2c3d4e505")
        XCTAssertTrue(app.staticTexts["Box already shipped"].waitForExistence(timeout: 8))
        goBack()
        XCTAssertTrue(app.staticTexts["No open orders"].waitForExistence(timeout: 5), "Box E left the Ordered section")
        snapshot("s4-after-ship")

        // Receive Box E: in transit → received.
        app.buttons["Receive box"].tap()
        app.buttons["Scan box"].tap()
        enterTag("04a1b2c3d4e505")
        XCTAssertTrue(app.staticTexts["Box E received"].waitForExistence(timeout: 10))
        snapshot("s5-received")
        goBack()
        XCTAssertTrue(app.staticTexts["Received"].waitForExistence(timeout: 5))
        snapshot("s6-shipments-after")
    }

    private func goBack() {
        app.navigationBars.buttons.firstMatch.tap()
    }

    private func enterTag(_ uid: String) {
        let field = app.textFields["Tag UID (hex)"]
        XCTAssertTrue(field.waitForExistence(timeout: 5), "manual tag entry is shown")
        field.tap()
        field.typeText(uid)
        app.buttons["Use"].tap()
    }

    private func snapshot(_ name: String) {
        let shot = XCUIScreen.main.screenshot()
        let attachment = XCTAttachment(screenshot: shot)
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
        if let dir = ProcessInfo.processInfo.environment["UITEST_SCREENSHOT_DIR"] {
            try? shot.pngRepresentation.write(to: URL(fileURLWithPath: dir).appending(path: "\(name).png"))
        }
    }
}
