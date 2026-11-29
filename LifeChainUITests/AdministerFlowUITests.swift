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

    func testClinicHeaderShowsSignedInUsersClinic() {
        app.buttons["Sign in"].tap()
        let header = app.descendants(matching: .any)["clinicHeader"]
        XCTAssertTrue(header.waitForExistence(timeout: 5), "clinic header shown after sign-in")
        XCTAssertTrue(header.label.contains("Yanawaki Primary Health Center"), header.label)
        snapshot("0-clinic-header")
        app.tabBars.buttons["Administer"].tap()
        XCTAssertTrue(header.exists, "header stays on every tab")
        snapshot("0b-clinic-header-administer")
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
        app.buttons["Done"].firstMatch.tap() // keyboard
        // Optional intake photo (simulated camera in the simulator).
        app.buttons["Take patient photo"].tap()
        app.buttons["Take photo"].tap()
        XCTAssertTrue(app.buttons["Use photo"].waitForExistence(timeout: 5))
        app.buttons["Use photo"].tap()
        XCTAssertTrue(app.buttons["Retake photo"].waitForExistence(timeout: 5), "intake shows the photo")
        snapshot("2-intake-form")
        app.buttons["Save"].tap()

        XCTAssertTrue(app.staticTexts["Lina Adams"].waitForExistence(timeout: 5), "opens the new patient")
        XCTAssertTrue(app.buttons["Retake patient photo"].exists, "intake photo became the patient's reference photo")
        app.buttons["HIV/AIDS treatment"].firstMatch.tap()

        // Scanning is blocked until nurse and patient are verified with the dual photo.
        XCTAssertFalse(app.buttons["Scan vial to administer"].isEnabled, "scan needs verification first")
        snapshot("3-patient-vaccine-selected")
        verify()
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'Verified'")).firstMatch.waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["Scan vial to administer"].isEnabled)
        snapshot("3a-verified")

        app.buttons["Scan vial to administer"].tap()
        XCTAssertTrue(demoTag("Box C vial 1").waitForExistence(timeout: 5), "usable vials are listed first")
        snapshot("3b-tag-entry")
        enterTag("04aa0000000301")

        XCTAssertTrue(app.staticTexts["Administered"].waitForExistence(timeout: 8))
        XCTAssertTrue(app.buttons["Verification photos"].waitForExistence(timeout: 5), "history shows the dose with its photos")
        snapshot("4-administered")

        // The verification was used up: the next dose needs new photos. A second scan of the same vial is refused.
        app.buttons["Administer another"].tap()
        XCTAssertTrue(app.buttons["Verify nurse and patient"].waitForExistence(timeout: 5), "used verification can't be reused")
        XCTAssertFalse(app.buttons["Scan vial to administer"].isEnabled)
        verify()
        app.buttons["Scan vial to administer"].tap()
        enterTag("04aa0000000301")
        XCTAssertTrue(app.staticTexts["Vial already administered"].waitForExistence(timeout: 8))
        snapshot("5-rejected-second-scan")
    }

    /// Verify nurse and patient with the (simulated) dual camera: take, review, use.
    private func verify() {
        app.buttons["Verify nurse and patient"].tap()
        XCTAssertTrue(app.buttons["Take photos"].waitForExistence(timeout: 5), "dual camera opens")
        snapshot("3c-dual-camera")
        app.buttons["Take photos"].tap()
        XCTAssertTrue(app.buttons["Use photos"].waitForExistence(timeout: 5), "review screen")
        app.buttons["Use photos"].tap()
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
