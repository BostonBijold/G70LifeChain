import Foundation

// Request and response bodies for /api/lifechain/*. Keep in step with lifechain-poc.md.

struct LoginRequest: Codable, Sendable, Equatable {
    let email: String
    let password: String
}

struct LoginResponse: Codable, Sendable, Equatable {
    let token: String
    let user: User
}

/// Boxes in every status (ordered, in transit, received).
struct InventoryResponse: Codable, Sendable, Equatable {
    let boxes: [Box]
    let generatedAt: Date
}

/// Body of `shipments/ship` and `shipments/receive`: one scan of a box sticker.
struct BoxScanRequest: Codable, Sendable, Equatable {
    let clientEventId: String
    let clientAt: Date
    let boxUid: String
    let gps: GPSPoint?
    /// City and country from the device's reverse geocoding of `gps`; becomes the box's location.
    var place: Place? = nil
}

struct BoxScanResponse: Codable, Sendable, Equatable {
    let box: Box
    let event: ScanEvent
    var replayed: Bool
}

/// Body of `shipments/tags/box` and `shipments/tags/vial`: register a sticker for a shipment.
/// Box: the sticker replaces the box's tag. Vial: a new dose is added to the box with this sticker.
struct TagAssignRequest: Codable, Sendable, Equatable {
    let boxId: String
    let tagUid: String
}

struct BoxTagResponse: Codable, Sendable, Equatable {
    let box: Box
    /// True when the box already had this tag (nothing changed).
    var replayed: Bool
}

struct VialTagResponse: Codable, Sendable, Equatable {
    let box: Box
    let vial: Vial
    /// True when this sticker was already a dose in this box (nothing changed).
    var replayed: Bool
}

struct AdministerRequest: Codable, Sendable, Equatable {
    let clientEventId: String
    let clientAt: Date
    let vialUid: String
    let patientId: String
    /// The aid selected; must match the scanned vial's productCode.
    let serviceCode: String
    let gps: GPSPoint?
}

struct PatientsResponse: Codable, Sendable, Equatable {
    /// Sorted by last name, then first name.
    let patients: [Patient]
}

struct CreatePatientRequest: Codable, Sendable, Equatable {
    /// Idempotency key: a retried create returns the same patient.
    let clientRequestId: String
    let firstName: String
    let lastName: String
    let age: Int
    let sex: Sex
}

struct CreatePatientResponse: Codable, Sendable, Equatable {
    let patient: Patient
    var replayed: Bool
}

struct PatientDetailResponse: Codable, Sendable, Equatable {
    let patient: Patient
    /// Newest first.
    let administrations: [Administration]
}

struct AdministerResponse: Codable, Sendable, Equatable {
    let vial: Vial
    let administration: Administration
    let event: ScanEvent
    var replayed: Bool
}

/// Administration's own view of stock and recent work, so the Administer tab does not depend on Shipments.
struct AdministrationSummaryResponse: Codable, Sendable, Equatable {
    /// Vials in `received` status, not expired: what can be administered now.
    let vialsAvailable: Int
    /// Newest first, at most 20.
    let recent: [Administration]
    let generatedAt: Date
}

/// `GET stock`: medication delivered to the clinic (vials from received boxes), by product.
struct StockResponse: Codable, Sendable, Equatable {
    let products: [StockProduct]
    let generatedAt: Date
}

struct StockProduct: Codable, Sendable, Equatable, Identifiable {
    let productCode: String
    let name: String
    /// Received, not expired: can be administered now.
    let onHand: Int
    let administered: Int
    /// Received but past expiry.
    let expired: Int
    /// Lots with doses on hand, soonest expiry first.
    let lots: [StockLot]
    var id: String { productCode }
}

struct StockLot: Codable, Sendable, Equatable, Identifiable {
    let lotNumber: String
    let expiresOn: String
    let onHand: Int
    var id: String { "\(lotNumber)|\(expiresOn)" }
}

struct EventsResponse: Codable, Sendable, Equatable {
    let events: [ScanEvent]
}

/// Body of every non-2xx response: `{ "error": { "code": ..., "message": ... } }`.
struct APIErrorBody: Codable, Sendable, Equatable {
    struct Detail: Codable, Sendable, Equatable {
        let code: String
        let message: String
    }
    let error: Detail
}

/// Error codes the server returns. Unknown codes from a newer server are kept as raw strings.
enum RejectionCode: String, Sendable, CaseIterable {
    case invalidRequest = "invalid_request"
    case invalidCredentials = "invalid_credentials"
    case unauthorized
    case unknownTag = "unknown_tag"
    case wrongKind = "wrong_kind"
    case alreadyReceived = "already_received"
    case boxNotInTransit = "box_not_in_transit"
    case alreadyShipped = "already_shipped"
    case vialNotReceived = "vial_not_received"
    case alreadyAdministered = "already_administered"
    case vialVoid = "vial_void"
    case expired
    case wrongProduct = "wrong_product"
    case unknownPatient = "unknown_patient"
    case unknownBox = "unknown_box"
    case tagInUse = "tag_in_use"

    var httpStatus: Int {
        switch self {
        case .invalidRequest: 400
        case .invalidCredentials, .unauthorized: 401
        case .unknownTag, .unknownPatient, .unknownBox: 404
        default: 409
        }
    }

    /// Whether this rejection is logged as a `rejected_scan` event. Tag registration is not a scan.
    var isScanRejection: Bool {
        ![.unknownPatient, .unknownBox, .tagInUse].contains(self) && (httpStatus == 404 || httpStatus == 409)
    }

    var title: String {
        switch self {
        case .invalidRequest: "Invalid request"
        case .invalidCredentials: "Wrong email or password"
        case .unauthorized: "Signed out"
        case .unknownTag: "Unknown tag"
        case .wrongKind: "Wrong kind of tag"
        case .alreadyReceived: "Box already received"
        case .boxNotInTransit: "Box has not shipped"
        case .alreadyShipped: "Box already shipped"
        case .vialNotReceived: "Vial not received yet"
        case .alreadyAdministered: "Vial already administered"
        case .vialVoid: "Vial is void"
        case .expired: "Vial expired"
        case .wrongProduct: "Wrong product"
        case .unknownPatient: "Patient not found"
        case .unknownBox: "Shipment not found"
        case .tagInUse: "Sticker already in use"
        }
    }
}

struct Vaccine: Sendable, Hashable, Identifiable {
    let code: String
    let name: String
    var id: String { code }
}

/// The aid that can be selected: one vaccine (polio) and three treatments. The server validates
/// `serviceCode` against the same list (api/_lib/lifechain/model.js CATALOG) and requires it to match the
/// vial's `productCode`. Dose options are deliberately absent (see open questions).
enum VaccineCatalog {
    static let polio = "polio-vaccine"
    static let hivTreatment = "hiv-treatment"
    static let tbTreatment = "tb-treatment"
    static let malariaTreatment = "malaria-treatment"

    static let all: [Vaccine] = [
        Vaccine(code: polio, name: "Polio vaccine"),
        Vaccine(code: hivTreatment, name: "HIV/AIDS treatment"),
        Vaccine(code: tbTreatment, name: "Tuberculosis treatment"),
        Vaccine(code: malariaTreatment, name: "Malaria treatment"),
    ]

    static func name(for code: String) -> String {
        all.first { $0.code == code }?.name ?? code
    }

    static func isKnown(_ code: String) -> Bool {
        all.contains { $0.code == code }
    }
}

enum APIError: Error, Equatable, LocalizedError {
    /// The server refused the request with a coded error.
    case rejected(code: String, message: String, httpStatus: Int)
    case network(String)
    case badStatus(Int)
    case decoding(String)
    case misconfigured(String)

    var rejectionCode: RejectionCode? {
        if case .rejected(let code, _, _) = self { return RejectionCode(rawValue: code) }
        return nil
    }

    var isUnauthorized: Bool {
        if case .rejected(_, _, let status) = self { return status == 401 && rejectionCode != .invalidCredentials }
        return false
    }

    /// Network failures and server errors (5xx, with or without a coded body such as `server_error`)
    /// can be retried with the same clientEventId.
    var isRetryable: Bool {
        switch self {
        case .network, .badStatus: true
        case .rejected(_, _, let status): status >= 500
        default: false
        }
    }

    var title: String {
        switch self {
        case .rejected(_, _, let status) where status >= 500: "Server error"
        case .rejected(let code, _, _): RejectionCode(rawValue: code)?.title ?? "Rejected (\(code))"
        case .network: "No connection"
        case .badStatus(let s): "Server error \(s)"
        case .decoding: "Unexpected response"
        case .misconfigured: "Not configured"
        }
    }

    var errorDescription: String? {
        switch self {
        case .rejected(_, let message, _): message
        case .network(let m), .decoding(let m), .misconfigured(let m): m
        case .badStatus(let s): "The server returned HTTP \(s). Try again."
        }
    }
}
