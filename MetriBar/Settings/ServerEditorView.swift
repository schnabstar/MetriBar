import MetriBarKit
import SwiftUI

/// The values of the editor form before they are saved.
struct ServerDraft: Equatable {
    var id = UUID()
    var name = ""
    var urlText = ""
    var requiresPassword = false
    var username = "glances"
    /// Typed password; only used when `passwordEdited` is set.
    var password = ""
    var passwordEdited = false
    var isEnabled = true
    var notificationsEnabled = true
    var pinnedCertificate: CertificateFingerprint?

    init() {}

    init(config: ServerConfig) {
        id = config.id
        name = config.name
        urlText = config.url.absoluteString
        requiresPassword = config.username != nil
        username = config.username ?? "glances"
        isEnabled = config.isEnabled
        notificationsEnabled = config.notificationsEnabled
        pinnedCertificate = config.pinnedCertificate
    }

    var url: Result<URL, ServerURLError> {
        Result { () throws(ServerURLError) in try ServerURL.parse(urlText) }
    }

    func makeConfig() throws(ServerURLError) -> ServerConfig {
        let url = try ServerURL.parse(urlText)
        let trimmedUser = username.trimmingCharacters(in: .whitespaces)
        return ServerConfig(
            id: id,
            name: name.trimmingCharacters(in: .whitespaces),
            url: url,
            username: requiresPassword ? (trimmedUser.isEmpty ? "glances" : trimmedUser) : nil,
            isEnabled: isEnabled,
            pinnedCertificate: url.scheme == "https" ? pinnedCertificate : nil,
            notificationsEnabled: notificationsEnabled
        )
    }

    var passwordChange: PasswordChange {
        guard requiresPassword else { return .remove }
        guard passwordEdited else { return .keep }
        return password.isEmpty ? .remove : .set(password)
    }
}

struct ServerEditorView: View {
    enum Mode: Equatable {
        case add
        case edit(UUID)
    }

    let mode: Mode
    var onFinish: (() -> Void)?

    @Environment(AppModel.self) private var model
    @State private var draft = ServerDraft()
    @State private var original = ServerDraft()
    @State private var hasStoredPassword = false
    @State private var saveError: String?

    var body: some View {
        Group {
            #if os(iOS)
                // Always in a sheet: close on the leading edge, confirm on
                // the trailing one, as in Calendar and Reminders.
                form.toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button(role: .close) { onFinish?() }
                    }
                    ToolbarItem(placement: .confirmationAction) {
                        Button(role: .confirm, action: save)
                            .disabled(!isValid || (mode != .add && draft == original))
                    }
                }
            #else
                macBody
            #endif
        }
        .onAppear(perform: load)
        .alert("Could Not Save", isPresented: showsSaveError, presenting: saveError) { _ in
            Button("OK") {}
        } message: { message in
            Text(message)
        }
    }

    @ViewBuilder
    private var macBody: some View {
        Group {
            if mode == .add {
                // In a sheet, macOS places these at the bottom trailing edge
                // in the standard order, with Return and Escape.
                form.toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Cancel") { onFinish?() }
                    }
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Add Server", action: save)
                            .disabled(!isValid)
                    }
                }
            } else {
                form.safeAreaBar(edge: .bottom) {
                    HStack {
                        Spacer()
                        Button("Revert") { draft = original }
                            .disabled(draft == original)
                        Button("Save", action: save)
                            .keyboardShortcut(.defaultAction)
                            .disabled(draft == original || !isValid)
                    }
                    .padding(12)
                }
            }
        }
    }

    private var form: some View {
        Form {
            serverSection
            authenticationSection
            if case .success(let url) = draft.url, url.scheme == "https" {
                CertificateSection(url: url, pinned: $draft.pinnedCertificate)
            }
            ConnectionTestSection(draft: draft, hasStoredPassword: hasStoredPassword)
        }
        .formStyle(.grouped)
    }

    private var showsSaveError: Binding<Bool> {
        Binding(get: { saveError != nil }, set: { if !$0 { saveError = nil } })
    }

    // MARK: Sections

    private var serverSection: some View {
        Section {
            TextField("URL", text: $draft.urlText, prompt: Text(verbatim: "http://raspberrypi.local:61208"))
                .textContentType(.URL)
                .autocorrectionDisabled()
                #if os(iOS)
                    .keyboardType(.URL)
                    .textInputAutocapitalization(.never)
                #endif
                .fieldLabel("URL")
            if let message = urlMessage {
                Text(message)
                    .font(.caption)
                    .foregroundStyle(.red)
            }
            TextField("Name", text: $draft.name, prompt: Text("Host name"))
                .fieldLabel("Name")
            if case .edit = mode {
                Toggle("Monitor this server", isOn: $draft.isEnabled)
            }
            Toggle("Notify about problems", isOn: $draft.notificationsEnabled)
        } header: {
            Text(mode == .add ? "New Server" : "Server")
        } footer: {
            Text("The address of Glances 5 running as a web server (glances -s), including the port.")
        }
    }

    private var authenticationSection: some View {
        Section("Authentication") {
            Toggle("Server requires a password", isOn: $draft.requiresPassword)
            if draft.requiresPassword {
                TextField("User name", text: $draft.username)
                    .textContentType(.username)
                    .autocorrectionDisabled()
                    #if os(iOS)
                        .textInputAutocapitalization(.never)
                    #endif
                    .fieldLabel("User name")
                SecureField(
                    "Password", text: $draft.password,
                    prompt: Text(hasStoredPassword && !draft.passwordEdited ? "Saved in Keychain" : "Required")
                )
                .textContentType(.password)
                .onChange(of: draft.password) { draft.passwordEdited = true }
                .fieldLabel("Password")
            }
            if case .success(let url) = draft.url {
                encryptionNote(TransportSecurity(url: url))
            }
        }
    }

    @ViewBuilder
    private func encryptionNote(_ security: TransportSecurity) -> some View {
        switch security {
        case .encrypted:
            Label("Encrypted connection (HTTPS)", systemImage: "lock.fill")
                .font(.caption)
                .foregroundStyle(.secondary)
        case .unencrypted(let localNetwork):
            if draft.requiresPassword {
                Label(
                    "The password is sent unencrypted and can be read by others on the network. Use HTTPS, for example with a reverse proxy.",
                    systemImage: "exclamationmark.triangle.fill"
                )
                .font(.caption)
                .foregroundStyle(.orange)
            } else {
                Label(
                    localNetwork ? "Unencrypted connection (local network)" : "Unencrypted connection",
                    systemImage: "lock.open"
                )
                .font(.caption)
                .foregroundStyle(.secondary)
            }
        }
    }

    // MARK: Logic

    private var isValid: Bool {
        if case .success = draft.url { return true }
        return false
    }

    private var urlMessage: String? {
        guard !draft.urlText.trimmingCharacters(in: .whitespaces).isEmpty,
            case .failure(let error) = draft.url
        else { return nil }
        switch error {
        case .empty: return nil
        case .unsupportedScheme(let scheme):
            return String(localized: "Use http:// or https:// instead of \(scheme)://.")
        case .missingHost: return String(localized: "The URL needs a host name or IP address.")
        case .containsCredentials:
            return String(localized: "Enter user name and password below, not in the URL.")
        case .invalid: return String(localized: "This is not a valid URL.")
        }
    }

    private func load() {
        guard case .edit(let id) = mode, let config = model.server(id) else { return }
        draft = ServerDraft(config: config)
        original = draft
        hasStoredPassword = model.hasPassword(for: id)
    }

    private func save() {
        do {
            let config = try draft.makeConfig()
            try model.save(config, password: draft.passwordChange)
            hasStoredPassword = model.hasPassword(for: config.id)
            draft = ServerDraft(config: config)
            original = draft
            if mode == .add {
                model.editingServerID = config.id
                model.selectedServerID = config.id
            }
            // Closes the sheet; the Mac's settings pane has no `onFinish`.
            onFinish?()
        } catch let error as CredentialStoreError {
            saveError = message(for: error)
        } catch {
            saveError = String(localized: "The URL is not valid.")
        }
    }

    private func message(for error: CredentialStoreError) -> String {
        switch error {
        case .missingEntitlement:
            String(
                localized: "This build of MetriBar cannot use the Keychain. See the build instructions in the README.")
        case .keychain(let status):
            String(localized: "The Keychain reported error \(Int(status)).")
        case .invalidData:
            String(localized: "The saved password could not be read.")
        }
    }
}

extension View {
    /// Text fields in iOS forms show no title of their own; this puts it in
    /// front and the text at the trailing edge, as in Settings. The Mac's
    /// grouped forms show the title already.
    @ViewBuilder
    func fieldLabel(_ title: LocalizedStringKey) -> some View {
        #if os(iOS)
            LabeledContent(title) {
                multilineTextAlignment(.trailing)
            }
        #else
            self
        #endif
    }
}
