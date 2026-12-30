import SwiftUI

/// Adds a mail account. The password goes to colonyd, which signs in and keeps it in the keychain.
struct MailSetup: View {
    let mail: Mail
    @Environment(\.theme) private var theme
    @State private var email = ""
    @State private var name = NSFullUserName()
    @State private var password = ""
    /// Its place in the list. Past the end is another service.
    @State private var service = 0
    @State private var picked = false
    @State private var imap = Mail.Server()
    @State private var smtp = Mail.Server(port: 465)
    @State private var problem: String?
    @State private var busy = false
    @FocusState private var emailFocused: Bool

    private var provider: Mail.Provider? { mail.providers.indices.contains(service) ? mail.providers[service] : nil }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Text("Add a mail account").font(.system(size: 18, weight: .semibold))
                Text("Your mail is copied to this Mac, where only you can open it. It never goes into Colony's log, and no agent or model reads it.")
                    .foregroundStyle(.dim)
                Form {
                    TextField("Address", text: $email).focused($emailFocused).textContentType(.emailAddress)
                    TextField("Your name", text: $name)
                    Picker("Service", selection: Binding { service } set: { service = $0; picked = true }) {
                        ForEach(Array(mail.providers.enumerated()), id: \.offset) { Text($0.element.name).tag($0.offset) }
                        Text("Another service").tag(mail.providers.count)
                    }
                    if provider == nil {
                        server("Incoming (IMAP)", $imap)
                        server("Outgoing (SMTP)", $smtp)
                    }
                    SecureField(provider == nil ? "Password" : "App password", text: $password).onSubmit(add)
                }
                if let provider, let page = URL(string: provider.passwordPage) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("An app password is a separate password you make for one program. Your usual one will not work.")
                        Link("Make one at \(page.host() ?? provider.name)", destination: page).tint(theme.link)
                    }
                    .font(.system(size: 12)).foregroundStyle(.dim)
                }
                Text("Outlook and Microsoft 365 do not work yet: they need a sign-in that Colony does not have.")
                    .font(.system(size: 12)).foregroundStyle(.dim)
                if let problem { Text(problem).foregroundStyle(theme.failed).textSelection(.enabled) }
                HStack {
                    if busy { Text("Signing in…").foregroundStyle(.dim) }
                    Spacer()
                    if !mail.accounts.isEmpty { Button("Cancel") { mail.addsAccount = false } }
                    Button("Add account", action: add)
                        .keyboardShortcut(.defaultAction)
                        .disabled(busy || email.isEmpty || password.isEmpty)
                }
            }
            .font(.system(size: 13))
            .frame(maxWidth: 480)
            .padding(30)
            .frame(maxWidth: .infinity)
        }
        .onAppear { emailFocused = true }
        .onChange(of: email) {
            guard !picked, let at = Self.service(for: email, in: mail.providers) else { return }
            service = at
        }
    }

    /// The service an address surely belongs to.
    nonisolated static func service(for email: String, in providers: [Mail.Provider]) -> Int? {
        guard let domain = email.split(separator: "@").last.map({ $0.lowercased() }), email.contains("@") else { return nil }
        return providers.firstIndex { $0.domains.contains(domain) }
    }

    private func server(_ name: String, _ server: Binding<Mail.Server>) -> some View {
        LabeledContent(name) {
            HStack {
                TextField("Server", text: server.host, prompt: Text("mail.example.com")).labelsHidden()
                TextField("Port", value: server.port, format: .number.grouping(.never)).labelsHidden().frame(width: 60)
                Picker("Security", selection: server.security) {
                    Text("TLS").tag("tls")
                    Text("STARTTLS").tag("starttls")
                    if server.wrappedValue.host == "127.0.0.1" { Text("None").tag("none") }
                }
                .labelsHidden().fixedSize()
            }
        }
    }

    private func add() {
        guard !busy, !email.isEmpty, !password.isEmpty else { return }
        busy = true
        problem = nil
        var (from, to) = (imap, smtp)
        if let provider {
            from = Mail.Server(host: provider.imap)
            to = Mail.Server(host: provider.smtp, port: provider.smtpPort, security: provider.smtpPort == 587 ? "starttls" : "tls")
        }
        Task {
            problem = await mail.add(email: email, name: name, password: password, imap: from, smtp: to)
            busy = false
            if problem == nil {
                password = ""
                mail.addsAccount = false
            }
        }
    }
}
