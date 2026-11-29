import Foundation

// Wire types for the /api/lifechain/* contract. See lifechain-poc.md, "API contract".
// JSON keys are camelCase (matching the JavaScript routes); enum values are snake_case.

/// A box moves ordered → in_transit → received.
enum BoxStatus: String, Codable, Sendable, CaseIterable {
    case ordered
    case inTransit = "in_transit"
    case received

    var title: String {
        switch self {
        case .ordered: "Ordered"
        case .inTransit: "In transit"
        case .received: "Received"
        }
    }
}

/// A vial follows its box (ordered → in_transit → received), then is administered on its own.
enum VialStatus: String, Codable, Sendable, CaseIterable {
    case ordered
    case inTransit = "in_transit"
    case received
    case administered
    case void
}

enum ScanEventType: String, Codable, Sendable {
    case boxOrdered = "box_ordered"
    case boxShipped = "box_shipped"
    case boxReceived = "box_received"
    case vialAdministered = "vial_administered"
    case rejectedScan = "rejected_scan"
}

/// Wire format for a GPS fix. Stored server-side as a GeoJSON Point [lng, lat].
struct GPSPoint: Codable, Sendable, Equatable {
    var lat: Double
    var lng: Double
    var accuracyM: Double?
}

/// Where something is, for people: "Kano, Nigeria". City and country come from the device's reverse geocoding
/// at scan time (or from order data for ordered boxes); coordinates are kept for the map.
struct Place: Codable, Sendable, Equatable, Hashable {
    var city: String?
    var country: String?
    var lat: Double?
    var lng: Double?

    /// "City, Country", falling back to whichever part is known, then coordinates.
    var displayName: String {
        let parts = [city, country].compactMap { $0 }.filter { !$0.isEmpty }
        if !parts.isEmpty { return parts.joined(separator: ", ") }
        if let lat, let lng { return String(format: "%.3f, %.3f", lat, lng) }
        return "Unknown location"
    }
}

struct User: Codable, Sendable, Equatable {
    let id: String
    let name: String
    let email: String
    let role: String
    /// Where this person works. Nil for users without one, and for sessions saved before the field existed.
    var clinic: Clinic? = nil
}

/// The clinic a user works at, shown in the app's header.
struct Clinic: Codable, Sendable, Equatable {
    let name: String
    let city: String?
    let country: String?

    /// "Kano, Nigeria", or nil when neither is known.
    var location: String? {
        let parts = [city, country].compactMap { $0 }.filter { !$0.isEmpty }
        return parts.isEmpty ? nil : parts.joined(separator: ", ")
    }
}

struct VialCounts: Codable, Sendable, Equatable {
    var ordered: Int
    var inTransit: Int
    var received: Int
    var administered: Int

    var total: Int { ordered + inTransit + received + administered }
}

struct Box: Codable, Sendable, Equatable, Identifiable {
    let id: String
    let label: String
    /// Can be replaced from Settings → Tags.
    var tagUid: String
    var status: BoxStatus
    var vialCounts: VialCounts
    /// Where the order ships from (supplier) and where it is going.
    var origin: Place?
    var destination: Place?
    /// Where the box was last seen: the supplier while ordered, the last scan after that.
    var lastLocation: Place?
    var lastLocationAt: Date?
    var orderedAt: Date?
    var shippedAt: Date?
    var shippedByUserId: String?
    var receivedAt: Date?
    var receivedByUserId: String?
}

struct Vial: Codable, Sendable, Equatable, Identifiable {
    let id: String
    let tagUid: String
    let boxId: String
    let productCode: String
    let lotNumber: String
    /// Date-only, `YYYY-MM-DD`.
    let expiresOn: String
    var status: VialStatus
    var administeredAt: Date?
    var administeredByUserId: String?
    var administrationId: String?
}

enum Sex: String, Codable, Sendable, CaseIterable, Identifiable {
    case female, male, other
    var id: String { rawValue }
    var title: String { rawValue.capitalized }
}

/// Intake record. Demo only: fictional people until the compliance items in lifechain-poc.md are resolved.
struct Patient: Codable, Sendable, Hashable, Identifiable {
    let id: String
    let firstName: String
    let lastName: String
    let age: Int
    let sex: Sex
    let createdAt: Date
    let createdByUserId: String
    /// Server-derived for list display.
    var administrationCount: Int
    var lastAdministeredAt: Date?

    var fullName: String { "\(firstName) \(lastName)" }
}

struct Administration: Codable, Sendable, Equatable, Identifiable {
    let id: String
    let vialId: String
    let vialTagUid: String
    let patientId: String
    let serviceCode: String
    let nurseUserId: String
    let administeredAt: Date
    let gps: GPSPoint?
}

struct ScanEvent: Codable, Sendable, Equatable, Identifiable {
    let id: String
    let type: ScanEventType
    let tagUid: String
    let boxId: String?
    let vialId: String?
    let userId: String
    let gps: GPSPoint?
    /// City and country for the scan, when the device could resolve them.
    let place: Place?
    let at: Date
    let clientAt: Date
    let clientEventId: String
    /// Set only for `rejected_scan`: one of `RejectionCode`'s raw values.
    let reason: String?
}
