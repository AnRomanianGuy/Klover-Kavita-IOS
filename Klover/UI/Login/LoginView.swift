import SwiftUI

struct LoginView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    // signing in to add a profile, from the picker, rather than the first sign-in
    var adding = false

    enum Method: String, CaseIterable, Identifiable {
        case password = "Password", apiKey = "API Key"
        var id: String { rawValue }
    }

    @State private var method = Method.password
    @State private var server = ""
    @State private var username = ""
    @State private var password = ""
    @State private var apiKey = ""
    @State private var busy = false
    @State private var error: SignInError?
    @FocusState private var focus: Field?

    private enum Field { case server, username, password, apiKey }

    private var canSubmit: Bool {
        !busy && !server.trimmingCharacters(in: .whitespaces).isEmpty && (method == .password
            ? !username.trimmingCharacters(in: .whitespaces).isEmpty && !password.isEmpty
            : !apiKey.trimmingCharacters(in: .whitespaces).isEmpty)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    VStack(spacing: 10) {
                        AppIconMark(size: 88)
                        Text("Klover").font(.largeTitle.bold())
                        Text("Sign in to your Kavita server.")
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 12)
                }
                .listRowBackground(Color.clear)

                Section("Server") {
                    TextField("kavita.example.com", text: $server)
                        .textContentType(.URL)
                        .keyboardType(.URL)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .focused($focus, equals: .server)
                        .submitLabel(.next)
                        .onSubmit { focus = method == .password ? .username : .apiKey }
                }

                Section {
                    Picker("Sign In With", selection: $method) {
                        ForEach(Method.allCases) { Text(LocalizedStringKey($0.rawValue)).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets(top: 0, leading: 0, bottom: 0, trailing: 0))
                }

                Section {
                    switch method {
                    case .password:
                        TextField("Username", text: $username)
                            .textContentType(.username)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .focused($focus, equals: .username)
                            .submitLabel(.next)
                            .onSubmit { focus = .password }
                        SecureField("Password", text: $password)
                            .textContentType(.password)
                            .focused($focus, equals: .password)
                            .submitLabel(.go)
                            .onSubmit(submit)
                    case .apiKey:
                        SecureField("API Key", text: $apiKey)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .focused($focus, equals: .apiKey)
                            .submitLabel(.go)
                            .onSubmit(submit)
                    }
                }

                if let error {
                    Section { Label(String(localized: error.message), systemImage: "exclamationmark.triangle.fill").foregroundStyle(.red) }
                }

                Section {
                    Button(action: submit) {
                        Group { if busy { ProgressView() } else { Text("Sign In") } }
                            .font(.headline)
                            .frame(maxWidth: .infinity, minHeight: 28)
                    }
                    .buttonStyle(.borderedProminent)
                    .buttonBorderShape(.capsule)
                    .controlSize(.large)
                    .disabled(!canSubmit)
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets(top: 4, leading: 0, bottom: 4, trailing: 0))
                }

                if !adding {
                    Section {
                        Button(action: openDemo) {
                            Label("Try the Demo Library", systemImage: "books.vertical")
                        }
                        .disabled(busy)
                    } footer: {
                        Text("No server needed. A small library of sample comics, a book and a PDF, kept on this device.")
                    }
                }
            }
            .scrollDismissesKeyboard(.interactively)
            .onAppear { if server.isEmpty { server = model.lastServer } }
            .onChange(of: method) { error = nil }
        }
    }

    private func openDemo() {
        busy = true
        error = nil
        focus = nil
        Task {
            do { try await model.signIn(server: DemoLibrary.host, username: DemoLibrary.username, password: DemoLibrary.password) }
            catch let failure as SignInError { error = failure }
            catch { self.error = .unknown }
            busy = false
        }
    }

    private func submit() {
        guard canSubmit else { return }
        busy = true
        error = nil
        focus = nil
        Task {
            do {
                switch method {
                case .password: try await model.signIn(server: server, username: username, password: password)
                case .apiKey: try await model.signIn(server: server, apiKey: apiKey)
                }
                if adding { dismiss() }
            } catch let failure as SignInError {
                error = failure
            } catch {
                self.error = .unknown
            }
            busy = false
        }
    }
}
