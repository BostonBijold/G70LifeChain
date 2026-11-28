import SwiftUI

/// Navigation value for a patient's administer screen.
struct PatientRoute: Hashable {
    let id: String
}

/// Administer tab: pick a patient (or add one), then select a vaccine and scan the vial.
struct AdministrationView: View {
    @Environment(AppModel.self) private var model
    @Environment(AdministrationStore.self) private var administration
    @Environment(LocalPhotoStore.self) private var photos
    @State private var path: [PatientRoute] = []
    @State private var search = ""
    @State private var showNewPatient = false
    @State private var showSelfie = false

    private var filtered: [Patient] {
        let q = search.trimmingCharacters(in: .whitespaces).lowercased()
        guard !q.isEmpty else { return administration.patients }
        return administration.patients.filter { $0.fullName.lowercased().contains(q) }
    }

    var body: some View {
        NavigationStack(path: $path) {
            List {
                Section {
                    LabeledContent("Vials available", value: administration.vialsAvailable.map(String.init) ?? "–")
                    if let error = administration.error {
                        Label(error, systemImage: "exclamationmark.triangle").foregroundStyle(.orange)
                    }
                }

                if let userId = model.user?.id, photos.nurseReferenceURL(userId) == nil {
                    Section {
                        Button {
                            showSelfie = true
                        } label: {
                            Label("Add your reference photo", systemImage: "person.crop.square.badge.camera")
                        }
                    } footer: {
                        Text("A photo of you for matching later. Stored on this phone only.")
                    }
                }

                Section {
                    Button {
                        showNewPatient = true
                    } label: {
                        Label("New patient", systemImage: "person.badge.plus").font(.headline)
                    }
                }

                Section("Patients") {
                    if filtered.isEmpty {
                        Text(search.isEmpty ? "No patients yet" : "No matches").foregroundStyle(.secondary)
                    }
                    ForEach(filtered) { patient in
                        NavigationLink(value: PatientRoute(id: patient.id)) {
                            PatientRow(patient: patient)
                        }
                    }
                }
            }
            .navigationTitle("Administer")
            .searchable(text: $search, prompt: "Search patients")
            .navigationDestination(for: PatientRoute.self) { route in
                PatientAdministerView(patientId: route.id)
            }
            .toolbar {
                if model.isMock {
                    ToolbarItem(placement: .topBarLeading) { MockBadge() }
                }
                ToolbarItemGroup(placement: .topBarTrailing) {
                    if administration.isRefreshing { ProgressView() }
                    SettingsButton()
                }
            }
            .fullScreenCover(isPresented: $showSelfie) {
                SingleCaptureView(title: "Your reference photo", position: .front) { jpeg in
                    if let userId = model.user?.id { try? photos.setNurseReference(jpeg, userId: userId) }
                }
            }
            .sheet(isPresented: $showNewPatient) {
                NewPatientView { patient in
                    showNewPatient = false
                    path.append(PatientRoute(id: patient.id))
                }
            }
            .refreshable { await administration.refresh() }
            .task { await administration.refresh() }
        }
    }
}

struct PatientRow: View {
    let patient: Patient

    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(patient.fullName).font(.headline)
                Text("\(patient.age) · \(patient.sex.title)").font(.subheadline).foregroundStyle(.secondary)
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 2) {
                if patient.administrationCount == 0 {
                    Text("No vaccines yet").font(.caption).foregroundStyle(.secondary)
                } else {
                    Text("\(patient.administrationCount) given").font(.caption)
                    if let last = patient.lastAdministeredAt {
                        Text(last, format: .dateTime.month().day().hour().minute())
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
            }
        }
    }
}
