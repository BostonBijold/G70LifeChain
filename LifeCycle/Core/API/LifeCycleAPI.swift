import Foundation

// The /api/lifecycle/* contract, split by feature so Shipments and Administration stay independent.
// `HTTPLifeCycleAPI` talks to G70; `MockLifeCycleAPI` is the in-app reference server.

/// `POST auth/login`
protocol AuthAPI: Sendable {
    func login(_ request: LoginRequest) async throws -> LoginResponse
}

/// `GET shipments/inventory`, `POST shipments/ship`, `POST shipments/receive`,
/// `POST shipments/tags/box`, `POST shipments/tags/vial`
protocol ShipmentsAPI: Sendable {
    func inventory(token: String) async throws -> InventoryResponse
    func shipBox(_ request: BoxScanRequest, token: String) async throws -> BoxScanResponse
    func receiveBox(_ request: BoxScanRequest, token: String) async throws -> BoxScanResponse
    func assignBoxTag(_ request: TagAssignRequest, token: String) async throws -> BoxTagResponse
    func addVialTag(_ request: TagAssignRequest, token: String) async throws -> VialTagResponse
}

/// `GET administration/summary`, `GET/POST administration/patients`, `GET administration/patients/:id`,
/// `POST administration/administer`
protocol AdministrationAPI: Sendable {
    func patients(token: String) async throws -> PatientsResponse
    func createPatient(_ request: CreatePatientRequest, token: String) async throws -> CreatePatientResponse
    func patientDetail(id: String, token: String) async throws -> PatientDetailResponse
    func administrationSummary(token: String) async throws -> AdministrationSummaryResponse
    func administer(_ request: AdministerRequest, token: String) async throws -> AdministerResponse
}

/// `GET stock` — delivered medication on hand, by product (Inventory tab).
protocol StockAPI: Sendable {
    func stock(token: String) async throws -> StockResponse
}

/// `GET events` — the shared scan log for both features.
protocol ActivityAPI: Sendable {
    func recentEvents(limit: Int, token: String) async throws -> EventsResponse
}

typealias LifeCycleAPI = AuthAPI & ShipmentsAPI & AdministrationAPI & StockAPI & ActivityAPI
