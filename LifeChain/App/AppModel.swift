import Foundation
import Observation

/// Shared app state: settings, session, the activity log, and the plumbing both features use
/// (authenticated API calls, tag reading, GPS). Feature state lives in `shipments` and `administration`.
@MainActor
@Observable
final class AppModel {
    enum ServerMode: String, CaseIterable, Identifiable {
        case mock, live
        var id: String { rawValue }
        var title: String { self == .mock ? "Mock (in app)" : "Live (G70)" }
    }

    // MARK: Settings (persisted in UserDefaults)

    var serverMode: ServerMode {
        didSet {
            guard serverMode != oldValue else { return }
            defaults.set(serverMode.rawValue, forKey: Keys.serverMode)
            signOut()
        }
    }

    var liveBaseURL: String {
        didSet {
            guard liveBaseURL != oldValue else { return }
            defaults.set(liveBaseURL, forKey: Keys.liveBaseURL)
            if serverMode == .live { signOut() }
        }
    }

    var forceManualEntry: Bool {
        didSet { defaults.set(forceManualEntry, forKey: Keys.forceManual) }
    }

    /// Settings opens as a sheet from the gear button in the top-right corner of every screen.
    var showSettings = false

    // MARK: Session, activity, features

    private(set) var user: User?
    private var token: String?
    private(set) var events: [ScanEvent] = []
    private(set) var activityError: String?

    let shipments = ShipmentsStore()
    let administration = AdministrationStore()
    /// Verification and reference photos, stored on this phone only.
    let photos: LocalPhotoStore
    let tagReader = TagReader()
    let location = LocationProvider()

    private let defaults: UserDefaults
    private let keychain = Keychain(service: "com.bostonbijold.g70lifecycle")

    private enum Keys {
        static let serverMode = "serverMode"
        static let liveBaseURL = "liveBaseURL"
        static let forceManual = "forceManualEntry"
        static let user = "sessionUser"
        static let token = "sessionToken"
        static let sessionVersion = "sessionVersion"
    }

    /// Bumped when the saved `User` gains data only login returns. An older saved session is dropped, so the
    /// person signs in once more. 2: `clinic`, for the header.
    private static let sessionVersion = 2

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        photos = LocalPhotoStore()
        serverMode = ServerMode(rawValue: defaults.string(forKey: Keys.serverMode) ?? "") ?? .mock
        liveBaseURL = defaults.string(forKey: Keys.liveBaseURL) ?? ""
        forceManualEntry = defaults.bool(forKey: Keys.forceManual)
        if ProcessInfo.processInfo.arguments.contains("-uiTestReset") {
            photos.clearAll()
            serverMode = .mock
            forceManualEntry = true
            keychain.delete(Keys.token)
            defaults.removeObject(forKey: Keys.user)
        }
        if defaults.integer(forKey: Keys.sessionVersion) < Self.sessionVersion {
            keychain.delete(Keys.token)
            defaults.removeObject(forKey: Keys.user)
        }
        if let data = defaults.data(forKey: Keys.user),
           let saved = try? JSONCoding.decoder().decode(User.self, from: data),
           let savedToken = keychain.read(Keys.token) {
            user = saved
            token = savedToken
        }
        shipments.app = self
        administration.app = self
    }

    var isMock: Bool { serverMode == .mock }

    var api: any LifeChainAPI {
        get throws {
            switch serverMode {
            case .mock:
                return MockLifeChainAPI.shared
            case .live:
                let trimmed = liveBaseURL.trimmingCharacters(in: .whitespaces)
                guard let url = URL(string: trimmed), url.scheme == "https" || url.scheme == "http", url.host() != nil else {
                    throw APIError.misconfigured("Set the live API URL in Settings, e.g. https://<g70-host>/api/lifechain")
                }
                return HTTPLifeChainAPI(baseURL: url)
            }
        }
    }

    // MARK: Session

    func signIn(email: String, password: String) async throws {
        let response = try await api.login(LoginRequest(email: email, password: password))
        token = response.token
        user = response.user
        keychain.write(Keys.token, response.token)
        defaults.set(try? JSONCoding.encoder().encode(response.user), forKey: Keys.user)
        defaults.set(Self.sessionVersion, forKey: Keys.sessionVersion)
        location.requestPermission()
    }

    func signOut() {
        token = nil
        user = nil
        events = []
        activityError = nil
        shipments.clear()
        administration.clear()
        keychain.delete(Keys.token)
        defaults.removeObject(forKey: Keys.user)
    }

    /// Runs an authenticated call; a 401 signs the person out.
    func authed<T>(_ call: (any LifeChainAPI, String) async throws -> T) async throws -> T {
        guard let token else {
            throw APIError.rejected(code: RejectionCode.unauthorized.rawValue, message: "Sign in again.", httpStatus: 401)
        }
        do {
            return try await call(try api, token)
        } catch let error as APIError where error.isUnauthorized {
            signOut()
            throw error
        }
    }

    // MARK: Activity (shared scan log)

    func refreshActivity() async {
        guard user != nil else { return }
        do {
            events = try await authed { try await $0.recentEvents(limit: 50, token: $1).events }
            activityError = nil
        } catch {
            activityError = (error as? APIError)?.errorDescription ?? error.localizedDescription
        }
    }

    func refreshAll() async {
        async let a: Void = shipments.refresh()
        async let b: Void = administration.refresh()
        async let c: Void = refreshActivity()
        _ = await (a, b, c)
    }

    // MARK: Scanning plumbing

    /// `purpose` narrows the demo-tag suggestions in the manual-entry sheet (mock mode only).
    func readTag(prompt: String, purpose: MockLifeChainAPI.DemoTag.Purpose? = nil) async throws -> String {
        let suggestions = isMock ? await MockLifeChainAPI.shared.demoTags(for: purpose) : []
        return try await tagReader.read(prompt: prompt, forceManual: forceManualEntry, suggestions: suggestions)
    }

    /// A new idempotency key, the device time and a GPS fix, for one scan action.
    func scanMeta() async -> RequestMeta {
        RequestMeta(clientEventId: UUID().uuidString, clientAt: Date(), gps: await location.currentPoint())
    }
}
