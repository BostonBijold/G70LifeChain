import Foundation

/// In-app reference server for the /api/lifechain/* contract.
///
/// Implements the same state rules, error codes and idempotency the G70 routes must implement
/// (lifechain-poc.md, "API contract"). State persists to a JSON file so it survives relaunches.
/// The feature rules live in `MockLifeChainAPI+Shipments.swift` and `MockLifeChainAPI+Administration.swift`;
/// this file holds the shared core: auth, the event log, persistence and seed data.
actor MockLifeChainAPI: AuthAPI, ActivityAPI {
    /// `-uiTestReset` (UI tests) starts from fresh seed data kept in memory only.
    static let shared = MockLifeChainAPI(
        storageURL: ProcessInfo.processInfo.arguments.contains("-uiTestReset") ? nil : MockLifeChainAPI.defaultStorageURL,
        latency: .milliseconds(350))

    struct MockUser: Codable, Sendable {
        let user: User
        let password: String
    }

    struct State: Codable, Sendable {
        var users: [MockUser]
        var boxes: [Box]
        var vials: [Vial]
        var patients: [Patient]
        var administrations: [Administration]
        var events: [ScanEvent]
        /// Successful replies by clientEventId, for idempotent replays.
        var shipReplies: [String: BoxScanResponse]
        var receiveReplies: [String: BoxScanResponse]
        var administerReplies: [String: AdministerResponse]
        var patientReplies: [String: Patient]
    }

    struct DemoTag: Sendable, Hashable, Identifiable {
        enum Kind: Sendable { case box, vial }
        /// What the scan is for; decides which tags are usable and listed first.
        /// `newTag`: registering a sticker, so no existing tags are suggested.
        enum Purpose: Sendable { case shipBox, receiveBox, administerVial, newTag }
        let label: String
        let uid: String
        let kind: Kind
        /// Would a scan succeed right now (box in transit; vial received, unexpired)?
        let usable: Bool
        var id: String { uid }
    }

    var state: State
    let storageURL: URL?
    let latency: Duration
    let now: @Sendable () -> Date

    init(storageURL: URL?, latency: Duration = .zero, now: @escaping @Sendable () -> Date = { Date() }) {
        self.storageURL = storageURL
        self.latency = latency
        self.now = now
        if let storageURL,
           let data = try? Data(contentsOf: storageURL),
           let saved = try? JSONCoding.decoder().decode(State.self, from: data) {
            state = saved
        } else {
            state = Self.seed(now: now())
        }
    }

    static var defaultStorageURL: URL {
        URL.applicationSupportDirectory.appending(path: "mock-lifechain-server.json")
    }

    // MARK: - AuthAPI

    func login(_ request: LoginRequest) async throws -> LoginResponse {
        await simulateLatency()
        let email = request.email.trimmingCharacters(in: .whitespaces).lowercased()
        guard let match = state.users.first(where: { $0.user.email == email && $0.password == request.password }) else {
            throw fail(.invalidCredentials, "Email or password is incorrect.")
        }
        return LoginResponse(token: "mock-token.\(match.user.id)", user: match.user)
    }

    // MARK: - ActivityAPI

    func recentEvents(limit: Int, token: String) async throws -> EventsResponse {
        await simulateLatency()
        _ = try authenticate(token)
        let n = min(max(limit, 1), 200)
        // Newest first; events with the same time keep insertion order (newest first), like `{ at: -1, _id: -1 }`.
        let newestFirst = state.events.enumerated()
            .sorted { ($0.element.at, $0.offset) > ($1.element.at, $1.offset) }
            .map(\.element)
        return EventsResponse(events: Array(newestFirst.prefix(n)))
    }

    // MARK: - Mock-only tools (Settings → Mock server)

    func reset() {
        state = Self.seed(now: now())
        save()
    }

    /// Demo tags for the manual-entry sheet. With a purpose, only tags of that kind, usable ones first.
    func demoTags(for purpose: DemoTag.Purpose? = nil) -> [DemoTag] {
        if purpose == .newTag { return [] }
        var tags: [DemoTag] = []
        for box in state.boxes.sorted(by: { $0.label < $1.label }) {
            tags.append(DemoTag(label: "\(box.label) (box, \(box.status.rawValue))", uid: box.tagUid,
                                kind: .box, usable: purpose == .shipBox ? box.status == .ordered : box.status == .inTransit))
            let vials = state.vials.filter { $0.boxId == box.id }.sorted { $0.tagUid < $1.tagUid }
            for (n, vial) in vials.enumerated() {
                let note = isExpired(vial) ? ", expired" : ""
                let product = vial.productCode == VaccineCatalog.hivTreatment ? "" : ", \(VaccineCatalog.name(for: vial.productCode))"
                tags.append(DemoTag(label: "\(box.label) vial \(n + 1) (\(vial.status.rawValue)\(note)\(product))", uid: vial.tagUid,
                                    kind: .vial, usable: vial.status == .received && !isExpired(vial)))
            }
        }
        guard let purpose else { return tags }
        let kind: DemoTag.Kind = purpose == .administerVial ? .vial : .box
        let ofKind = tags.filter { $0.kind == kind }
        return ofKind.filter(\.usable) + ofKind.filter { !$0.usable }
    }

    /// Creates an in-transit box from real stickers, so NFC hardware can be tested before the G70 routes exist.
    @discardableResult
    func createDemoBox(boxUid: String, vialUids: [String]) throws -> Box {
        let boxUid = Self.normalize(boxUid)
        let vialUids = vialUids.map(Self.normalize)
        let all = [boxUid] + vialUids
        guard !boxUid.isEmpty, !vialUids.isEmpty, Set(all).count == all.count else {
            throw APIError.misconfigured("Scan one box tag and at least one different vial tag.")
        }
        let used = Set(state.boxes.map(\.tagUid) + state.vials.map(\.tagUid))
        if let taken = all.first(where: used.contains) {
            throw APIError.misconfigured("Tag \(taken) is already registered. Reset demo data or use another tag.")
        }
        let boxId = Self.newId("box")
        let label = "Box \(state.boxes.count + 1)"
        let box = Box(id: boxId, label: label, tagUid: boxUid, status: .inTransit,
                      vialCounts: VialCounts(ordered: 0, inTransit: 0, received: 0, administered: 0),
                      lastLocationAt: nil, shippedAt: now(), receivedAt: nil, receivedByUserId: nil)
        state.boxes.append(box)
        for uid in vialUids {
            state.vials.append(Vial(id: Self.newId("vial"), tagUid: uid, boxId: boxId, productCode: VaccineCatalog.hivTreatment,
                                    lotNumber: "LOT-REAL-TAGS", expiresOn: "2027-12-31", status: .inTransit,
                                    administeredAt: nil, administeredByUserId: nil, administrationId: nil))
        }
        save()
        return withCounts(box)
    }

    func snapshot() -> State { state }

    // MARK: - Shared internals (used by the feature extensions)

    func authenticate(_ token: String) throws -> User {
        let prefix = "mock-token."
        guard token.hasPrefix(prefix),
              let user = state.users.first(where: { $0.user.id == String(token.dropFirst(prefix.count)) })?.user else {
            throw fail(.unauthorized, "Sign in again.")
        }
        return user
    }

    func fail(_ code: RejectionCode, _ message: String) -> APIError {
        .rejected(code: code.rawValue, message: message, httpStatus: code.httpStatus)
    }

    /// A refused scan: logged as `rejected_scan`, nothing else changes.
    func reject(_ code: RejectionCode, _ message: String, uid: String, boxId: String? = nil, vialId: String? = nil,
                request meta: RequestMeta, user: User) -> APIError {
        appendEvent(.rejectedScan, uid: uid, boxId: boxId, vialId: vialId, user: user, meta: meta, at: now(), reason: code.rawValue)
        save()
        return fail(code, message)
    }

    @discardableResult
    func appendEvent(_ type: ScanEventType, uid: String, boxId: String?, vialId: String?, user: User,
                     meta: RequestMeta, at: Date, reason: String?) -> ScanEvent {
        let event = ScanEvent(id: Self.newId("evt"), type: type, tagUid: uid, boxId: boxId, vialId: vialId, userId: user.id,
                              gps: meta.gps, place: meta.place, at: at, clientAt: meta.clientAt, clientEventId: meta.clientEventId, reason: reason)
        state.events.append(event)
        return event
    }

    func withCounts(_ box: Box) -> Box {
        var b = box
        let vials = state.vials.filter { $0.boxId == box.id }
        b.vialCounts = VialCounts(
            ordered: vials.filter { $0.status == .ordered }.count,
            inTransit: vials.filter { $0.status == .inTransit }.count,
            received: vials.filter { $0.status == .received }.count,
            administered: vials.filter { $0.status == .administered }.count
        )
        return b
    }

    func isExpired(_ vial: Vial) -> Bool {
        vial.expiresOn < JSONCoding.utcDay(now())
    }

    func save() {
        guard let storageURL else { return }
        do {
            try FileManager.default.createDirectory(at: storageURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            try JSONCoding.encoder().encode(state).write(to: storageURL, options: .atomic)
        } catch {
            print("[MockLifeChainAPI] save failed: \(error)")
        }
    }

    func simulateLatency() async {
        if latency > .zero { try? await Task.sleep(for: latency) }
    }

    static func normalize(_ uid: String) -> String {
        uid.lowercased().filter { $0.isHexDigit }
    }

    static func newId(_ prefix: String) -> String {
        "\(prefix)_\(UUID().uuidString.prefix(8).lowercased())"
    }

    // MARK: - Seed (mirror this in the G70 seed script)

    static func seed(now: Date) -> State {
        let nurse = User(id: "user_nurse", name: "Demo Nurse", email: "nurse@demo.test", role: "nurse",
                         clinic: Clinic(name: "Yanawaki Primary Health Center", city: "Kano", country: "Nigeria"))
        let hour: TimeInterval = 3600

        // Demo geography (real cities, demo data): supplier in Lagos, clinic in Kano.
        let lagos = Place(city: "Lagos", country: "Nigeria", lat: 6.5244, lng: 3.3792)
        let accra = Place(city: "Accra", country: "Ghana", lat: 5.6037, lng: -0.1870)
        let abuja = Place(city: "Abuja", country: "Nigeria", lat: 9.0765, lng: 7.3986)
        let kaduna = Place(city: "Kaduna", country: "Nigeria", lat: 10.5105, lng: 7.4165)
        let kano = Place(city: "Kano", country: "Nigeria", lat: 12.0022, lng: 8.5920)

        func box(_ id: String, _ label: String, _ uid: String, _ status: BoxStatus,
                 from origin: Place, at last: Place, lastSeen: TimeInterval) -> Box {
            Box(id: id, label: label, tagUid: uid, status: status,
                vialCounts: VialCounts(ordered: 0, inTransit: 0, received: 0, administered: 0),
                origin: origin, destination: kano, lastLocation: last, lastLocationAt: now.addingTimeInterval(-lastSeen),
                orderedAt: now.addingTimeInterval(-72 * hour),
                shippedAt: status == .ordered ? nil : now.addingTimeInterval(-24 * hour),
                receivedAt: status == .received ? now.addingTimeInterval(-lastSeen) : nil,
                receivedByUserId: status == .received ? nurse.id : nil)
        }
        func vials(_ boxId: String, _ group: Int, count: Int, status: VialStatus, expiredLast: Bool = false,
                   product: String = VaccineCatalog.hivTreatment) -> [Vial] {
            (1...count).map { n in
                Vial(id: "vial_\(boxId.suffix(1))\(n)", tagUid: String(format: "04aa00000%03d%02d", group, n), boxId: boxId,
                     productCode: product, lotNumber: "LOT-DEMO-00\(group)",
                     expiresOn: expiredLast && n == count ? "2026-01-31" : "2027-06-30", status: status,
                     administeredAt: nil, administeredByUserId: nil, administrationId: nil)
            }
        }
        func patient(_ id: String, _ first: String, _ last: String, _ age: Int, _ sex: Sex) -> Patient {
            Patient(id: id, firstName: first, lastName: last, age: age, sex: sex, createdAt: now.addingTimeInterval(-24 * hour),
                    createdByUserId: nurse.id, administrationCount: 0, lastAdministeredAt: nil)
        }

        return State(
            users: [MockUser(user: nurse, password: "demo1234")],
            boxes: [
                box("box_a", "Box A", "04a1b2c3d4e501", .inTransit, from: lagos, at: abuja, lastSeen: 3 * hour),
                box("box_b", "Box B", "04a1b2c3d4e502", .inTransit, from: lagos, at: kaduna, lastSeen: 1 * hour),
                box("box_c", "Box C", "04a1b2c3d4e503", .received, from: lagos, at: kano, lastSeen: 2 * hour),
                box("box_d", "Box D (polio)", "04a1b2c3d4e504", .received, from: accra, at: kano, lastSeen: 5 * hour),
                box("box_e", "Box E", "04a1b2c3d4e505", .ordered, from: lagos, at: lagos, lastSeen: 48 * hour),
            ],
            vials: vials("box_a", 1, count: 6, status: .inTransit)
                + vials("box_b", 2, count: 4, status: .inTransit, expiredLast: true)
                + vials("box_c", 3, count: 3, status: .received)
                + vials("box_d", 4, count: 3, status: .received, product: VaccineCatalog.polio)
                + vials("box_e", 5, count: 5, status: .ordered),
            patients: [
                patient("pat_demo1", "Ada", "Okafor", 34, .female),
                patient("pat_demo2", "Tomas", "Reyes", 61, .male),
                patient("pat_demo3", "Mei", "Chen", 8, .female),
            ],
            administrations: [],
            events: [],
            shipReplies: [:],
            receiveReplies: [:],
            administerReplies: [:],
            patientReplies: [:]
        )
    }
}

/// The fields every scan request carries, for logging events.
struct RequestMeta: Sendable {
    let clientEventId: String
    let clientAt: Date
    let gps: GPSPoint?
    var place: Place? = nil
}

extension BoxScanRequest {
    var meta: RequestMeta { RequestMeta(clientEventId: clientEventId, clientAt: clientAt, gps: gps, place: place) }
}

extension AdministerRequest {
    var meta: RequestMeta { RequestMeta(clientEventId: clientEventId, clientAt: clientAt, gps: gps) }
}
