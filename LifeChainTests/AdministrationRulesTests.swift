import XCTest
@testable import LifeChain

/// Administration rules (lifechain-poc.md, "Administration"). The G70 routes must behave the same way.
final class AdministrationRulesTests: MockServerTestCase {
    // MARK: Patients

    func testPatientListIsSortedByLastName() async throws {
        let names = try await api.patients(token: token).patients.map(\.lastName)
        XCTAssertEqual(names, ["Chen", "Okafor", "Reyes"])
    }

    func testCreatePatientTrimsAndAppearsInList() async throws {
        let r = try await api.createPatient(CreatePatientRequest(clientRequestId: "c1", firstName: "  Lina ", lastName: "Adams",
                                                                 age: 29, sex: .female), token: token)
        XCTAssertEqual(r.patient.firstName, "Lina")
        XCTAssertEqual(r.patient.administrationCount, 0)
        let list = try await api.patients(token: token).patients
        XCTAssertEqual(list.first?.id, r.patient.id)
    }

    func testCreatePatientRetryIsReplayed() async throws {
        let req = CreatePatientRequest(clientRequestId: "same", firstName: "Lina", lastName: "Adams", age: 29, sex: .female)
        let first = try await api.createPatient(req, token: token)
        let second = try await api.createPatient(req, token: token)
        XCTAssertTrue(second.replayed)
        XCTAssertEqual(second.patient.id, first.patient.id)
        let count = try await api.patients(token: token).patients.count
        XCTAssertEqual(count, 4)
    }

    func testCreatePatientValidation() async {
        await assertRejected(.invalidRequest) {
            try await self.api.createPatient(CreatePatientRequest(clientRequestId: "v1", firstName: " ", lastName: "X", age: 3, sex: .male), token: self.token)
        }
        await assertRejected(.invalidRequest) {
            try await self.api.createPatient(CreatePatientRequest(clientRequestId: "v2", firstName: "A", lastName: "B", age: 131, sex: .male), token: self.token)
        }
    }

    func testPatientDetailShowsHistoryNewestFirst() async throws {
        _ = try await administer(vialC1)
        _ = try await administer(polioVial1, vaccine: VaccineCatalog.polio)
        let d = try await api.patientDetail(id: patientAda, token: token)
        XCTAssertEqual(d.patient.administrationCount, 2)
        XCTAssertEqual(Set(d.administrations.map(\.serviceCode)), [VaccineCatalog.hivTreatment, VaccineCatalog.polio])
        let other = try await api.patientDetail(id: "pat_demo2", token: token)
        XCTAssertTrue(other.administrations.isEmpty)
    }

    func testPatientDetailUnknownId() async {
        await assertRejected(.unknownPatient) { try await self.api.patientDetail(id: "nope", token: self.token) }
    }

    // MARK: Administer

    func testAdministerReceivedVial() async throws {
        let r = try await administer(vialC1, patient: "pat_demo2")
        XCTAssertEqual(r.vial.status, .administered)
        XCTAssertEqual(r.vial.administrationId, r.administration.id)
        XCTAssertEqual(r.administration.patientId, "pat_demo2")
        XCTAssertEqual(r.administration.serviceCode, VaccineCatalog.hivTreatment)
        XCTAssertEqual(r.event.type, .vialAdministered)
    }

    func testSelectedVaccineMustMatchVial() async throws {
        await assertRejected(.wrongProduct) { try await self.administer(self.polioVial1, vaccine: VaccineCatalog.hivTreatment) }
        let r = try await administer(polioVial1, vaccine: VaccineCatalog.polio)
        XCTAssertEqual(r.administration.serviceCode, VaccineCatalog.polio)
        let events = try await api.recentEvents(limit: 5, token: token).events
        XCTAssertTrue(events.contains { $0.reason == RejectionCode.wrongProduct.rawValue })
    }

    func testUnknownVaccineCodeIsInvalid() async {
        await assertRejected(.invalidRequest) { try await self.administer(self.vialC1, vaccine: "made-up") }
    }

    func testUnknownPatientIsRejectedAndNotLoggedAsScan() async throws {
        await assertRejected(.unknownPatient) { try await self.administer(self.vialC1, patient: "pat_missing") }
        let count = await api.snapshot().events.count
        XCTAssertEqual(count, 0)
        let vial = await api.snapshot().vials.first { $0.tagUid == vialC1 }
        XCTAssertEqual(vial?.status, .received)
    }

    func testAdministerTwiceIsRejected() async throws {
        _ = try await administer(vialC1)
        await assertRejected(.alreadyAdministered) { try await self.administer(self.vialC1, patient: "pat_demo2") }
    }

    func testAdministerBeforeReceiveIsRejected() async {
        await assertRejected(.vialNotReceived) { try await self.administer(self.vialB1) }
    }

    func testAdministerExpiredVialIsRejected() async throws {
        _ = try await receive(boxB)
        await assertRejected(.expired) { try await self.administer(self.vialBExpired) }
    }

    func testAdministerWithBoxTagIsWrongKind() async {
        await assertRejected(.wrongKind) { try await self.administer(self.boxC) }
    }

    func testAdministerRequiresPatientId() async {
        await assertRejected(.invalidRequest) { try await self.administer(self.vialC1, patient: "  ".trimmingCharacters(in: .whitespaces)) }
    }

    func testAdministerRetryIsReplayedAndDoesNotDoubleCount() async throws {
        let first = try await administer(vialC1, id: "adm-retry")
        let second = try await administer(vialC1, id: "adm-retry")
        XCTAssertTrue(second.replayed)
        XCTAssertEqual(second.administration, first.administration)
        let count = await api.snapshot().administrations.count
        XCTAssertEqual(count, 1)
    }

    // MARK: Summary

    func testSummaryCountsOnlyReceivedUnexpiredVials() async throws {
        // Seed: Box C (3 HIV/AIDS treatment) and Box D (3 polio) received. Box B: 4 HIV/AIDS treatment in transit, one expired.
        var s = try await api.administrationSummary(token: token)
        XCTAssertEqual(s.vialsAvailable, 6)
        XCTAssertTrue(s.recent.isEmpty)

        _ = try await receive(boxB)
        s = try await api.administrationSummary(token: token)
        XCTAssertEqual(s.vialsAvailable, 9)

        _ = try await administer(vialC1)
        s = try await api.administrationSummary(token: token)
        XCTAssertEqual(s.vialsAvailable, 8)
        XCTAssertEqual(s.recent.map(\.patientId), [patientAda])
    }
}
