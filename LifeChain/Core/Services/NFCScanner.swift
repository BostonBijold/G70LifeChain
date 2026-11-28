import Foundation
@preconcurrency import CoreNFC

enum NFCScanError: Error, Equatable, LocalizedError {
    case unavailable
    case cancelled
    case failed(String)

    var errorDescription: String? {
        switch self {
        case .unavailable: "NFC is not available on this device."
        case .cancelled: "Scan cancelled."
        case .failed(let m): m
        }
    }
}

/// One foreground, user-initiated read of one tag's UID, returned as lowercase hex.
///
/// Ported from Ch'rps `ios/App/App/NfcScanPlugin.swift` without Capacitor. Polls ISO 14443
/// (MIFARE/NTAG) and ISO 15693. FeliCa is deliberately excluded: it needs a separate entitlement,
/// and requesting it without approval fails the whole session.
/// The delegate runs on the main queue, so all state below is only touched on the main thread.
final class NFCScanner: NSObject, NFCTagReaderSessionDelegate, @unchecked Sendable {
    static var isAvailable: Bool { NFCTagReaderSession.readingAvailable }

    private var session: NFCTagReaderSession?
    private var continuation: CheckedContinuation<String, Error>?

    @MainActor
    func scan(prompt: String) async throws -> String {
        guard Self.isAvailable else { throw NFCScanError.unavailable }
        // A second scan while one is open cancels the first.
        finish(.failure(NFCScanError.cancelled))
        session?.invalidate()

        return try await withCheckedThrowingContinuation { cont in
            continuation = cont
            guard let s = NFCTagReaderSession(pollingOption: [.iso14443, .iso15693], delegate: self, queue: .main) else {
                finish(.failure(NFCScanError.failed("Could not start an NFC session.")))
                return
            }
            s.alertMessage = prompt
            session = s
            s.begin()
        }
    }

    private func finish(_ result: Result<String, Error>) {
        guard let cont = continuation else { return }
        continuation = nil
        cont.resume(with: result)
    }

    // MARK: NFCTagReaderSessionDelegate (called on the main queue)

    func tagReaderSessionDidBecomeActive(_ session: NFCTagReaderSession) {}

    func tagReaderSession(_ session: NFCTagReaderSession, didInvalidateWithError error: Error) {
        // Also fires after our own success-path invalidate(); continuation is nil by then.
        if let readerError = error as? NFCReaderError,
           readerError.code == .readerSessionInvalidationErrorUserCanceled
            || readerError.code == .readerSessionInvalidationErrorFirstNDEFTagRead {
            finish(.failure(NFCScanError.cancelled))
        } else {
            let ns = error as NSError
            print("[NFCScanner] invalidated: \(ns.domain) \(ns.code) \(error.localizedDescription)")
            finish(.failure(NFCScanError.failed(error.localizedDescription)))
        }
        if self.session === session { self.session = nil }
    }

    func tagReaderSession(_ session: NFCTagReaderSession, didDetect tags: [NFCTag]) {
        guard let tag = tags.first else {
            session.invalidate(errorMessage: "No tag detected.")
            return
        }
        if tags.count > 1 {
            session.alertMessage = "More than one tag found. Hold the phone near just one."
            session.restartPolling()
            return
        }
        // Read the UID here, so only a String crosses into the completion handler.
        let uid = Self.uidHex(for: tag)
        session.connect(to: tag) { [weak self] error in
            let message = error?.localizedDescription
            DispatchQueue.main.async {
                guard let self, let session = self.session else { return }
                if let message {
                    print("[NFCScanner] connect failed: \(message)")
                    session.invalidate(errorMessage: "Couldn't connect to the tag. Try again.")
                    return
                }
                guard let uid else {
                    session.invalidate(errorMessage: "Couldn't read the tag ID.")
                    return
                }
                session.alertMessage = "Tag read"
                self.finish(.success(uid))
                session.invalidate()
            }
        }
    }

    /// Each NFCTag case exposes its hardware identifier under a different property.
    static func uidHex(for tag: NFCTag) -> String? {
        let data: Data?
        switch tag {
        case .miFare(let t): data = t.identifier
        case .iso15693(let t): data = t.identifier
        case .iso7816(let t): data = t.identifier
        case .feliCa(let t): data = t.currentIDm
        @unknown default: data = nil
        }
        guard let data, !data.isEmpty else { return nil }
        return data.map { String(format: "%02x", $0) }.joined()
    }
}
