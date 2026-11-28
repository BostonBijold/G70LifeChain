import Foundation
import Observation

/// Administration feature: the patient list, intake, and administering vaccines. Independent of Shipments:
/// it reads its own summary from the server rather than the shipments inventory.
@MainActor
@Observable
final class AdministrationStore {
    @ObservationIgnored weak var app: AppModel?

    private(set) var patients: [Patient] = []
    private(set) var vialsAvailable: Int?
    private(set) var error: String?
    private(set) var isRefreshing = false

    func refresh() async {
        guard let app, app.user != nil else { return }
        isRefreshing = true
        defer { isRefreshing = false }
        do {
            async let list = app.authed { try await $0.patients(token: $1) }
            async let summary = app.authed { try await $0.administrationSummary(token: $1) }
            patients = try await list.patients
            vialsAvailable = try await summary.vialsAvailable
            error = nil
        } catch {
            self.error = (error as? APIError)?.errorDescription ?? error.localizedDescription
        }
    }

    func patient(id: String) -> Patient? {
        patients.first { $0.id == id }
    }

    /// Creates a patient. Pass the same `clientRequestId` when retrying so a retry can't create a duplicate.
    func createPatient(_ request: CreatePatientRequest) async throws -> Patient {
        guard let app else { throw APIError.misconfigured("App not ready") }
        let response = try await app.authed { try await $0.createPatient(request, token: $1) }
        await refresh()
        return response.patient
    }

    func detail(patientId: String) async throws -> PatientDetailResponse {
        guard let app else { throw APIError.misconfigured("App not ready") }
        return try await app.authed { try await $0.patientDetail(id: patientId, token: $1) }
    }

    func makeRequest(vialUid: String, patientId: String, vaccine: Vaccine) async throws -> AdministerRequest {
        guard let app else { throw APIError.misconfigured("App not ready") }
        let meta = await app.scanMeta()
        return AdministerRequest(clientEventId: meta.clientEventId, clientAt: meta.clientAt, vialUid: vialUid,
                                 patientId: patientId, serviceCode: vaccine.code, gps: meta.gps)
    }

    func send(_ request: AdministerRequest) async throws -> AdministerResponse {
        guard let app else { throw APIError.misconfigured("App not ready") }
        defer { Task { await refresh(); await app.refreshActivity() } }
        return try await app.authed { try await $0.administer(request, token: $1) }
    }

    func clear() {
        patients = []
        vialsAvailable = nil
        error = nil
    }
}
