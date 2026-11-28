import XCTest

/// Drives the Administer flow end to end against the in-memory mock server:
/// sign in → Administer → New patient → intake → select vaccine → scan (manual entry) → Administered.
@MainActor
final class AdministerFlowUITests: XCTestCase {
    private var app: XCUIApplication!

    override func setUp() async throws {
        continueAfterFailure = false
        app = XCUIApplication()
        app.launchArguments = ["-uiTestReset"]
        app.launch()
    }

    func testNewPatientThenAdminister() {
        app.buttons["Sign in"].tap()
        app.tabBars.buttons["Administer"].tap()
        XCTAssertTrue(app.staticTexts["Ada Okafor"].waitForExistence(timeout: 5), "seeded patients listed")
        snapshot("1-patient-list")

        app.buttons["New patient"].firstMatch.tap()
        let first = app.textFields["First name"]
        XCTAssertTrue(first.waitForExistence(timeout: 3))
        first.tap(); first.typeText("Lina")
        app.textFields["Last name"].tap(); app.textFields["Last name"].typeText("Adams")
        app.textFields["Age"].tap(); app.textFields["Age"].typeText("29")
        app.buttons["Female"].tap()
        snapshot("2-intake-form")
        app.buttons["Save"].tap()

        XCTAssertTrue(app.staticTexts["Lina Adams"].waitForExistence(timeout: 5), "opens the new patient")
        app.buttons["COVID-19 vaccine"].firstMatch.tap()
        snapshot("3-patient-vaccine-selected")

        app.buttons["Scan vial to administer"].tap()
        XCTAssertTrue(demoTag("Box C vial 1").waitForExistence(timeout: 5), "usable vials are listed first")
        snapshot("3b-tag-entry")
        enterTag("04aa0000000301")

        XCTAssertTrue(app.staticTexts["Administered"].waitForExistence(timeout: 8))
        XCTAssertTrue(app.staticTexts["COVID-19 vaccine"].waitForExistence(timeout: 5), "history shows the dose")
        snapshot("4-administered")

        // A second scan of the same vial for the same patient is refused.
        app.buttons["Administer another"].tap()
        app.buttons["Scan vial to administer"].tap()
        enterTag("04aa0000000301")
        XCTAssertTrue(app.staticTexts["Vial already administered"].waitForExistence(timeout: 8))
        snapshot("5-rejected-second-scan")
    }

    /// A row in the manual tag-entry sheet; its accessibility label starts with the demo tag name.
    private func demoTag(_ prefix: String) -> XCUIElement {
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", prefix)).firstMatch
    }

    /// Types a UID into the manual tag-entry sheet (stands in for an NFC tap in the simulator).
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
