import SwiftUI

struct SettingsView: View {
    @Environment(AppModel.self) private var model
    @Environment(LocalPhotoStore.self) private var photos
    @State private var showSelfie = false
    @State private var confirmReset = false
    @State private var resetDone = false

    var body: some View {
        @Bindable var model = model
        Form {
            if let user = model.user {
                Section("Account") {
                    LabeledContent("Name", value: user.name)
                    LabeledContent("Email", value: user.email)
                    Button {
                        showSelfie = true
                    } label: {
                        HStack {
                            Text("Reference photo").foregroundStyle(.primary)
                            Spacer()
                            LocalPhotoThumb(url: photos.nurseReferenceURL(user.id), size: 36)
                            Text(photos.nurseReferenceURL(user.id) == nil ? "Take" : "Retake")
                        }
                    }
                    Button("Sign out", role: .destructive) { model.signOut() }
                }
            }

            Section {
                Picker("Server", selection: $model.serverMode) {
                    ForEach(AppModel.ServerMode.allCases) { Text($0.title).tag($0) }
                }
                if model.serverMode == .live {
                    TextField("https://<g70-host>/api/lifecycle", text: $model.liveBaseURL)
                        .keyboardType(.URL)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                }
            } header: {
                Text("Server")
            } footer: {
                Text("Changing the server signs you out. Mock runs the full API inside the app until the G70 routes exist.")
            }

            Section("Scanning") {
                LabeledContent("NFC", value: model.tagReader.nfcAvailable ? "Available" : "Not available")
                Toggle("Manual tag entry", isOn: $model.forceManualEntry)
                LabeledContent("Location", value: model.location.isDenied ? "Denied (scans send no GPS)" : "Allowed or not asked")
            }

            if model.user != nil {
                Section {
                    NavigationLink("Box tag") { TagAssignView(kind: .box) }
                    NavigationLink("Add dose tag") { TagAssignView(kind: .dose) }
                } header: {
                    Text("Tags")
                } footer: {
                    Text("Register NFC stickers for a shipment. Saved on the \(model.isMock ? "mock server on this phone" : "live server").")
                }
            }

            if model.isMock {
                Section {
                    NavigationLink("Demo tag UIDs") { DemoTagsView() }
                    NavigationLink("Create demo box from real tags") { DemoBoxBuilderView() }
                    Button("Reset demo data", role: .destructive) { confirmReset = true }
                } header: {
                    Text("Mock server")
                } footer: {
                    Text(resetDone ? "Demo data and photos reset." : "Mock data is stored on this phone only. Reset also deletes the photos on this phone.")
                }
            }

            Section {
                LabeledContent("Version", value: Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "?")
            }
        }
        .navigationTitle("Settings")
        .fullScreenCover(isPresented: $showSelfie) {
            SingleCaptureView(title: "Your reference photo", position: .front) { jpeg in
                if let userId = model.user?.id { try? photos.setNurseReference(jpeg, userId: userId) }
            }
        }
        .confirmationDialog("Reset all mock boxes, vials and scans?", isPresented: $confirmReset, titleVisibility: .visible) {
            Button("Reset", role: .destructive) {
                Task {
                    await MockLifeCycleAPI.shared.reset()
                    photos.clearAll()
                    resetDone = true
                    await model.refreshAll()
                }
            }
        }
    }
}

struct DemoTagsView: View {
    @State private var tags: [MockLifeCycleAPI.DemoTag] = []

    var body: some View {
        List(tags) { tag in
            VStack(alignment: .leading) {
                Text(tag.label)
                Text(tag.uid).font(.caption.monospaced()).foregroundStyle(.secondary).textSelection(.enabled)
            }
        }
        .navigationTitle("Demo tags")
        .task { tags = await MockLifeCycleAPI.shared.demoTags() }
    }
}

/// Scan one box sticker, then vial stickers, to create an in-transit box in the mock server.
struct DemoBoxBuilderView: View {
    @Environment(AppModel.self) private var model
    @State private var boxUid: String?
    @State private var vialUids: [String] = []
    @State private var message: String?
    @State private var busy = false

    var body: some View {
        Form {
            Section("Box tag") {
                if let boxUid {
                    Text(boxUid).font(.body.monospaced())
                } else {
                    Button("Scan box tag") { Task { await read { boxUid = $0 } } }.disabled(busy)
                }
            }
            Section("Vial tags (\(vialUids.count))") {
                ForEach(vialUids, id: \.self) { Text($0).font(.body.monospaced()) }
                Button("Scan vial tag") {
                    Task {
                        await read { uid in
                            if uid == boxUid || vialUids.contains(uid) {
                                message = "That tag is already in this box."
                            } else {
                                vialUids.append(uid)
                            }
                        }
                    }
                }
                .disabled(busy || boxUid == nil)
            }
            Section {
                Button("Create in-transit box") { Task { await create() } }
                    .disabled(busy || boxUid == nil || vialUids.isEmpty)
                Button("Start over", role: .destructive) {
                    boxUid = nil
                    vialUids = []
                    message = nil
                }
            }
            if let message {
                Section { Text(message) }
            }
        }
        .navigationTitle("Demo box")
    }

    private func read(_ use: (String) -> Void) async {
        busy = true
        defer { busy = false }
        message = nil
        do {
            use(try await model.readTag(prompt: "Hold the phone near the sticker."))
        } catch NFCScanError.cancelled {
        } catch {
            message = error.localizedDescription
        }
    }

    private func create() async {
        guard let boxUid else { return }
        do {
            let box = try await MockLifeCycleAPI.shared.createDemoBox(boxUid: boxUid, vialUids: vialUids)
            message = "Created \(box.label) with \(vialUids.count) vials, in transit."
            self.boxUid = nil
            vialUids = []
            await model.refreshAll()
        } catch {
            message = error.localizedDescription
        }
    }
}
