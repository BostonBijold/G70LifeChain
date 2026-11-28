import Foundation

/// Registering NFC stickers for a shipment (Settings → Tags). Not scans: no events are logged and the box does
/// not move. A tag is unique across boxes and vials. The G70 routes (`api/_lib/lifecycle/routes/tags.js`) match.
extension MockLifeCycleAPI {
    /// The sticker becomes the box's tag, replacing the old one.
    func assignBoxTag(_ request: TagAssignRequest, token: String) async throws -> BoxTagResponse {
        await simulateLatency()
        _ = try authenticate(token)
        let (index, uid) = try findShipment(request)
        if state.boxes[index].tagUid == uid {
            return BoxTagResponse(box: withCounts(state.boxes[index]), replayed: true)
        }
        if let used = tagInUse(uid) { throw used }
        state.boxes[index].tagUid = uid
        save()
        return BoxTagResponse(box: withCounts(state.boxes[index]), replayed: false)
    }

    /// Adds one dose with this sticker to the box. It copies product, lot and expiry from the box's other doses
    /// and takes the box's status.
    func addVialTag(_ request: TagAssignRequest, token: String) async throws -> VialTagResponse {
        await simulateLatency()
        _ = try authenticate(token)
        let (index, uid) = try findShipment(request)
        let box = state.boxes[index]
        if let existing = state.vials.first(where: { $0.tagUid == uid && $0.boxId == box.id }) {
            return VialTagResponse(box: withCounts(box), vial: existing, replayed: true)
        }
        if let used = tagInUse(uid) { throw used }
        guard let template = state.vials.filter({ $0.boxId == box.id }).min(by: { $0.id < $1.id }) else {
            throw fail(.invalidRequest, "This shipment has no doses to copy the vaccine, lot and expiry from.")
        }
        let status: VialStatus = switch box.status {
        case .ordered: .ordered
        case .inTransit: .inTransit
        case .received: .received
        }
        let vial = Vial(id: Self.newId("vial"), tagUid: uid, boxId: box.id, productCode: template.productCode,
                        lotNumber: template.lotNumber, expiresOn: template.expiresOn, status: status,
                        administeredAt: nil, administeredByUserId: nil, administrationId: nil)
        state.vials.append(vial)
        save()
        return VialTagResponse(box: withCounts(box), vial: vial, replayed: false)
    }

    private func findShipment(_ request: TagAssignRequest) throws -> (index: Int, uid: String) {
        let uid = Self.normalize(request.tagUid)
        guard !request.boxId.isEmpty, !uid.isEmpty else { throw fail(.invalidRequest, "boxId and tagUid are required.") }
        guard let index = state.boxes.firstIndex(where: { $0.id == request.boxId }) else {
            throw fail(.unknownBox, "No shipment with id \(request.boxId).")
        }
        return (index, uid)
    }

    /// `tag_in_use` naming where the sticker already is, or nil if it is free.
    private func tagInUse(_ uid: String) -> APIError? {
        if let box = state.boxes.first(where: { $0.tagUid == uid }) {
            return fail(.tagInUse, "That sticker is already the tag of \(box.label).")
        }
        if let vial = state.vials.first(where: { $0.tagUid == uid }) {
            let label = state.boxes.first { $0.id == vial.boxId }?.label ?? vial.boxId
            return fail(.tagInUse, "That sticker is already on a dose in \(label).")
        }
        return nil
    }
}
