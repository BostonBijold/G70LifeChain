import XCTest
@testable import LifeChain

/// Shared setup for the rules tests: a fresh in-memory mock server, signed in as the demo nurse,
/// with the clock fixed at 2026-11-27 12:00 UTC.
class MockServerTestCase: XCTestCase {
    let boxA = "04a1b2c3d4e501"
    let boxB = "04a1b2c3d4e502"
    let boxC = "04a1b2c3d4e503"
    let vialA1 = "04aa0000000101"
    let vialB1 = "04aa0000000201"
    let vialBExpired = "04aa0000000204"
    let vialC1 = "04aa0000000301"

    var api: MockLifeChainAPI!
    var token: String!

    override func setUp() async throws {
        api = MockLifeChainAPI(storageURL: nil, now: { JSONCoding.parseDate("2026-11-27T12:00:00.000Z")! })
        token = try await api.login(LoginRequest(email: "nurse@demo.test", password: "demo1234")).token
    }

    let boxOrdered = "04a1b2c3d4e505"

    func ship(_ uid: String, id: String = UUID().uuidString, place: Place? = nil) async throws -> BoxScanResponse {
        try await api.shipBox(BoxScanRequest(clientEventId: id, clientAt: Date(), boxUid: uid,
                                             gps: GPSPoint(lat: 6.52, lng: 3.38, accuracyM: 10), place: place), token: token)
    }

    func receive(_ uid: String, id: String = UUID().uuidString, place: Place? = nil) async throws -> BoxScanResponse {
        try await api.receiveBox(BoxScanRequest(clientEventId: id, clientAt: Date(), boxUid: uid,
                                                   gps: GPSPoint(lat: 6.5, lng: 3.4, accuracyM: 10), place: place), token: token)
    }

    let patientAda = "pat_demo1"
    let polioVial1 = "04aa0000000401"

    func administer(_ uid: String, id: String = UUID().uuidString, patient: String = "pat_demo1",
                    vaccine: String = VaccineCatalog.hivTreatment) async throws -> AdministerResponse {
        try await api.administer(AdministerRequest(clientEventId: id, clientAt: Date(), vialUid: uid, patientId: patient,
                                                   serviceCode: vaccine, gps: nil), token: token)
    }

    func assertRejected(_ code: RejectionCode, file: StaticString = #filePath, line: UInt = #line,
                        _ body: () async throws -> some Any) async {
        do {
            _ = try await body()
            XCTFail("Expected \(code.rawValue)", file: file, line: line)
        } catch let error as APIError {
            XCTAssertEqual(error.rejectionCode, code, "\(error)", file: file, line: line)
            if case .rejected(_, _, let status) = error {
                XCTAssertEqual(status, code.httpStatus, file: file, line: line)
            }
        } catch {
            XCTFail("Unexpected \(error)", file: file, line: line)
        }
    }
}

/// Auth, the shared event log, and mock-only tools.
final class SharedRulesTests: MockServerTestCase {
    func testLoginRejectsWrongPassword() async {
        await assertRejected(.invalidCredentials) { try await self.api.login(LoginRequest(email: "nurse@demo.test", password: "nope")) }
    }

    func testCallsWithoutValidTokenAreUnauthorized() async {
        await assertRejected(.unauthorized) { try await self.api.inventory(token: "garbage") }
        await assertRejected(.unauthorized) { try await self.api.administrationSummary(token: "garbage") }
    }

    func testRejectedScanIsLoggedWithReason() async throws {
        _ = try? await administer(vialB1)
        let events = try await api.recentEvents(limit: 10, token: token).events
        XCTAssertEqual(events.first?.type, .rejectedScan)
        XCTAssertEqual(events.first?.reason, RejectionCode.vialNotReceived.rawValue)
        let vial = await api.snapshot().vials.first { $0.tagUid == vialB1 }
        XCTAssertEqual(vial?.status, .inTransit)
    }

    func testValidationErrorsAreNotLoggedAsScans() async throws {
        _ = try? await administer(vialC1, patient: "")
        let count = await api.snapshot().events.count
        XCTAssertEqual(count, 0)
    }

    func testCreateDemoBoxFromRealTags() async throws {
        let box = try await api.createDemoBox(boxUid: "AABBCC01", vialUids: ["aabbcc02", "aabbcc03"])
        XCTAssertEqual(box.status, .inTransit)
        XCTAssertEqual(box.vialCounts.inTransit, 2)
        _ = try await receive("aabbcc01")
        _ = try await administer("aabbcc02")
    }

    func testCreateDemoBoxRefusesKnownTag() async {
        do {
            _ = try await api.createDemoBox(boxUid: "aabbcc01", vialUids: [vialA1])
            XCTFail("Expected failure")
        } catch {}
    }
}
