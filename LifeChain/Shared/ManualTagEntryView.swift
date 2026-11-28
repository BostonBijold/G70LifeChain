import SwiftUI

/// Stand-in for the NFC sheet in the simulator (or when forced in Settings).
struct ManualTagEntryView: View {
    @Environment(AppModel.self) private var model
    let prompt: TagReader.ManualPrompt
    @State private var uid = ""

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Tag UID (hex)", text: $uid)
                        .font(.body.monospaced())
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .onSubmit(submit)
                } header: {
                    Text(prompt.title)
                } footer: {
                    Text(model.tagReader.nfcAvailable ? "Manual entry is on in Settings." : "NFC is not available here, so enter the tag UID.")
                }

                if !prompt.suggestions.isEmpty {
                    Section("Demo tags") {
                        ForEach(prompt.suggestions) { tag in
                            Button {
                                model.tagReader.submitManual(tag.uid)
                            } label: {
                                VStack(alignment: .leading) {
                                    Text(tag.label)
                                    Text(tag.uid).font(.caption.monospaced()).foregroundStyle(.secondary)
                                }
                            }
                        }
                    }
                }
            }
            .navigationTitle("Enter tag")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { model.tagReader.cancelManual() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Use", action: submit).disabled(MockLifeChainAPI.normalize(uid).isEmpty)
                }
            }
        }
    }

    private func submit() {
        guard !MockLifeChainAPI.normalize(uid).isEmpty else { return }
        model.tagReader.submitManual(uid)
    }
}
