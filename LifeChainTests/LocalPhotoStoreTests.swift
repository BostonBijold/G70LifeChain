import UIKit
import XCTest
@testable import LifeChain

/// Local photo storage rules (lifechain-poc.md, "Photo verification").
@MainActor
final class LocalPhotoStoreTests: XCTestCase {
    private var directory: URL!
    private var clock = Date(timeIntervalSince1970: 1_800_000_000)
    private var store: LocalPhotoStore!
    private let jpeg = PhotoProcessing.placeholder(title: "Test", systemImage: "person.fill", color: .gray, size: CGSize(width: 90, height: 120))

    override func setUp() async throws {
        directory = FileManager.default.temporaryDirectory.appending(path: "photos-\(UUID().uuidString)")
        store = makeStore()
    }

    override func tearDown() async throws {
        try? FileManager.default.removeItem(at: directory)
    }

    private func makeStore() -> LocalPhotoStore {
        LocalPhotoStore(directory: directory, now: { [unowned self] in self.clock })
    }

    private func verify(patient: String = "pat_demo1", nurse: String = "user_nurse") throws -> PhotoVerification {
        try store.saveVerification(patientJPEG: jpeg, nurseJPEG: jpeg, patientId: patient, nurseUserId: nurse, simulated: false)
    }

    private func exists(_ file: String) -> Bool {
        FileManager.default.fileExists(atPath: store.url(for: file).path)
    }

    func testVerificationIsActiveForFiveMinutesOnly() throws {
        let v = try verify()
        XCTAssertTrue(exists(v.patientPhoto) && exists(v.nursePhoto))
        XCTAssertEqual(store.activeVerification(patientId: "pat_demo1", nurseUserId: "user_nurse")?.id, v.id)
        XCTAssertEqual(store.remaining(v), 300)

        clock += 299
        XCTAssertNotNil(store.activeVerification(patientId: "pat_demo1", nurseUserId: "user_nurse"))
        clock += 2
        XCTAssertNil(store.activeVerification(patientId: "pat_demo1", nurseUserId: "user_nurse"), "expired after 5 minutes")
        XCTAssertEqual(store.remaining(v), 0)
    }

    func testVerificationIsOnlyForThatPatientAndNurse() throws {
        _ = try verify()
        XCTAssertNil(store.activeVerification(patientId: "pat_demo2", nurseUserId: "user_nurse"))
        XCTAssertNil(store.activeVerification(patientId: "pat_demo1", nurseUserId: "user_other"))
    }

    func testUsedVerificationIsLinkedAndCannotBeReused() throws {
        let v = try verify()
        store.markUsed(v.id, administrationId: "adm_1")
        XCTAssertNil(store.activeVerification(patientId: "pat_demo1", nurseUserId: "user_nurse"))
        let linked = try XCTUnwrap(store.verification(forAdministration: "adm_1"))
        XCTAssertEqual(linked.id, v.id)
        XCTAssertTrue(linked.isUsed)

        // Used photos are kept long after the 5-minute window.
        clock += 86_400
        _ = try verify()
        XCTAssertTrue(exists(v.patientPhoto), "photos of a used verification are never pruned")
    }

    func testNewVerificationReplacesUnusedOneAndPrunesExpired() throws {
        let first = try verify()
        let second = try verify()
        XCTAssertFalse(exists(first.patientPhoto), "retake replaces the unused verification")
        XCTAssertEqual(store.activeVerification(patientId: "pat_demo1", nurseUserId: "user_nurse")?.id, second.id)

        let other = try verify(patient: "pat_demo2")
        clock += 600
        _ = try verify(patient: "pat_demo3")
        XCTAssertFalse(exists(other.nursePhoto), "expired unused verifications are pruned")
        XCTAssertEqual(store.index.verifications.map(\.patientId), ["pat_demo3"])
    }

    func testDiscardDeletesOnlyUnused() throws {
        let used = try verify()
        store.markUsed(used.id, administrationId: "adm_1")
        store.discard(used.id)
        XCTAssertNotNil(store.verification(forAdministration: "adm_1"))

        let unused = try verify()
        store.discard(unused.id)
        XCTAssertNil(store.activeVerification(patientId: "pat_demo1", nurseUserId: "user_nurse"))
        XCTAssertFalse(exists(unused.patientPhoto))
    }

    func testReferencePhotosReplaceTheOldFile() throws {
        XCTAssertNil(store.patientReferenceURL("pat_demo1"))
        try store.setPatientReference(jpeg, patientId: "pat_demo1")
        let first = try XCTUnwrap(store.patientReferenceURL("pat_demo1"))
        try store.setPatientReference(jpeg, patientId: "pat_demo1")
        let second = try XCTUnwrap(store.patientReferenceURL("pat_demo1"))
        XCTAssertNotEqual(first, second)
        XCTAssertFalse(FileManager.default.fileExists(atPath: first.path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: second.path))

        try store.setNurseReference(jpeg, userId: "user_nurse")
        XCTAssertNotNil(store.nurseReferenceURL("user_nurse"))
        XCTAssertNil(store.nurseReferenceURL("user_other"))
    }

    func testIndexSurvivesRelaunch() throws {
        let v = try verify()
        store.markUsed(v.id, administrationId: "adm_9")
        try store.setNurseReference(jpeg, userId: "user_nurse")
        let reopened = makeStore()
        XCTAssertEqual(reopened.verification(forAdministration: "adm_9")?.id, v.id)
        XCTAssertNotNil(reopened.nurseReferenceURL("user_nurse"))
    }

    func testClearAllDeletesEverything() throws {
        _ = try verify()
        try store.setPatientReference(jpeg, patientId: "pat_demo1")
        store.clearAll()
        XCTAssertEqual(store.index, LocalPhotoStore.Index())
        let files = try FileManager.default.contentsOfDirectory(atPath: directory.path)
        XCTAssertTrue(files.isEmpty, "\(files)")
    }

    func testDirectoryIsExcludedFromBackup() throws {
        let values = try directory.resourceValues(forKeys: [.isExcludedFromBackupKey])
        XCTAssertEqual(values.isExcludedFromBackup, true)
    }
}

final class PhotoProcessingTests: XCTestCase {
    func testPrepareShrinksToMaxDimensionAsJPEG() throws {
        let big = PhotoProcessing.placeholder(title: "Big", systemImage: "person.fill", color: .gray, size: CGSize(width: 3000, height: 4000))
        let prepared = try XCTUnwrap(PhotoProcessing.prepare(big))
        let image = try XCTUnwrap(UIImage(data: prepared))
        XCTAssertEqual(max(image.size.width, image.size.height), 1600)
        XCTAssertEqual(Array(prepared.prefix(2)), [0xFF, 0xD8], "JPEG")
        XCTAssertLessThan(prepared.count, 600_000)
    }

    func testPrepareKeepsSmallImagesAtTheirSize() throws {
        let small = PhotoProcessing.placeholder(title: "Small", systemImage: "person.fill", color: .gray, size: CGSize(width: 300, height: 400))
        let image = try XCTUnwrap(UIImage(data: try XCTUnwrap(PhotoProcessing.prepare(small))))
        XCTAssertEqual(image.size, CGSize(width: 300, height: 400))
    }

    func testPlaceholderHasNoFace() async {
        let placeholder = PhotoProcessing.placeholder(title: "Patient", systemImage: "person.fill", color: .systemTeal)
        let faces = await PhotoProcessing.faceCount(in: placeholder)
        XCTAssertEqual(faces, 0)
    }

    func testFaceCountOfGarbageIsZero() async {
        let faces = await PhotoProcessing.faceCount(in: Data("not an image".utf8))
        XCTAssertEqual(faces, 0)
    }
}
