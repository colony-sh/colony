import SwiftUI

/// What you are writing. ⌘↩ sends it, and it can be taken back for ten seconds. Esc keeps it as a draft.
struct MailCompose: View {
    let mail: Mail
    @Environment(\.theme) private var theme
    @State private var showsCopies = false
    @State private var picksFiles = false
    @State private var sending = false
    @State private var selection: TextSelection?
    @FocusState private var focus: Field?

    private enum Field { case to, cc, bcc, subject, body }

    private var letter: Binding<Mail.Letter> {
        Binding { mail.writing?.letter ?? Mail.Letter() } set: { mail.writing?.letter = $0 }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 10) {
                Text(letter.wrappedValue.inReplyTo == nil ? "New message" : "Reply").fontWeight(.semibold)
                Spacer()
                Button("Attach files", systemImage: "paperclip") { picksFiles = true }.labelStyle(.iconOnly)
                Button("Discard", systemImage: "trash") { mail.discard() }.labelStyle(.iconOnly)
                Button("Save draft") { Task { await mail.keepDraft() } }
                Button("Send") { send() }
                    .keyboardShortcut(.return, modifiers: .command)
                    .buttonStyle(.borderedProminent)
                    .disabled(sending)
            }
            .buttonStyle(.borderless)
            .padding(.horizontal, 14)
            .frame(height: 40)
            Divider()
            if let error = mail.error { Text(error).note(theme.failed).padding(.top, 8) }
            if mail.accounts.count > 1 {
                line("From") {
                    Picker("From", selection: Binding { mail.writing?.account ?? 0 } set: { mail.writing?.account = $0 }) {
                        ForEach(mail.accounts) { Text($0.email).tag($0.id) }
                    }
                    .labelsHidden().fixedSize()
                }
            }
            line("To") {
                field("To", letter.to, .to)
                if !copies { Button("Cc, Bcc") { showsCopies = true; focus = .cc }.buttonStyle(.plain).foregroundStyle(.dim) }
            }
            if copies {
                line("Cc") { field("Cc", letter.cc, .cc) }
                line("Bcc") { field("Bcc", letter.bcc, .bcc) }
            }
            line("Subject") { field("Subject", letter.subject, .subject) }
            TextEditor(text: letter.body, selection: $selection)
                .font(.system(size: 14))
                .scrollContentBackground(.hidden)
                .focused($focus, equals: .body)
                .padding(10)
                .accessibilityLabel("Message")
            if !letter.wrappedValue.files.isEmpty { files }
        }
        .font(.system(size: 13))
        .fileImporter(isPresented: $picksFiles, allowedContentTypes: [.data], allowsMultipleSelection: true) { picked in
            if case .success(let files) = picked { mail.attach(files) }
        }
        .onAppear {
            focus = letter.wrappedValue.to.isEmpty ? .to : .body
            // An answer goes above what it quotes.
            selection = TextSelection(insertionPoint: letter.wrappedValue.body.startIndex)
        }
        .onExitCommand { Task { await mail.keepDraft() } }
        // Saves a second after you stop typing.
        .task(id: mail.writing?.letter) {
            try? await Task.sleep(for: .seconds(1))
            if !Task.isCancelled, !sending { await mail.saveDraft() }
        }
    }

    private var copies: Bool { showsCopies || !letter.wrappedValue.cc.isEmpty || !letter.wrappedValue.bcc.isEmpty }

    private func send() {
        sending = true
        Task {
            await mail.send()
            sending = false
        }
    }

    private func field(_ name: String, _ text: Binding<String>, _ which: Field) -> some View {
        TextField(name, text: text, prompt: Text(""))
            .textFieldStyle(.plain)
            .focused($focus, equals: which)
    }

    private func line(_ name: String, @ViewBuilder content: () -> some View) -> some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Text(name).foregroundStyle(.dim).frame(width: 52, alignment: .leading).accessibilityHidden(true)
                content()
            }
            .padding(.horizontal, 14)
            .frame(minHeight: 32)
            Rectangle().fill(theme.fill(0.07)).frame(height: 1)
        }
    }

    private var files: some View {
        FlowLayout(spacing: 6) {
            ForEach(letter.wrappedValue.files, id: \.self) { file in
                HStack(spacing: 4) {
                    Text((file as NSString).lastPathComponent).lineLimit(1)
                    CloseButton(label: "Remove this file", size: 18) { mail.detach(file) }
                }
                .font(.system(size: 12))
                .padding(.leading, 8)
                .background(theme.fill(0.07), in: .rect(cornerRadius: 6))
            }
        }
        .padding(12)
    }
}
