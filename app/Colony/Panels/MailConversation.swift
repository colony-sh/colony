import CoreServices
import SwiftUI
import UniformTypeIdentifiers
import WebKit

/// One conversation, with what you can do to it above it.
struct ConversationView: View {
    let conversation: Mail.Conversation
    let mail: Mail
    @Environment(\.theme) private var theme
    /// Messages you opened or closed. The rest are open when they are last or were unread.
    @State private var toggled: [Int64: Bool] = [:]
    @State private var fresh: Set<Int64> = []

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 4) {
                action("Reply", "arrowshape.turn.up.left") { mail.answer(.reply) }
                action("Reply to all", "arrowshape.turn.up.left.2") { mail.answer(.replyAll) }
                action("Forward", "arrowshape.turn.up.right") { mail.answer(.forward) }
                Spacer()
                action(conversation.starred ? "Remove star" : "Star", conversation.starred ? "star.fill" : "star") {
                    mail.toggleStar(conversation)
                }
                action("Mark as unread", "envelope.badge") { mail.markUnread(conversation.id) }
                if conversation.inInbox {
                    action("Archive", "archivebox") { mail.leave(conversation.id, "archive") }
                }
                action("Move to trash", "trash") { mail.leave(conversation.id, "trash") }
            }
            .padding(.horizontal, 12)
            .frame(height: 40)
            Divider()
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    Text(conversation.title).font(.system(size: 18, weight: .semibold)).textSelection(.enabled)
                    ForEach(mail.messages) { message in
                        MessageCard(message: message, open: isOpen(message), mail: mail) {
                            toggled[message.id] = !isOpen(message)
                        }
                    }
                }
                .frame(maxWidth: 820, alignment: .leading)
                .padding(20)
                .frame(maxWidth: .infinity)
            }
        }
        // Before opening it marked them as read.
        .onAppear { fresh = Set(mail.messages.filter { !$0.seen }.map(\.id)) }
    }

    private func isOpen(_ message: Mail.Message) -> Bool {
        toggled[message.id] ?? (message.id == mail.messages.last?.id || fresh.contains(message.id))
    }

    private func action(_ name: String, _ image: String, run: @escaping () -> Void) -> some View {
        Button(action: run) { Image(systemName: image).frame(width: 28, height: 28).contentShape(.rect) }
            .buttonStyle(.plain)
            .foregroundStyle(.dim)
            .help(name)
            .accessibilityLabel(name)
    }
}

private struct MessageCard: View {
    let message: Mail.Message
    let open: Bool
    let mail: Mail
    let toggle: () -> Void
    @Environment(\.theme) private var theme
    @State private var asText = false
    @State private var height: CGFloat = 40
    @State private var saving: Int?

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Button(action: toggle) {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(message.from.shown).fontWeight(.semibold)
                    if !open { Text(message.plain.prefix(200).replacing("\n", with: " ")).foregroundStyle(.dim) }
                    Spacer(minLength: 8)
                    Text(message.when.formatted(date: .abbreviated, time: .shortened)).foregroundStyle(.dim).fixedSize()
                }
                .lineLimit(1)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityHint(open ? "Closes this message" : "Opens this message")
            if open {
                // The address too: a name can be anything.
                Text((message.from.name.isEmpty ? "To " : "\(message.from.email) to ")
                    + (message.to + message.cc).map(\.shown).joined(separator: ", "))
                    .font(.system(size: 12)).foregroundStyle(.dim).lineLimit(3)
                content
                if !message.attachments.isEmpty { files }
                if message.html != nil {
                    Button(asText ? "Show as sent" : "Show as plain text") { asText.toggle() }
                        .buttonStyle(.plain).font(.system(size: 11)).foregroundStyle(.dim)
                        .help("Pictures from the web are left out, so the sender cannot tell that you opened this.")
                }
            }
        }
        .font(.system(size: 13))
        .padding(12)
        .background(theme.fill(0.04), in: .rect(cornerRadius: 8))
    }

    @ViewBuilder private var content: some View {
        if message.partial {
            Text("This message is large. Fetching it…").foregroundStyle(.dim)
        } else if let html = message.html, !asText {
            MailHTML(html: html, height: $height)
                .frame(height: height)
                .clipShape(.rect(cornerRadius: 5))
        } else {
            Text(linked(message.text)).textSelection(.enabled).lineSpacing(2)
                .frame(maxWidth: .infinity, alignment: .leading)
                .tint(theme.link)
        }
    }

    private var files: some View {
        FlowLayout(spacing: 6) {
            ForEach(Array(message.attachments.enumerated()), id: \.offset) { index, file in
                Button { save(index, file) } label: {
                    HStack(spacing: 5) {
                        Image(systemName: saving == index ? "arrow.down.circle.dotted" : "paperclip")
                        Text(file.name).lineLimit(1)
                        Text(file.size.formatted(.byteCount(style: .file))).foregroundStyle(.dim)
                    }
                    .font(.system(size: 12))
                    .padding(.horizontal, 9)
                    .padding(.vertical, 5)
                    .background(theme.fill(0.07), in: .rect(cornerRadius: 6))
                }
                .buttonStyle(.plain)
                .disabled(saving != nil)
                .help("Save \(file.name)")
            }
        }
    }

    private func save(_ index: Int, _ file: Mail.Message.File) {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = file.name
        guard panel.runModal() == .OK, let to = panel.url else { return }
        saving = index
        Task {
            defer { saving = nil }
            guard let copy = await mail.file(index, of: message) else { return }
            do {
                // The panel asked before replacing one.
                try? FileManager.default.removeItem(at: to)
                try FileManager.default.copyItem(at: copy, to: to)
                // macOS checks it before it runs, as it does what a browser saved.
                var values = URLResourceValues(), saved = to
                values.quarantineProperties = [
                    kLSQuarantineAgentNameKey as String: "Colony",
                    kLSQuarantineTypeKey as String: kLSQuarantineTypeEmailAttachment as String,
                ]
                try saved.setResourceValues(values)
            } catch {
                mail.error = error.localizedDescription
            }
        }
    }
}

/// Text with its web addresses as links. Only what is written is linked, so what you read is
/// where it goes.
func linked(_ text: String) -> AttributedString {
    var all = AttributedString(text)
    guard let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue) else { return all }
    for match in detector.matches(in: text, range: NSRange(text.startIndex..., in: text)) {
        guard let url = match.url, ["http", "https", "mailto"].contains(url.scheme?.lowercased()),
              let range = Range(match.range, in: text), let there = Range(range, in: all) else { continue }
        all[there].link = url
    }
    return all
}

/// A message's HTML. The daemon took out what runs or loads. This allows neither, in case it
/// missed something: scripts are off, the page may load nothing, and a click opens your browser.
struct MailHTML: NSViewRepresentable {
    let html: String
    @Binding var height: CGFloat

    nonisolated static let policy = "default-src 'none'; img-src data:; style-src 'unsafe-inline'"

    nonisolated static func page(_ html: String) -> String {
        """
        <!doctype html><html><head><meta http-equiv="Content-Security-Policy" content="\(policy)">
        <meta name="color-scheme" content="light"><style>
        html{background:#fff;color:#1d1d1f;overflow:auto hidden} body{margin:14px;font:13px -apple-system,sans-serif;overflow-wrap:anywhere}
        img,table{max-width:100%} img{height:auto} pre{white-space:pre-wrap}
        @media(max-width:640px){table,td,th{width:auto!important}}
        blockquote{margin:0 0 0 8px;padding-left:10px;border-left:2px solid #ccc}
        </style></head><body>\(html)</body></html>
        """
    }

    func makeCoordinator() -> Coordinator { Coordinator(height: $height) }

    func makeNSView(context: Context) -> WKWebView {
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .nonPersistent()
        configuration.defaultWebpagePreferences.allowsContentJavaScript = false
        let view = Page(frame: .zero, configuration: configuration)
        view.navigationDelegate = context.coordinator
        view.onWidth = { [weak view, coordinator = context.coordinator] in if let view { coordinator.measure(view) } }
        return view
    }

    func updateNSView(_ view: WKWebView, context: Context) {
        guard context.coordinator.shown != html else { return }
        context.coordinator.shown = html
        view.loadHTMLString(Self.page(html), baseURL: nil)
    }

    /// Lets the conversation scroll, and says when its width changed.
    private final class Page: WKWebView {
        var onWidth: (() -> Void)?
        override func scrollWheel(with event: NSEvent) {
            if abs(event.scrollingDeltaX) > abs(event.scrollingDeltaY) {
                super.scrollWheel(with: event)
            } else {
                nextResponder?.scrollWheel(with: event)
            }
        }
        override func setFrameSize(_ size: NSSize) {
            let changed = size.width != frame.width
            super.setFrameSize(size)
            if changed { onWidth?() }
        }
    }

    @MainActor final class Coordinator: NSObject, WKNavigationDelegate {
        var shown: String?
        private var height: Binding<CGFloat>
        init(height: Binding<CGFloat>) { self.height = height }

        func measure(_ view: WKWebView, tries: Int = 20) {
            // The app's own script, which the page's settings do not stop. The last part is a scrollbar's height.
            let script = "document.body ? [innerWidth, document.body.getBoundingClientRect().height + 28"
                + " + innerHeight - document.documentElement.clientHeight] : []"
            view.evaluateJavaScript(script) { [weak self, weak view] value, _ in
                guard let self, let view, let found = value as? [Double], found.count == 2 else { return }
                // The page hears of a new width a little later than the view.
                if abs(found[0] - view.bounds.width) > 1, tries > 0 {
                    Task {
                        try? await Task.sleep(for: .milliseconds(50))
                        self.measure(view, tries: tries - 1)
                    }
                } else if abs(found[1] - height.wrappedValue) > 1 {
                    height.wrappedValue = min(found[1], 20_000)
                }
            }
        }

        func webView(_ view: WKWebView, didFinish navigation: WKNavigation!) { measure(view) }

        func webView(_ view: WKWebView, decidePolicyFor action: WKNavigationAction) async -> WKNavigationActionPolicy {
            if action.navigationType == .linkActivated {
                if let url = action.request.url, ["http", "https", "mailto"].contains(url.scheme?.lowercased()) {
                    NSWorkspace.shared.open(url)
                }
                return .cancel
            }
            // Only the page itself, which has no address.
            return action.request.url?.absoluteString == "about:blank" ? .allow : .cancel
        }
    }
}
