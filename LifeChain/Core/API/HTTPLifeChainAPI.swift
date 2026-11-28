import Foundation

/// Live client for the G70 routes at `<baseURL>/<action>`, e.g. `https://g70.example.app/api/lifechain/shipments/receive`.
struct HTTPLifeChainAPI: LifeChainAPI {
    let baseURL: URL
    var session: URLSession = .shared

    func login(_ request: LoginRequest) async throws -> LoginResponse {
        try await send("POST", "auth/login", body: request, token: nil)
    }

    func inventory(token: String) async throws -> InventoryResponse {
        try await send("GET", "shipments/inventory", body: Optional<LoginRequest>.none, token: token)
    }

    func shipBox(_ request: BoxScanRequest, token: String) async throws -> BoxScanResponse {
        try await send("POST", "shipments/ship", body: request, token: token)
    }

    func receiveBox(_ request: BoxScanRequest, token: String) async throws -> BoxScanResponse {
        try await send("POST", "shipments/receive", body: request, token: token)
    }

    func assignBoxTag(_ request: TagAssignRequest, token: String) async throws -> BoxTagResponse {
        try await send("POST", "shipments/tags/box", body: request, token: token)
    }

    func addVialTag(_ request: TagAssignRequest, token: String) async throws -> VialTagResponse {
        try await send("POST", "shipments/tags/vial", body: request, token: token)
    }

    func administrationSummary(token: String) async throws -> AdministrationSummaryResponse {
        try await send("GET", "administration/summary", body: Optional<LoginRequest>.none, token: token)
    }

    func patients(token: String) async throws -> PatientsResponse {
        try await send("GET", "administration/patients", body: Optional<LoginRequest>.none, token: token)
    }

    func createPatient(_ request: CreatePatientRequest, token: String) async throws -> CreatePatientResponse {
        try await send("POST", "administration/patients", body: request, token: token)
    }

    func patientDetail(id: String, token: String) async throws -> PatientDetailResponse {
        let safe = id.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? id
        return try await send("GET", "administration/patients/\(safe)", body: Optional<LoginRequest>.none, token: token)
    }

    func administer(_ request: AdministerRequest, token: String) async throws -> AdministerResponse {
        try await send("POST", "administration/administer", body: request, token: token)
    }

    func stock(token: String) async throws -> StockResponse {
        try await send("GET", "stock", body: Optional<LoginRequest>.none, token: token)
    }

    func recentEvents(limit: Int, token: String) async throws -> EventsResponse {
        try await send("GET", "events?limit=\(limit)", body: Optional<LoginRequest>.none, token: token)
    }

    private func send<Body: Encodable, Response: Decodable>(
        _ method: String, _ path: String, body: Body?, token: String?
    ) async throws -> Response {
        guard let url = URL(string: path, relativeTo: baseURL.appendingSlash()) else {
            throw APIError.misconfigured("Bad API URL")
        }
        var req = URLRequest(url: url, timeoutInterval: 20)
        req.httpMethod = method
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        if let token { req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization") }
        if let body {
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
            req.httpBody = try JSONCoding.encoder().encode(body)
        }

        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.data(for: req)
        } catch {
            throw APIError.network(error.localizedDescription)
        }
        guard let http = response as? HTTPURLResponse else { throw APIError.badStatus(0) }

        if (200..<300).contains(http.statusCode) {
            do {
                return try JSONCoding.decoder().decode(Response.self, from: data)
            } catch {
                throw APIError.decoding(String(describing: error))
            }
        }
        if let err = try? JSONCoding.decoder().decode(APIErrorBody.self, from: data) {
            throw APIError.rejected(code: err.error.code, message: err.error.message, httpStatus: http.statusCode)
        }
        throw APIError.badStatus(http.statusCode)
    }
}

private extension URL {
    /// `URL(string:relativeTo:)` drops the last path segment unless the base ends in "/".
    func appendingSlash() -> URL {
        absoluteString.hasSuffix("/") ? self : URL(string: absoluteString + "/") ?? self
    }
}
