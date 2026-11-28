import Foundation
import Observation

/// Reads a tag UID with Core NFC, or with a manual-entry sheet when NFC is unavailable
/// (simulator) or forced in Settings. Returns a normalized lowercase hex UID.
@MainActor
@Observable
final class TagReader {
    struct ManualPrompt: Identifiable {
        let id = UUID()
        let title: String
        let suggestions: [MockLifeCycleAPI.DemoTag]
    }

    /// Drives the manual-entry sheet (attached in RootView).
    var manualPrompt: ManualPrompt?

    private let scanner = NFCScanner()
    private var manualContinuation: CheckedContinuation<String?, Never>?

    var nfcAvailable: Bool { NFCScanner.isAvailable }

    /// Throws `NFCScanError.cancelled` if the person cancels.
    func read(prompt: String, forceManual: Bool, suggestions: [MockLifeCycleAPI.DemoTag] = []) async throws -> String {
        if nfcAvailable && !forceManual {
            return try await scanner.scan(prompt: prompt)
        }
        cancelManual()
        let uid: String? = await withCheckedContinuation { cont in
            manualContinuation = cont
            manualPrompt = ManualPrompt(title: prompt, suggestions: suggestions)
        }
        guard let uid, !uid.isEmpty else { throw NFCScanError.cancelled }
        return uid
    }

    func submitManual(_ raw: String) {
        let uid = MockLifeCycleAPI.normalize(raw)
        manualPrompt = nil
        manualContinuation?.resume(returning: uid)
        manualContinuation = nil
    }

    func cancelManual() {
        manualPrompt = nil
        manualContinuation?.resume(returning: nil)
        manualContinuation = nil
    }
}
