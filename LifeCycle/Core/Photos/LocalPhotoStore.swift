import Foundation
import Observation

/// One dual-photo verification: the patient (rear camera) and the nurse (front camera), taken together
/// right before a vial scan. Unused verifications expire after `LocalPhotoStore.validity`; a successful
/// administration uses one up and links it to the administration.
struct PhotoVerification: Codable, Sendable, Equatable, Identifiable {
    let id: String
    let patientId: String
    let nurseUserId: String
    let takenAt: Date
    /// File names inside the store's directory.
    let patientPhoto: String
    let nursePhoto: String
    /// Placeholder images from the simulated camera (simulator, UI tests).
    let simulated: Bool
    var administrationId: String?
    var usedAt: Date?

    var isUsed: Bool { usedAt != nil }
}

/// Proof-of-concept photo storage **on this phone only** (lifecycle-poc.md, "Photo verification").
///
/// Photos are JPEG files in Application Support/Photos, written with complete file protection (unreadable while
/// the phone is locked) and excluded from iCloud backup. An index file links verifications to administrations
/// and holds patient and nurse reference photos (for face matching later). The server never sees these photos.
@MainActor
@Observable
final class LocalPhotoStore {
    struct Index: Codable, Sendable, Equatable {
        var verifications: [PhotoVerification] = []
        /// patientId / userId → file name.
        var patientReferences: [String: String] = [:]
        var nurseReferences: [String: String] = [:]
    }

    /// How long a verification can be used after it is taken.
    static let validity: TimeInterval = 5 * 60

    private(set) var index: Index
    let directory: URL
    @ObservationIgnored private let now: () -> Date

    nonisolated static var defaultDirectory: URL {
        URL.applicationSupportDirectory.appending(path: "Photos", directoryHint: .isDirectory)
    }

    init(directory: URL = LocalPhotoStore.defaultDirectory, now: @escaping () -> Date = { Date() }) {
        self.directory = directory
        self.now = now
        Self.prepare(directory)
        if let data = try? Data(contentsOf: directory.appending(path: Self.indexName)),
           let saved = try? JSONCoding.decoder().decode(Index.self, from: data) {
            index = saved
        } else {
            index = Index()
        }
    }

    // MARK: Verifications

    /// Saves a new verification. Replaces any unused one for the same patient and nurse, and prunes expired unused ones.
    @discardableResult
    func saveVerification(patientJPEG: Data, nurseJPEG: Data, patientId: String, nurseUserId: String,
                          simulated: Bool) throws -> PhotoVerification {
        let id = Self.newId("ver")
        let patientFile = "\(id)-patient.jpg"
        let nurseFile = "\(id)-nurse.jpg"
        try write(patientJPEG, named: patientFile)
        try write(nurseJPEG, named: nurseFile)

        let at = now()
        let stale = index.verifications.filter { v in
            !v.isUsed && ((v.patientId == patientId && v.nurseUserId == nurseUserId)
                          || at.timeIntervalSince(v.takenAt) > Self.validity)
        }
        for v in stale { deleteFiles(of: v) }
        index.verifications.removeAll { v in stale.contains { $0.id == v.id } }

        let verification = PhotoVerification(id: id, patientId: patientId, nurseUserId: nurseUserId, takenAt: at,
                                             patientPhoto: patientFile, nursePhoto: nurseFile, simulated: simulated)
        index.verifications.append(verification)
        saveIndex()
        return verification
    }

    /// The unused verification for this patient and nurse taken within `validity`, if any.
    func activeVerification(patientId: String, nurseUserId: String, at date: Date? = nil) -> PhotoVerification? {
        let at = date ?? now()
        return index.verifications.last { v in
            !v.isUsed && v.patientId == patientId && v.nurseUserId == nurseUserId
                && at.timeIntervalSince(v.takenAt) <= Self.validity && at >= v.takenAt
        }
    }

    /// Seconds left before `verification` expires (0 if expired).
    func remaining(_ verification: PhotoVerification, at date: Date? = nil) -> TimeInterval {
        max(0, Self.validity - (date ?? now()).timeIntervalSince(verification.takenAt))
    }

    /// Links a verification to the administration it was used for. It can't be used again.
    func markUsed(_ verificationId: String, administrationId: String) {
        guard let i = index.verifications.firstIndex(where: { $0.id == verificationId }) else { return }
        index.verifications[i].administrationId = administrationId
        index.verifications[i].usedAt = now()
        saveIndex()
    }

    /// Throws away an unused verification (Retake).
    func discard(_ verificationId: String) {
        guard let v = index.verifications.first(where: { $0.id == verificationId }), !v.isUsed else { return }
        deleteFiles(of: v)
        index.verifications.removeAll { $0.id == verificationId }
        saveIndex()
    }

    func verification(forAdministration administrationId: String) -> PhotoVerification? {
        index.verifications.first { $0.administrationId == administrationId }
    }

    // MARK: Reference photos (for face matching later)

    func setPatientReference(_ jpeg: Data, patientId: String) throws {
        index.patientReferences[patientId] = try replaceReference(jpeg, old: index.patientReferences[patientId], prefix: "ref-patient")
        saveIndex()
    }

    func setNurseReference(_ jpeg: Data, userId: String) throws {
        index.nurseReferences[userId] = try replaceReference(jpeg, old: index.nurseReferences[userId], prefix: "ref-nurse")
        saveIndex()
    }

    func patientReferenceURL(_ patientId: String) -> URL? {
        index.patientReferences[patientId].map(url(for:))
    }

    func nurseReferenceURL(_ userId: String) -> URL? {
        index.nurseReferences[userId].map(url(for:))
    }

    // MARK: Files

    func url(for fileName: String) -> URL {
        directory.appending(path: fileName)
    }

    /// Deletes every photo and the index (Reset demo data, UI tests).
    func clearAll() {
        try? FileManager.default.removeItem(at: directory)
        Self.prepare(directory)
        index = Index()
        ThumbnailCache.shared.removeAll()
    }

    private func replaceReference(_ jpeg: Data, old: String?, prefix: String) throws -> String {
        let name = "\(Self.newId(prefix)).jpg"
        try write(jpeg, named: name)
        if let old { try? FileManager.default.removeItem(at: url(for: old)) }
        return name
    }

    private func deleteFiles(of v: PhotoVerification) {
        try? FileManager.default.removeItem(at: url(for: v.patientPhoto))
        try? FileManager.default.removeItem(at: url(for: v.nursePhoto))
    }

    private func write(_ data: Data, named name: String) throws {
        try data.write(to: url(for: name), options: [.atomic, .completeFileProtection])
    }

    private func saveIndex() {
        do {
            try write(try JSONCoding.encoder().encode(index), named: Self.indexName)
        } catch {
            print("[LocalPhotoStore] index save failed: \(error)")
        }
    }

    private static let indexName = "index.json"

    private static func prepare(_ directory: URL) {
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        var dir = directory
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try? dir.setResourceValues(values)
    }

    private static func newId(_ prefix: String) -> String {
        "\(prefix)_\(UUID().uuidString.prefix(8).lowercased())"
    }
}
