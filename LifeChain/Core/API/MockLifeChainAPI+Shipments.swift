import Foundation

/// Shipments rules: inventory, shipping a box (ordered → in transit) and receiving it (in transit → received).
/// See lifechain-poc.md, "Shipments".
extension MockLifeChainAPI: ShipmentsAPI {
    func inventory(token: String) async throws -> InventoryResponse {
        await simulateLatency()
        _ = try authenticate(token)
        let boxes = state.boxes
            .map(withCounts)
            .sorted { ($0.lastLocationAt ?? .distantPast) > ($1.lastLocationAt ?? .distantPast) }
        return InventoryResponse(boxes: boxes, generatedAt: now())
    }

    /// Scanned when the box leaves inventory at the supplier.
    func shipBox(_ request: BoxScanRequest, token: String) async throws -> BoxScanResponse {
        await simulateLatency()
        let user = try authenticate(token)
        if var replay = state.shipReplies[request.clientEventId] {
            replay.replayed = true
            return replay
        }
        let (index, uid) = try findBox(request, user: user)
        let box = state.boxes[index]
        switch box.status {
        case .ordered:
            break
        case .inTransit:
            throw reject(.alreadyShipped, "\(box.label) has already shipped.", uid: uid, boxId: box.id, request: request.meta, user: user)
        case .received:
            throw reject(.alreadyReceived, "\(box.label) was already received.", uid: uid, boxId: box.id, request: request.meta, user: user)
        }

        let at = now()
        state.boxes[index].status = .inTransit
        state.boxes[index].shippedAt = at
        state.boxes[index].shippedByUserId = user.id
        moveBox(at: index, request: request, time: at)
        for i in state.vials.indices where state.vials[i].boxId == box.id && state.vials[i].status == .ordered {
            state.vials[i].status = .inTransit
        }
        let event = appendEvent(.boxShipped, uid: uid, boxId: box.id, vialId: nil, user: user, meta: request.meta, at: at, reason: nil)
        let reply = BoxScanResponse(box: withCounts(state.boxes[index]), event: event, replayed: false)
        state.shipReplies[request.clientEventId] = reply
        save()
        return reply
    }

    /// Scanned when the box arrives at the clinic.
    func receiveBox(_ request: BoxScanRequest, token: String) async throws -> BoxScanResponse {
        await simulateLatency()
        let user = try authenticate(token)
        if var replay = state.receiveReplies[request.clientEventId] {
            replay.replayed = true
            return replay
        }
        let (index, uid) = try findBox(request, user: user)
        let box = state.boxes[index]
        switch box.status {
        case .inTransit:
            break
        case .received:
            throw reject(.alreadyReceived, "\(box.label) was already received.", uid: uid, boxId: box.id, request: request.meta, user: user)
        case .ordered:
            throw reject(.boxNotInTransit, "\(box.label) has been ordered but has not shipped yet.", uid: uid, boxId: box.id, request: request.meta, user: user)
        }

        let at = now()
        state.boxes[index].status = .received
        state.boxes[index].receivedAt = at
        state.boxes[index].receivedByUserId = user.id
        moveBox(at: index, request: request, time: at)
        for i in state.vials.indices where state.vials[i].boxId == box.id && state.vials[i].status == .inTransit {
            state.vials[i].status = .received
        }
        let event = appendEvent(.boxReceived, uid: uid, boxId: box.id, vialId: nil, user: user, meta: request.meta, at: at, reason: nil)
        let reply = BoxScanResponse(box: withCounts(state.boxes[index]), event: event, replayed: false)
        state.receiveReplies[request.clientEventId] = reply
        save()
        return reply
    }

    // MARK: Helpers

    /// Validates the request and finds the box by its tag; logs and throws `wrong_kind` / `unknown_tag` otherwise.
    private func findBox(_ request: BoxScanRequest, user: User) throws -> (index: Int, uid: String) {
        let uid = Self.normalize(request.boxUid)
        guard !uid.isEmpty, !request.clientEventId.isEmpty else {
            throw fail(.invalidRequest, "boxUid and clientEventId are required.")
        }
        guard let index = state.boxes.firstIndex(where: { $0.tagUid == uid }) else {
            if state.vials.contains(where: { $0.tagUid == uid }) {
                throw reject(.wrongKind, "That is a vial tag. Scan the box sticker.", uid: uid, request: request.meta, user: user)
            }
            throw reject(.unknownTag, "Tag \(uid) is not registered.", uid: uid, request: request.meta, user: user)
        }
        return (index, uid)
    }

    /// The box is now where the scan happened: the device's city/country, or bare coordinates if it had no place.
    private func moveBox(at index: Int, request: BoxScanRequest, time: Date) {
        if let location = request.place ?? request.gps.map({ Place(lat: $0.lat, lng: $0.lng) }) {
            state.boxes[index].lastLocation = location
        }
        state.boxes[index].lastLocationAt = time
    }
}
