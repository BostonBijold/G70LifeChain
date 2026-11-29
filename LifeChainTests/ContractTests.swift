import XCTest
@testable import LifeChain

/// Pins the JSON shapes in lifechain-poc.md so the G70 routes and the app agree.
final class ContractTests: XCTestCase {
    func testDecodesJavaScriptDatesWithAndWithoutFractionalSeconds() {
        XCTAssertNotNil(JSONCoding.parseDate("2026-11-27T16:14:00.000Z"))
        XCTAssertNotNil(JSONCoding.parseDate("2026-11-27T16:14:00Z"))
        XCTAssertNil(JSONCoding.parseDate("2026-11-27"))
    }

    func testEncodesDatesLikeToISOString() throws {
        let date = try XCTUnwrap(JSONCoding.parseDate("2026-11-27T16:13:59.412Z"))
        XCTAssertEqual(JSONCoding.formatDate(date), "2026-11-27T16:13:59.412Z")
    }

    func testReceiveRequestBody() throws {
        let req = BoxScanRequest(clientEventId: "6F1C", clientAt: JSONCoding.parseDate("2026-11-27T16:13:59.412Z")!,
                                    boxUid: "04a1b2c3d4e501", gps: GPSPoint(lat: 6.5244, lng: 3.3792, accuracyM: 12))
        let json = String(decoding: try JSONCoding.encoder().encode(req), as: UTF8.self)
        XCTAssertEqual(json, #"{"boxUid":"04a1b2c3d4e501","clientAt":"2026-11-27T16:13:59.412Z","clientEventId":"6F1C","gps":{"accuracyM":12,"lat":6.5244,"lng":3.3792}}"#)
    }

    func testDecodesLoginUserClinic() throws {
        let json = #"{"token":"t","user":{"id":"user_nurse","name":"Demo Nurse","email":"nurse@demo.test","role":"nurse","clinic":{"name":"Yanawaki Primary Health Center","city":"Kano","country":"Nigeria"}}}"#
        let res = try JSONCoding.decoder().decode(LoginResponse.self, from: Data(json.utf8))
        XCTAssertEqual(res.user.clinic?.name, "Yanawaki Primary Health Center")
        XCTAssertEqual(res.user.clinic?.location, "Kano, Nigeria")

        // A user without a clinic (null from the server, or absent in a session saved by an older build).
        for user in [#"{"id":"u","name":"n","email":"e","role":"nurse","clinic":null}"#, #"{"id":"u","name":"n","email":"e","role":"nurse"}"#] {
            XCTAssertNil(try JSONCoding.decoder().decode(User.self, from: Data(user.utf8)).clinic)
        }
    }

    func testAdministerRequestBodyWithoutGPS() throws {
        let req = AdministerRequest(clientEventId: "x", clientAt: JSONCoding.parseDate("2026-11-27T16:13:59.412Z")!,
                                    vialUid: "04aa0000000101", patientId: "pat_demo1", serviceCode: "hiv-treatment", gps: nil)
        let obj = try JSONSerialization.jsonObject(with: JSONCoding.encoder().encode(req)) as! [String: Any]
        XCTAssertEqual(Set(obj.keys), ["clientEventId", "clientAt", "vialUid", "patientId", "serviceCode"])
    }

    func testDecodesServerReceiveResponse() throws {
        let json = """
        { "box": { "id": "box_a", "label": "Box A", "tagUid": "04a1b2c3d4e501", "status": "received",
                   "vialCounts": { "ordered": 0, "inTransit": 0, "received": 6, "administered": 0 },
                   "origin": { "city": "Lagos", "country": "Nigeria", "lat": 6.52, "lng": 3.38 },
                   "destination": { "city": "Kano", "country": "Nigeria" },
                   "lastLocation": { "city": "Kano", "country": "Nigeria", "lat": 12.0, "lng": 8.59 },
                   "lastLocationAt": "2026-11-27T16:14:00.000Z", "orderedAt": "2026-11-24T09:00:00.000Z",
                   "shippedAt": "2026-11-26T09:00:00.000Z", "receivedAt": "2026-11-27T16:14:00.000Z",
                   "receivedByUserId": "user_nurse" },
          "event": { "id": "evt_1", "type": "box_received", "tagUid": "04a1b2c3d4e501", "boxId": "box_a",
                     "vialId": null, "userId": "user_nurse", "gps": { "lat": 6.5, "lng": 3.4, "accuracyM": 12 },
                     "place": { "city": "Kano", "country": "Nigeria" },
                     "at": "2026-11-27T16:14:00.000Z", "clientAt": "2026-11-27T16:13:59.412Z",
                     "clientEventId": "6F1C", "reason": null },
          "replayed": false }
        """
        let r = try JSONCoding.decoder().decode(BoxScanResponse.self, from: Data(json.utf8))
        XCTAssertEqual(r.box.status, .received)
        XCTAssertEqual(r.event.type, .boxReceived)
        XCTAssertNil(r.event.vialId)
        XCTAssertEqual(r.box.lastLocation?.displayName, "Kano, Nigeria")
        XCTAssertEqual(r.event.place?.city, "Kano")
    }

    func testDecodesErrorBody() throws {
        let json = #"{ "error": { "code": "already_administered", "message": "Already used." } }"#
        let body = try JSONCoding.decoder().decode(APIErrorBody.self, from: Data(json.utf8))
        let error = APIError.rejected(code: body.error.code, message: body.error.message, httpStatus: 409)
        XCTAssertEqual(error.rejectionCode, .alreadyAdministered)
        XCTAssertFalse(error.isUnauthorized)
        XCTAssertFalse(error.isRetryable)
    }

    func testServerErrorsAreRetryable() throws {
        // G70 returns 500 { "error": { "code": "server_error", ... } } for unhandled errors.
        let json = #"{ "error": { "code": "server_error", "message": "Something went wrong. Try again." } }"#
        let body = try JSONCoding.decoder().decode(APIErrorBody.self, from: Data(json.utf8))
        let error = APIError.rejected(code: body.error.code, message: body.error.message, httpStatus: 500)
        XCTAssertTrue(error.isRetryable)
        XCTAssertEqual(error.title, "Server error")
        XCTAssertFalse(APIError.rejected(code: "already_shipped", message: "m", httpStatus: 409).isRetryable)
    }

    func testUnknownErrorCodeStillHasATitle() {
        let error = APIError.rejected(code: "something_new", message: "m", httpStatus: 409)
        XCTAssertNil(error.rejectionCode)
        XCTAssertEqual(error.title, "Rejected (something_new)")
    }
}
