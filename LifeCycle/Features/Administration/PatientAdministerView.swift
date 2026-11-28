import SwiftUI

/// One patient: select a vaccine, scan the vial to administer it, and see the patient's history.
struct PatientAdministerView: View {
    @Environment(AppModel.self) private var model
    @Environment(AdministrationStore.self) private var administration
    @Environment(\.dismiss) private var dismiss
    let patientId: String

    @State private var detail: PatientDetailResponse?
    @State private var loadError: String?
    @State private var vaccine: Vaccine?
    @State private var phase: ScanPhase = .idle
    /// Kept so a network failure can be retried with the same clientEventId.
    @State private var pending: AdministerRequest?
    @State private var succeeded = false

    private var patient: Patient? { detail?.patient ?? administration.patient(id: patientId) }
    private var locked: Bool { phase.isWorking || succeeded }

    var body: some View {
        Form {
            if let patient {
                Section {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(patient.fullName).font(.title2.bold())
                        Text("\(patient.age) years · \(patient.sex.title)").foregroundStyle(.secondary)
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
                    ScanButton(title: "Scan vial to administer", phase: phase, disabled: vaccine == nil || patient == nil) {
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
                    Label(loadError, systemImage: "exclamationmark.triangle").foregroundStyle(.orange)
                } else if let detail, detail.administrations.isEmpty {
                    Text("No vaccines given yet").foregroundStyle(.secondary)
                } else if detail == nil {
                    ProgressView()
                }
                ForEach(detail?.administrations ?? []) { adm in
                    HStack {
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
    }

    private func load() async {
        do {
            detail = try await administration.detail(patientId: patientId)
            loadError = nil
        } catch {
            loadError = (error as? APIError)?.errorDescription ?? error.localizedDescription
        }
    }

    private func scan() async {
        guard let vaccine else { return }
        phase = .working("Waiting for tag…")
        do {
            let uid = try await model.readTag(prompt: "Hold the phone near the \(vaccine.name) vial sticker.", purpose: .administerVial)
            phase = .working("Recording…")
            pending = try await administration.makeRequest(vialUid: uid, patientId: patientId, vaccine: vaccine)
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
            pending = nil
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
            if !outcome.retryable { pending = nil }
            phase = .done(outcome)
        }
    }
}
