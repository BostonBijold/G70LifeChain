import XCTest
@testable import LifeChain

/// End-to-end check of the app's real HTTP client against a deployed G70 LifeChain API.
///
/// Skipped unless `LIFECYCLE_LIVE_URL` is set (e.g. `https://<preview>.vercel.app/api/lifechain`).
/// Needs a **freshly seeded** server (`npm run seed:lifechain -- --reset`): it ships and receives Box E
/// and administers vials, so a second run against the same data fails at the ship step.
///
///     TEST_RUNNER_LIFECYCLE_LIVE_URL=https://…/api/lifechain xcodebuild test … -only-testing:LifeChainTests/LiveAPITests
final class LiveAPITests: XCTestCase {
    private var api: HTTPLifeChainAPI!
    private var token = ""

    override func setUp() async throws {
        guard let raw = ProcessInfo.processInfo.environment["LIFECYCLE_LIVE_URL"], let url = URL(string: raw) else {
            throw XCTSkip("Set LIFECYCLE_LIVE_URL to run against a live server.")
        }
        api = HTTPLifeChainAPI(baseURL: url)
        token = try await api.login(LoginRequest(email: "nurse@demo.test", password: "demo1234")).token
    }

    private func scan(_ uid: String, id: String = UUID().uuidString, city: String) -> BoxScanRequest {
        BoxScanRequest(clientEventId: id, clientAt: Date(), boxUid: uid, gps: GPSPoint(lat: 6.52, lng: 3.38, accuracyM: 10),
                       place: Place(city: city, country: "Nigeria", lat: 6.52, lng: 3.38))
    }

    private func expect(_ code: RejectionCode, _ body: () async throws -> some Any, line: UInt = #line) async {
        do {
            _ = try await body()
            XCTFail("Expected \(code.rawValue)", line: line)
        } catch let error as APIError {
            XCTAssertEqual(error.rejectionCode, code, "\(error)", line: line)
        } catch {
            XCTFail("Unexpected \(error)", line: line)
        }
    }

    func testDemoFlowThroughRealClient() async throws {
        // Auth
        await expect(.invalidCredentials) { try await self.api.login(LoginRequest(email: "nurse@demo.test", password: "wrong")) }
        await expect(.unauthorized) { try await self.api.inventory(token: "not-a-token") }

        // Shipments: inventory decodes with all three statuses and locations.
        let boxes = try await api.inventory(token: token).boxes
        XCTAssertEqual(Set(boxes.map(\.status)), [.ordered, .inTransit, .received])
        XCTAssertEqual(boxes.first { $0.tagUid == "04a1b2c3d4e505" }?.status, .ordered)

        // Ship Box E (with a retry), refuse a second ship, receive it.
        await expect(.boxNotInTransit) { try await self.api.receiveBox(self.scan("04a1b2c3d4e505", city: "Kano"), token: self.token) }
        let shipReq = scan("04a1b2c3d4e505", city: "Lagos")
        let shipped = try await api.shipBox(shipReq, token: token)
        XCTAssertEqual(shipped.box.status, .inTransit)
        XCTAssertEqual(shipped.box.lastLocation?.displayName, "Lagos, Nigeria")
        let replay = try await api.shipBox(shipReq, token: token)
        XCTAssertTrue(replay.replayed)
        XCTAssertEqual(replay.event.id, shipped.event.id)
        await expect(.alreadyShipped) { try await self.api.shipBox(self.scan("04a1b2c3d4e505", city: "Lagos"), token: self.token) }
        let received = try await api.receiveBox(scan("04a1b2c3d4e505", city: "Kano"), token: token)
        XCTAssertEqual(received.box.status, .received)
        XCTAssertEqual(received.box.vialCounts.received, 5)

        // Administration: create a patient (with a retry), administer, refuse reuse and wrong vaccine.
        let create = CreatePatientRequest(clientRequestId: UUID().uuidString, firstName: "Live", lastName: "Check", age: 40, sex: .other)
        let patient = try await api.createPatient(create, token: token).patient
        let again = try await api.createPatient(create, token: token)
        XCTAssertTrue(again.replayed)
        XCTAssertEqual(again.patient.id, patient.id)

        func administer(_ uid: String, _ vaccine: String) -> AdministerRequest {
            AdministerRequest(clientEventId: UUID().uuidString, clientAt: Date(), vialUid: uid, patientId: patient.id,
                              serviceCode: vaccine, gps: nil)
        }
        let given = try await api.administer(administer("04aa0000000501", VaccineCatalog.hivTreatment), token: token)
        XCTAssertEqual(given.vial.status, .administered)
        XCTAssertEqual(given.administration.patientId, patient.id)
        await expect(.alreadyAdministered) { try await self.api.administer(administer("04aa0000000501", VaccineCatalog.hivTreatment), token: self.token) }
        await expect(.wrongProduct) { try await self.api.administer(administer("04aa0000000401", VaccineCatalog.hivTreatment), token: self.token) }

        let detail = try await api.patientDetail(id: patient.id, token: token)
        XCTAssertEqual(detail.administrations.count, 1)
        let summary = try await api.administrationSummary(token: token)
        XCTAssertGreaterThan(summary.vialsAvailable, 0)
        let patients = try await api.patients(token: token).patients
        XCTAssertTrue(patients.contains { $0.id == patient.id })

        // Shared log decodes, newest first.
        let events = try await api.recentEvents(limit: 50, token: token).events
        XCTAssertEqual(events.first?.type, .rejectedScan) // the wrong_product just above
        XCTAssertTrue(events.contains { $0.type == .boxShipped && $0.place?.city == "Lagos" })
    }
}
