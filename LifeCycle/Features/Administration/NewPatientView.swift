import SwiftUI

/// Simple intake form. On save, `onCreated` receives the new patient (the list then opens it).
struct NewPatientView: View {
    @Environment(AdministrationStore.self) private var administration
    @Environment(\.dismiss) private var dismiss
    let onCreated: (Patient) -> Void

    @State private var firstName = ""
    @State private var lastName = ""
    @State private var age: Int?
    @State private var sex: Sex?
    @State private var saving = false
    @State private var error: String?
    /// Kept for the life of the form, so retrying a failed save can't create a duplicate.
    @State private var clientRequestId = UUID().uuidString

    private var trimmedFirst: String { firstName.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var trimmedLast: String { lastName.trimmingCharacters(in: .whitespacesAndNewlines) }

    private var isValid: Bool {
        !trimmedFirst.isEmpty && !trimmedLast.isEmpty && trimmedFirst.count <= 50 && trimmedLast.count <= 50
            && age.map { (0...130).contains($0) } == true && sex != nil
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    LabeledContent("First name") {
                        TextField("First name", text: $firstName, prompt: Text("Required"))
                            .textContentType(.givenName)
                            .multilineTextAlignment(.trailing)
                    }
                    LabeledContent("Last name") {
                        TextField("Last name", text: $lastName, prompt: Text("Required"))
                            .textContentType(.familyName)
                            .multilineTextAlignment(.trailing)
                    }
                    LabeledContent("Age") {
                        TextField("Age", value: $age, format: .number, prompt: Text("Years"))
                            .keyboardType(.numberPad)
                            .multilineTextAlignment(.trailing)
                    }
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Sex")
                        Picker("Sex", selection: $sex) {
                            ForEach(Sex.allCases) { Text($0.title).tag(Optional($0)) }
                        }
                        .pickerStyle(.segmented)
                        .labelsHidden()
                    }
                    .padding(.vertical, 4)
                } footer: {
                    Text("Demo only: enter fictional people. Real patient data is not allowed until the HIPAA items in the design doc are resolved.")
                }

                if let age, !(0...130).contains(age) {
                    Section { Text("Age must be between 0 and 130.").foregroundStyle(.red) }
                }
                if let error {
                    Section { Text(error).foregroundStyle(.red) }
                }
            }
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle("New patient")
            .navigationBarTitleDisplayMode(.inline)
            .interactiveDismissDisabled(saving)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }.disabled(saving)
                }
                ToolbarItemGroup(placement: .keyboard) {
                    Spacer()
                    Button("Done") { hideKeyboard() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    if saving {
                        ProgressView()
                    } else {
                        Button("Save") { Task { await save() } }.disabled(!isValid)
                    }
                }
            }
        }
    }

    private func save() async {
        guard isValid, let age, let sex else { return }
        saving = true
        error = nil
        defer { saving = false }
        do {
            let patient = try await administration.createPatient(CreatePatientRequest(
                clientRequestId: clientRequestId, firstName: trimmedFirst, lastName: trimmedLast, age: age, sex: sex))
            onCreated(patient)
        } catch {
            self.error = (error as? APIError)?.errorDescription ?? error.localizedDescription
        }
    }
}

@MainActor
private func hideKeyboard() {
    UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
}
