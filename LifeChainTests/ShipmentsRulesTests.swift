import XCTest
@testable import LifeChain

/// Shipments rules (lifechain-poc.md, "Shipments"). The G70 routes must behave the same way.
final class ShipmentsRulesTests: MockServerTestCase {
    func testReceiveMovesBoxAndVialsToReceived() async throws {
        let r = try await receive(boxA)
        XCTAssertEqual(r.box.status, .received)
        XCTAssertEqual(r.box.vialCounts, VialCounts(ordered: 0, inTransit: 0, received: 6, administered: 0))
        XCTAssertEqual(r.event.type, .boxReceived)
        XCTAssertEqual(r.event.gps?.lat, 6.5)
        XCTAssertFalse(r.replayed)
    }

    func testReceiveTwiceIsRejected() async throws {
        _ = try await receive(boxA)
        await assertRejected(.alreadyReceived) { try await self.receive(self.boxA) }
    }

    func testReceiveUnknownTag() async {
        await assertRejected(.unknownTag) { try await self.receive("deadbeef") }
    }

    func testReceiveWithVialTagIsWrongKind() async {
        await assertRejected(.wrongKind) { try await self.receive(self.vialA1) }
    }

    func testReceiveNormalizesUid() async throws {
        let r = try await receive("04:A1:B2:C3:D4:E5:01")
        XCTAssertEqual(r.box.tagUid, boxA)
    }

    func testReceiveRetryWithSameClientEventIdIsReplayed() async throws {
        let first = try await receive(boxA, id: "retry-1")
        let second = try await receive(boxA, id: "retry-1")
        XCTAssertTrue(second.replayed)
        XCTAssertEqual(second.event, first.event)
        let received = await api.snapshot().events.filter { $0.type == .boxReceived }
        XCTAssertEqual(received.count, 1)
    }

    // MARK: Statuses and locations

    func testInventoryHasAllThreeStatusesWithLocations() async throws {
        let boxes = try await api.inventory(token: token).boxes
        XCTAssertEqual(Set(boxes.map(\.status)), [.ordered, .inTransit, .received])
        let ordered = try XCTUnwrap(boxes.first { $0.tagUid == boxOrdered })
        XCTAssertEqual(ordered.status, .ordered)
        XCTAssertEqual(ordered.vialCounts, VialCounts(ordered: 5, inTransit: 0, received: 0, administered: 0))
        XCTAssertEqual(ordered.lastLocation?.displayName, "Lagos, Nigeria")
        XCTAssertNil(ordered.shippedAt)
        let a = try XCTUnwrap(boxes.first { $0.tagUid == boxA })
        XCTAssertEqual(a.lastLocation?.displayName, "Abuja, Nigeria")
        XCTAssertEqual(a.origin?.city, "Lagos")
        XCTAssertEqual(a.destination?.city, "Kano")
    }

    func testReceivingAnOrderedBoxIsRejected() async throws {
        await assertRejected(.boxNotInTransit) { try await self.receive(self.boxOrdered) }
        let box = await api.snapshot().boxes.first { $0.tagUid == boxOrdered }
        XCTAssertEqual(box?.status, .ordered)
    }

    func testVialsInAnOrderedBoxCannotBeAdministered() async {
        await assertRejected(.vialNotReceived) { try await self.administer("04aa0000000501") }
    }

    func testReceiveSetsLocationFromDevicePlace() async throws {
        let kano = Place(city: "Kano", country: "Nigeria", lat: 12.0, lng: 8.59)
        let r = try await receive(boxA, place: kano)
        XCTAssertEqual(r.box.lastLocation, kano)
        XCTAssertEqual(r.event.place, kano)
        XCTAssertEqual(r.box.lastLocationAt, r.event.at)
    }

    func testReceiveWithoutPlaceFallsBackToCoordinates() async throws {
        let r = try await receive(boxA)
        XCTAssertNil(r.box.lastLocation?.city)
        XCTAssertEqual(r.box.lastLocation?.lat, 6.5)
        XCTAssertEqual(r.box.lastLocation?.displayName, "6.500, 3.400")
    }

    // MARK: Ship

    func testShipMovesOrderedBoxAndVialsToInTransit() async throws {
        let lagos = Place(city: "Lagos", country: "Nigeria", lat: 6.52, lng: 3.38)
        let r = try await ship(boxOrdered, place: lagos)
        XCTAssertEqual(r.box.status, .inTransit)
        XCTAssertEqual(r.box.vialCounts, VialCounts(ordered: 0, inTransit: 5, received: 0, administered: 0))
        XCTAssertNotNil(r.box.shippedAt)
        XCTAssertEqual(r.box.shippedByUserId, "user_nurse")
        XCTAssertEqual(r.box.lastLocation, lagos)
        XCTAssertEqual(r.event.type, .boxShipped)
        XCTAssertEqual(r.event.place, lagos)
    }

    func testShipTwiceIsRejected() async throws {
        _ = try await ship(boxOrdered)
        await assertRejected(.alreadyShipped) { try await self.ship(self.boxOrdered) }
    }

    func testShipInTransitOrReceivedBoxIsRejected() async {
        await assertRejected(.alreadyShipped) { try await self.ship(self.boxA) }
        await assertRejected(.alreadyReceived) { try await self.ship(self.boxC) }
    }

    func testShipWithVialTagOrUnknownTag() async {
        await assertRejected(.wrongKind) { try await self.ship("04aa0000000501") }
        await assertRejected(.unknownTag) { try await self.ship("deadbeef") }
    }

    func testShipRetryIsReplayed() async throws {
        let first = try await ship(boxOrdered, id: "ship-1")
        let second = try await ship(boxOrdered, id: "ship-1")
        XCTAssertTrue(second.replayed)
        XCTAssertEqual(second.event, first.event)
        let shipped = await api.snapshot().events.filter { $0.type == .boxShipped }
        XCTAssertEqual(shipped.count, 1)
    }

    func testFullLifecycleOrderedShippedReceivedAdministered() async throws {
        await assertRejected(.vialNotReceived) { try await self.administer("04aa0000000501") }
        _ = try await ship(boxOrdered, place: Place(city: "Lagos", country: "Nigeria"))
        await assertRejected(.vialNotReceived) { try await self.administer("04aa0000000501") }
        let received = try await receive(boxOrdered, place: Place(city: "Kano", country: "Nigeria"))
        XCTAssertEqual(received.box.lastLocation?.displayName, "Kano, Nigeria")
        XCTAssertEqual(received.box.vialCounts, VialCounts(ordered: 0, inTransit: 0, received: 5, administered: 0))
        let adm = try await administer("04aa0000000501")
        XCTAssertEqual(adm.vial.status, .administered)
        let types = try await api.recentEvents(limit: 20, token: token).events.filter { $0.boxId == "box_e" && $0.type != .rejectedScan }.map(\.type)
        XCTAssertEqual(types, [.vialAdministered, .boxReceived, .boxShipped])
    }

    func testInventoryCountsReflectAdministrations() async throws {
        _ = try await receive(boxA)
        _ = try await administer("04aa0000000101")
        _ = try await administer("04aa0000000102")
        let inv = try await api.inventory(token: token)
        let a = try XCTUnwrap(inv.boxes.first { $0.tagUid == boxA })
        XCTAssertEqual(a.vialCounts, VialCounts(ordered: 0, inTransit: 0, received: 4, administered: 2))
    }
}
