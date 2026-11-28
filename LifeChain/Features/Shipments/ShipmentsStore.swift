import Foundation
import Observation

/// Shipments feature: boxes in transit and received, and receiving a box.
@MainActor
@Observable
final class ShipmentsStore {
    @ObservationIgnored weak var app: AppModel?

    private(set) var boxes: [Box] = []
    private(set) var error: String?
    private(set) var isRefreshing = false

    var ordered: [Box] { boxes.filter { $0.status == .ordered } }
    var inTransit: [Box] { boxes.filter { $0.status == .inTransit } }
    var received: [Box] { boxes.filter { $0.status == .received } }

    func refresh() async {
        guard let app, app.user != nil else { return }
        isRefreshing = true
        defer { isRefreshing = false }
        do {
            boxes = try await app.authed { try await $0.inventory(token: $1).boxes }
            error = nil
        } catch {
            self.error = (error as? APIError)?.errorDescription ?? error.localizedDescription
        }
    }

    /// One box scan (ship or receive): new idempotency key, device time, GPS and its city/country.
    func makeBoxScan(boxUid: String) async throws -> BoxScanRequest {
        guard let app else { throw APIError.misconfigured("App not ready") }
        let meta = await app.scanMeta()
        let place = await app.location.place(for: meta.gps)
        return BoxScanRequest(clientEventId: meta.clientEventId, clientAt: meta.clientAt, boxUid: boxUid, gps: meta.gps, place: place)
    }

    /// Sends (or re-sends, with the same clientEventId) a ship or receive scan, then refreshes.
    func send(_ action: BoxScanAction, _ request: BoxScanRequest) async throws -> BoxScanResponse {
        guard let app else { throw APIError.misconfigured("App not ready") }
        defer { Task { await refresh(); await app.refreshActivity() } }
        switch action {
        case .ship: return try await app.authed { try await $0.shipBox(request, token: $1) }
        case .receive: return try await app.authed { try await $0.receiveBox(request, token: $1) }
        }
    }

    /// Registers a sticker for a shipment (Settings → Tags), then refreshes.
    func assignBoxTag(boxId: String, tagUid: String) async throws -> BoxTagResponse {
        guard let app else { throw APIError.misconfigured("App not ready") }
        defer { Task { await refresh() } }
        return try await app.authed { try await $0.assignBoxTag(TagAssignRequest(boxId: boxId, tagUid: tagUid), token: $1) }
    }

    func addVialTag(boxId: String, tagUid: String) async throws -> VialTagResponse {
        guard let app else { throw APIError.misconfigured("App not ready") }
        defer { Task { await refresh(); await app.administration.refresh() } }
        return try await app.authed { try await $0.addVialTag(TagAssignRequest(boxId: boxId, tagUid: tagUid), token: $1) }
    }

    func label(forBoxId id: String?) -> String? {
        boxes.first { $0.id == id }?.label
    }

    func clear() {
        boxes = []
        error = nil
    }
}
