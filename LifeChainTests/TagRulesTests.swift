import XCTest
@testable import LifeChain

/// Registering stickers for a shipment (Settings → Tags). The G70 routes (shipments/tags/box, shipments/tags/vial)
/// must behave the same way.
final class TagRulesTests: MockServerTestCase {
    func assignBox(_ boxId: String, _ uid: String) async throws -> BoxTagResponse {
        try await api.assignBoxTag(TagAssignRequest(boxId: boxId, tagUid: uid), token: token)
    }

    func addVial(_ boxId: String, _ uid: String) async throws -> VialTagResponse {
        try await api.addVialTag(TagAssignRequest(boxId: boxId, tagUid: uid), token: token)
    }

    // MARK: Box tag

    func testBoxTagReplacesOldTagAndScansWork() async throws {
        let r = try await assignBox("box_a", "AA:BB:CC:01")
        XCTAssertEqual(r.box.tagUid, "aabbcc01")
        XCTAssertFalse(r.replayed)
        _ = try await receive("aabbcc01")
        await assertRejected(.unknownTag) { try await self.receive(self.boxA) }
    }

    func testBoxTagSameTagIsReplayed() async throws {
        let r = try await assignBox("box_a", boxA)
        XCTAssertTrue(r.replayed)
    }

    func testBoxTagRefusesStickerOfAnotherBoxOrDose() async {
        await assertRejected(.tagInUse) { try await self.assignBox("box_a", self.boxB) }
        await assertRejected(.tagInUse) { try await self.assignBox("box_a", self.vialA1) }
    }

    func testUnknownShipment() async {
        await assertRejected(.unknownBox) { try await self.assignBox("box_nope", "aabbcc01") }
        await assertRejected(.unknownBox) { try await self.addVial("box_nope", "aabbcc01") }
    }

    func testTagRegistrationIsNotLoggedAsScan() async throws {
        _ = try await assignBox("box_a", "aabbcc01")
        _ = try? await assignBox("box_a", boxB)
        let count = await api.snapshot().events.count
        XCTAssertEqual(count, 0)
    }

    // MARK: Dose tag

    func testDoseTagAddsDoseWithBoxStatusAndProduct() async throws {
        let r = try await addVial("box_c", "aabbcc02")
        XCTAssertEqual(r.vial.status, .received)
        XCTAssertEqual(r.vial.lotNumber, "LOT-DEMO-003")
        XCTAssertEqual(r.vial.productCode, VaccineCatalog.hivTreatment)
        XCTAssertEqual(r.box.vialCounts.received, 4)
        _ = try await administer("aabbcc02")
    }

    func testDoseTagFollowsBoxThroughShipAndReceive() async throws {
        let r = try await addVial("box_e", "aabbcc02")
        XCTAssertEqual(r.vial.status, .ordered)
        await assertRejected(.vialNotReceived) { try await self.administer("aabbcc02") }
        _ = try await ship(boxOrdered)
        _ = try await receive(boxOrdered)
        _ = try await administer("aabbcc02")
    }

    func testDoseTagInFluBoxIsFlu() async throws {
        let r = try await addVial("box_d", "aabbcc02")
        XCTAssertEqual(r.vial.productCode, VaccineCatalog.polio)
    }

    func testDoseTagRetryIsReplayedAndCountsOnce() async throws {
        _ = try await addVial("box_c", "aabbcc02")
        let again = try await addVial("box_c", "aabbcc02")
        XCTAssertTrue(again.replayed)
        XCTAssertEqual(again.box.vialCounts.received, 4)
    }

    func testDoseTagRefusesStickerInUse() async {
        await assertRejected(.tagInUse) { try await self.addVial("box_c", self.boxA) }
        await assertRejected(.tagInUse) { try await self.addVial("box_c", self.vialA1) }
    }

    func testNewTagPurposeSuggestsNothing() async {
        let tags = await api.demoTags(for: .newTag)
        XCTAssertTrue(tags.isEmpty)
    }
}
