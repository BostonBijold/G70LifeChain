import SwiftUI

struct LoginView: View {
    @Environment(AppModel.self) private var model
    @State private var email = ""
    @State private var password = ""
    @State private var working = false
    @State private var error: String?

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Email", text: $email)
                        .textContentType(.username)
                        .keyboardType(.emailAddress)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    SecureField("Password", text: $password)
                        .textContentType(.password)
                } footer: {
                    if model.isMock {
                        Text(verbatim: "Mock server: use nurse@demo.test / demo1234.")
                    }
                }

                Section {
                    Button {
                        Task { await signIn() }
                    } label: {
                        HStack {
                            Text("Sign in")
                            Spacer()
                            if working { ProgressView() }
                        }
                    }
                    .disabled(working || email.isEmpty || password.isEmpty)
                }

                if let error {
                    Section { Text(error).foregroundStyle(.red) }
                }

                Section {
                    LabeledContent("Server", value: model.serverMode.title)
                }
            }
            .navigationTitle("LifeCycle")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) { SettingsButton() }
            }
            .onAppear {
                if model.isMock && email.isEmpty {
                    email = "nurse@demo.test"
                    password = "demo1234"
                }
            }
        }
    }

    private func signIn() async {
        working = true
        error = nil
        defer { working = false }
        do {
            try await model.signIn(email: email, password: password)
        } catch let e as APIError {
            error = e.errorDescription ?? e.title
        } catch {
            self.error = error.localizedDescription
        }
    }
}
