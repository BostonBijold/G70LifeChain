import SwiftUI

/// One patient: select a vaccine, verify nurse and patient with a dual photo, scan the vial to administer it,
/// and see the patient's history (with each dose's photos when they are on this phone).
struct PatientAdministerView: View {
    @Environment(AppModel.self) private var model
    @Environment(AdministrationStore.self) private var administration
    @Environment(LocalPhotoStore.self) private var photos
    @Environment(\.dismiss) private var dismiss
    let patientId: String

    @State private var detail: PatientDetailResponse?
    @State private var loadError: String?
    @State private var vaccine: Vaccine?
    @State private var phase: ScanPhase = .idle
    /// Kept so a network failure can be retried with the same clientEventId.
    @State private var pending: AdministerRequest?
    /// The verification the pending request will use up when it succeeds.
    @State private var pendingVerificationId: String?
    @State private var succeeded = false
    @State private var showCamera = false
    @State private var showReferenceCamera = false
    @State private var viewing: PhotoVerification?
    @State private var photoError: String?
    /// Ticks every second so the verification countdown and expiry stay current.
    @State private var now = Date()

    private var patient: Patient? { detail?.patient ?? administration.patient(id: patientId) }
    private var locked: Bool { phase.isWorking || succeeded }
    private var nurseId: String { model.user?.id ?? "" }
    private var verification: PhotoVerification? {
        photos.activeVerification(patientId: patientId, nurseUserId: nurseId, at: now)
    }

    var body: some View {
        Form {
            if let patient {
                Section {
                    HStack(spacing: 14) {
                        Button {
                            showReferenceCamera = true
                        } label: {
                            LocalPhotoThumb(url: photos.patientReferenceURL(patientId), size: 56)
                                .overlay(alignment: .bottomTrailing) {
                                    if photos.patientReferenceURL(patientId) == nil {
                                        Image(systemName: "camera.circle.fill").foregroundStyle(.tint).background(Circle().fill(.background))
                                    }
                                }
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(photos.patientReferenceURL(patientId) == nil ? "Add patient photo" : "Retake patient photo")
                        VStack(alignment: .leading, spacing: 4) {
                            Text(patient.fullName).font(.title2.bold())
                            Text("\(patient.age) years · \(patient.sex.title)").foregroundStyle(.secondary)
                        }
                    }
                    .padding(.vertical, 4)
                }
            }

            Section {
                Picker("Vaccine", selection: $vaccine) {
                    ForEach(VaccineCatalog.all) { Text($0.name).tag(Optional($0)) }
                }
                .pickerStyle(.inline)
                .labelsHidden()
                .disabled(locked)
            } header: {
                Text("Vaccine")
            } footer: {
                Text(vaccine == nil ? "Select the vaccine to give. The scanned vial must contain it." : "The scanned vial must contain the selected vaccine.")
            }

            if !succeeded {
                verificationSection
            }

            Section {
                if succeeded {
                    HStack(spacing: 12) {
                        Button {
                            phase = .idle
                            succeeded = false
                        } label: {
                            Text("Administer another").frame(maxWidth: .infinity, minHeight: 44)
                        }
                        .buttonStyle(.bordered)
                        Button {
                            dismiss()
                        } label: {
                            Text("Done").frame(maxWidth: .infinity, minHeight: 44)
                        }
                        .buttonStyle(.borderedProminent)
                    }
                } else {
                    ScanButton(title: "Scan vial to administer", phase: phase,
                               disabled: vaccine == nil || patient == nil || (verification == nil && pending == nil)) {
                        Task { await scan() }
                    }
                }
            }
            .listRowInsets(EdgeInsets())
            .listRowBackground(Color.clear)

            if case .done(let outcome) = phase {
                Section {
                    ScanResultCard(outcome: outcome)
                    if outcome.retryable, pending != nil {
                        Button("Retry") { Task { await send() } }
                    }
                }
                .listRowInsets(EdgeInsets())
                .listRowBackground(Color.clear)
            }

            Section("History") {
                if let loadError {
                    Label(loadError, systemImage: "exclamationmark.triangle").foregroundStyle(Theme.Palette.warning)
                } else if let detail, detail.administrations.isEmpty {
                    Text("No vaccines given yet").foregroundStyle(.secondary)
                } else if detail == nil {
                    ProgressView()
                }
                ForEach(detail?.administrations ?? []) { adm in
                    HStack(spacing: 12) {
                        if let v = photos.verification(forAdministration: adm.id) {
                            Button { viewing = v } label: { VerificationPairThumb(verification: v, size: 40) }
                                .buttonStyle(.plain)
                        }
                        VStack(alignment: .leading, spacing: 2) {
                            Text(VaccineCatalog.name(for: adm.serviceCode))
                            Text(adm.vialTagUid).font(.caption.monospaced()).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Text(adm.administeredAt, format: .dateTime.month().day().hour().minute())
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
            }
        }
        .navigationTitle(patient?.firstName ?? "Patient")
        .navigationBarTitleDisplayMode(.inline)
        .navigationBarBackButtonHidden(phase.isWorking)
        .task { await load() }
        .task {
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(1))
                now = Date()
            }
        }
        .fullScreenCover(isPresented: $showCamera) {
            DualCaptureView(patientName: patient?.fullName ?? "the patient") { patientJPEG, nurseJPEG, simulated in
                do {
                    try photos.saveVerification(patientJPEG: patientJPEG, nurseJPEG: nurseJPEG, patientId: patientId,
                                                nurseUserId: nurseId, simulated: simulated)
                    now = Date()
                    photoError = nil
                } catch {
                    photoError = "Couldn't save the photos: \(error.localizedDescription)"
                }
            }
        }
        .fullScreenCover(isPresented: $showReferenceCamera) {
            SingleCaptureView(title: "Photo of \(patient?.fullName ?? "the patient")", position: .back) { jpeg in
                do {
                    try photos.setPatientReference(jpeg, patientId: patientId)
                } catch {
                    photoError = "Couldn't save the photo: \(error.localizedDescription)"
                }
            }
        }
        .sheet(item: $viewing) { v in
            VerificationPhotosSheet(verification: v, patientName: patient?.fullName ?? "Patient")
        }
    }

    // MARK: Verification

    @ViewBuilder private var verificationSection: some View {
        Section {
            if let v = verification {
                HStack(spacing: 12) {
                    Button { viewing = v } label: { VerificationPairThumb(verification: v, size: 52) }
                        .buttonStyle(.plain)
                    VStack(alignment: .leading, spacing: 2) {
                        Label("Verified \(v.takenAt.formatted(date: .omitted, time: .shortened))", systemImage: "checkmark.seal.fill")
                            .foregroundStyle(Theme.Palette.success)
                            .font(.subheadline.weight(.semibold))
                        Text("Valid for \(Self.countdown(photos.remaining(v, at: now)))" + (v.simulated ? " · simulated" : ""))
                            .font(.caption).foregroundStyle(.secondary)
                            .monospacedDigit()
                    }
                    Spacer()
                    Button("Retake") {
                        photos.discard(v.id)
                        showCamera = true
                    }
                    .disabled(locked)
                }
            } else {
                Button {
                    showCamera = true
                } label: {
                    Label("Verify nurse and patient", systemImage: "camera.viewfinder")
                        .font(.headline)
                        .frame(maxWidth: .infinity, minHeight: 36, alignment: .leading)
                }
                .disabled(locked || patient == nil)
            }
            if let photoError {
                Label(photoError, systemImage: "exclamationmark.octagon.fill").font(.caption).foregroundStyle(Theme.Palette.danger)
            }
        } header: {
            Text("Verification")
        } footer: {
            Text(verification == nil
                 ? "Right before scanning, take a photo of the patient (rear camera) and yourself (front camera). Valid for 5 minutes. Photos stay on this phone."
                 : "Scan the vial before this expires. A refused scan doesn't need new photos.")
        }
    }

    private static func countdown(_ seconds: TimeInterval) -> String {
        let s = Int(seconds.rounded(.down))
        return String(format: "%d:%02d", s / 60, s % 60)
    }

    // MARK: Actions

    private func load() async {
        do {
            detail = try await administration.detail(patientId: patientId)
            loadError = nil
        } catch {
            loadError = (error as? APIError)?.errorDescription ?? error.localizedDescription
        }
    }

    private func scan() async {
        guard let vaccine, let verification else { return }
        phase = .working("Waiting for tag…")
        do {
            let uid = try await model.readTag(prompt: "Hold the phone near the \(vaccine.name) vial sticker.", purpose: .administerVial)
            phase = .working("Recording…")
            pending = try await administration.makeRequest(vialUid: uid, patientId: patientId, vaccine: vaccine)
            pendingVerificationId = verification.id
            await send()
        } catch NFCScanError.cancelled {
            phase = .idle
        } catch {
            phase = .done(.failure(error))
        }
    }

    private func send() async {
        guard let request = pending else { return }
        phase = .working("Recording…")
        do {
            let r = try await administration.send(request)
            if let id = pendingVerificationId {
                photos.markUsed(id, administrationId: r.administration.id)
            }
            pending = nil
            pendingVerificationId = nil
            succeeded = true
            phase = .done(ScanOutcome(
                success: true,
                title: "Administered",
                detail: "\(VaccineCatalog.name(for: r.administration.serviceCode)) to \(patient?.fullName ?? "patient"). "
                    + "Vial \(r.vial.tagUid), lot \(r.vial.lotNumber)." + (r.replayed ? " (already recorded)" : "")
            ))
            await load()
        } catch {
            let outcome = ScanOutcome.failure(error)
            if !outcome.retryable {
                pending = nil
                pendingVerificationId = nil
            }
            phase = .done(outcome)
        }
    }
}
