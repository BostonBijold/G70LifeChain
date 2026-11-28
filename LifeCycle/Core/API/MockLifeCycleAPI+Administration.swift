import Foundation

/// Administration rules: patients, administering a vial, and the administration summary.
/// See lifecycle-poc.md, "Administration".
extension MockLifeCycleAPI: AdministrationAPI {
    // MARK: Patients

    func patients(token: String) async throws -> PatientsResponse {
        await simulateLatency()
        _ = try authenticate(token)
        let sorted = state.patients
            .map(withAdministrationStats)
            .sorted { ($0.lastName.lowercased(), $0.firstName.lowercased()) < ($1.lastName.lowercased(), $1.firstName.lowercased()) }
        return PatientsResponse(patients: sorted)
    }

    func createPatient(_ request: CreatePatientRequest, token: String) async throws -> CreatePatientResponse {
        await simulateLatency()
        let user = try authenticate(token)
        if let existing = state.patientReplies[request.clientRequestId],
           let current = state.patients.first(where: { $0.id == existing.id }) {
            return CreatePatientResponse(patient: withAdministrationStats(current), replayed: true)
        }
        let first = request.firstName.trimmingCharacters(in: .whitespacesAndNewlines)
        let last = request.lastName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !request.clientRequestId.isEmpty,
              (1...50).contains(first.count), (1...50).contains(last.count) else {
            throw fail(.invalidRequest, "First and last name are required (up to 50 characters).")
        }
        guard (0...130).contains(request.age) else {
            throw fail(.invalidRequest, "Age must be between 0 and 130.")
        }
        let patient = Patient(id: Self.newId("pat"), firstName: first, lastName: last, age: request.age, sex: request.sex,
                              createdAt: now(), createdByUserId: user.id, administrationCount: 0, lastAdministeredAt: nil)
        state.patients.append(patient)
        state.patientReplies[request.clientRequestId] = patient
        save()
        return CreatePatientResponse(patient: patient, replayed: false)
    }

    func patientDetail(id: String, token: String) async throws -> PatientDetailResponse {
        await simulateLatency()
        _ = try authenticate(token)
        guard let patient = state.patients.first(where: { $0.id == id }) else {
            throw fail(.unknownPatient, "No patient with id \(id).")
        }
        let history = state.administrations.filter { $0.patientId == id }.sorted { $0.administeredAt > $1.administeredAt }
        return PatientDetailResponse(patient: withAdministrationStats(patient), administrations: history)
    }

    // MARK: Summary

    func administrationSummary(token: String) async throws -> AdministrationSummaryResponse {
        await simulateLatency()
        _ = try authenticate(token)
        let available = state.vials.filter { $0.status == .received && !isExpired($0) }.count
        let recent = state.administrations.sorted { $0.administeredAt > $1.administeredAt }.prefix(20)
        return AdministrationSummaryResponse(vialsAvailable: available, recent: Array(recent), generatedAt: now())
    }

    // MARK: Administer

    func administer(_ request: AdministerRequest, token: String) async throws -> AdministerResponse {
        await simulateLatency()
        let user = try authenticate(token)
        let uid = Self.normalize(request.vialUid)
        guard !uid.isEmpty, !request.clientEventId.isEmpty, !request.patientId.isEmpty else {
            throw fail(.invalidRequest, "vialUid, patientId and clientEventId are required.")
        }
        guard VaccineCatalog.isKnown(request.serviceCode) else {
            throw fail(.invalidRequest, "Unknown serviceCode \(request.serviceCode).")
        }
        if var replay = state.administerReplies[request.clientEventId] {
            replay.replayed = true
            return replay
        }
        // Checked before the tag, and not logged as a scan: the request itself is wrong.
        guard state.patients.contains(where: { $0.id == request.patientId }) else {
            throw fail(.unknownPatient, "No patient with id \(request.patientId).")
        }

        guard let index = state.vials.firstIndex(where: { $0.tagUid == uid }) else {
            if state.boxes.contains(where: { $0.tagUid == uid }) {
                throw reject(.wrongKind, "That is a box tag. Scan the vial sticker.", uid: uid, request: request.meta, user: user)
            }
            throw reject(.unknownTag, "Tag \(uid) is not registered.", uid: uid, request: request.meta, user: user)
        }
        let vial = state.vials[index]
        func rejectVial(_ code: RejectionCode, _ message: String) -> APIError {
            reject(code, message, uid: uid, boxId: vial.boxId, vialId: vial.id, request: request.meta, user: user)
        }
        switch vial.status {
        case .void:
            throw rejectVial(.vialVoid, "This vial has been voided.")
        case .administered:
            throw rejectVial(.alreadyAdministered, "This vial has already been used. Scan a new vial.")
        case .ordered, .inTransit:
            let label = state.boxes.first(where: { $0.id == vial.boxId })?.label ?? "its box"
            throw rejectVial(.vialNotReceived, "Receive \(label) before administering its vials.")
        case .received:
            break
        }
        if vial.productCode != request.serviceCode {
            throw rejectVial(.wrongProduct, "This vial is \(VaccineCatalog.name(for: vial.productCode)), not \(VaccineCatalog.name(for: request.serviceCode)).")
        }
        if isExpired(vial) {
            throw rejectVial(.expired, "This vial expired on \(vial.expiresOn).")
        }

        let at = now()
        let administration = Administration(
            id: Self.newId("adm"), vialId: vial.id, vialTagUid: uid, patientId: request.patientId,
            serviceCode: request.serviceCode, nurseUserId: user.id, administeredAt: at, gps: request.gps
        )
        state.vials[index].status = .administered
        state.vials[index].administeredAt = at
        state.vials[index].administeredByUserId = user.id
        state.vials[index].administrationId = administration.id
        state.administrations.append(administration)
        let event = appendEvent(.vialAdministered, uid: uid, boxId: vial.boxId, vialId: vial.id, user: user, meta: request.meta, at: at, reason: nil)
        let reply = AdministerResponse(vial: state.vials[index], administration: administration, event: event, replayed: false)
        state.administerReplies[request.clientEventId] = reply
        save()
        return reply
    }

    private func withAdministrationStats(_ patient: Patient) -> Patient {
        var p = patient
        let mine = state.administrations.filter { $0.patientId == patient.id }
        p.administrationCount = mine.count
        p.lastAdministeredAt = mine.map(\.administeredAt).max()
        return p
    }
}
