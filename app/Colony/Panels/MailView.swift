import SwiftUI

/// Your mail: the conversations of a mailbox, and the open one or what you are writing beside them.
/// With focus on the list: ↑↓ or j/k move, e archives, # or ⌫ puts in the trash, r replies, a replies
/// to all, f forwards, s stars, u marks as unread, c writes, / searches.
struct MailView: View {
    let mail: Mail
    @Environment(\.theme) private var theme
    @FocusState private var listFocused: Bool
    @FocusState private var findFocused: Bool

    var body: some View {
        Group {
            if mail.accounts.isEmpty || mail.addsAccount {
                MailSetup(mail: mail)
            } else {
                HStack(spacing: 0) {
                    list.frame(width: 340)
                    Divider()
                    detail.frame(maxWidth: .infinity, maxHeight: .infinity)
                }
                // Else the hidden terminal keeps the keyboard.
                .onAppear { listFocused = true }
            }
        }
        .onChange(of: mail.writing == nil) { _, closed in if closed { listFocused = true } }
    }

    @ViewBuilder private var detail: some View {
        if let writing = mail.writing {
            MailCompose(mail: mail).id(writing.id)
        } else if let conversation = mail.current, !mail.messages.isEmpty {
            ConversationView(conversation: conversation, mail: mail).id(conversation.id)
        } else {
            Text(mail.selected == nil ? "Pick a conversation, or press c to write." : "")
                .font(.system(size: 13)).foregroundStyle(.dim)
        }
    }

    // MARK: The list

    private var list: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Picker("Mailbox", selection: Bindable(mail).mailbox) {
                    ForEach(Mail.Mailbox.allCases, id: \.self) { box in
                        Text(label(box)).tag(box)
                    }
                }
                .labelsHidden()
                .fixedSize()
                Spacer(minLength: 0)
                Button("Look for new mail", systemImage: "arrow.clockwise") { mail.look() }
                Menu("Accounts", systemImage: "person.crop.circle") {
                    ForEach(mail.accounts) { account in
                        Menu(account.email) {
                            Button("Remove from Colony", role: .destructive) { mail.remove(account) }
                            Text("Your mail stays on the server.")
                        }
                    }
                    Divider()
                    Button("Add an account…") { mail.addsAccount = true }
                }
                .menuIndicator(.hidden)
                .fixedSize()
                Button("Write", systemImage: "square.and.pencil") { mail.write() }
            }
            .labelStyle(.iconOnly)
            .buttonStyle(.borderless)
            .menuStyle(.borderlessButton)
            .padding(.horizontal, 12)
            .frame(height: 40)
            TextField("Search all mail here", text: Bindable(mail).find)
                .textFieldStyle(.plain)
                .font(.system(size: 13))
                .padding(.horizontal, 9)
                .padding(.vertical, 6)
                .background(theme.fill(0.07), in: .rect(cornerRadius: 7))
                .focused($findFocused)
                .onSubmit { listFocused = true }
                .onKeyPress(.escape) { mail.find = ""; listFocused = true; return .handled }
                .padding(.horizontal, 10)
                .padding(.bottom, 8)
            ForEach(mail.accounts.filter { $0.error != nil }) { account in
                Text("\(account.email): \(account.error ?? "")").note(theme.failed)
            }
            if let error = mail.error, mail.writing == nil { Text(error).note(theme.failed) }
            Divider()
            rows
        }
    }

    private func label(_ box: Mail.Mailbox) -> String {
        switch box {
        case .inbox where mail.unread > 0: "Inbox (\(mail.unread))"
        case .drafts where !mail.drafts.isEmpty: "Drafts (\(mail.drafts.count))"
        default: box.rawValue
        }
    }

    private var rows: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(spacing: 0) {
                    if mail.mailbox == .drafts, mail.find.isEmpty {
                        ForEach(mail.drafts) { DraftRow(draft: $0, mail: mail) }
                        if mail.drafts.isEmpty { empty("No drafts") }
                    } else {
                        ForEach(mail.conversations) { conversation in
                            Button {
                                Task { await mail.keepDraft(); mail.select(conversation.id); listFocused = true }
                            } label: {
                                ConversationRow(
                                    conversation: conversation, selected: conversation.id == mail.selected,
                                    toWhom: mail.mailbox == .sent)
                            }
                            .buttonStyle(.plain)
                            .id(conversation.id)
                        }
                        if mail.conversations.isEmpty { empty(nothing) }
                    }
                }
            }
            .onChange(of: mail.selected) { _, id in if let id { proxy.scrollTo(id) } }
        }
        .focusable()
        .focused($listFocused)
        .focusEffectDisabled()
        .onKeyPress { press in handle(press) }
    }

    private var nothing: String {
        if !mail.find.isEmpty { return "Nothing found in the mail Colony has here" }
        if mail.accounts.contains(where: { $0.syncedAt == nil && $0.error == nil }) { return "Fetching your mail…" }
        return mail.mailbox == .inbox ? "Inbox zero" : "Nothing here"
    }

    private func empty(_ text: String) -> some View {
        Text(text).font(.system(size: 13)).foregroundStyle(.dim).padding(.top, 40)
    }

    private func handle(_ press: KeyPress) -> KeyPress.Result {
        guard press.modifiers.isDisjoint(with: [.command, .control, .option]) else { return .ignored }
        switch (press.key, press.characters) {
        case (.downArrow, _), (_, "j"): mail.move(1)
        case (.upArrow, _), (_, "k"): mail.move(-1)
        case (_, "c"): mail.write()
        case (_, "/"): findFocused = true
        case (.escape, _): mail.select(nil)
        default:
            guard let current = mail.current else { return .ignored }
            switch (press.key, press.characters) {
            case (_, "e") where current.inInbox: mail.leave(current.id, "archive")
            case (.delete, _), (_, "#"): mail.leave(current.id, "trash")
            case (_, "r"): mail.answer(.reply)
            case (_, "a"): mail.answer(.replyAll)
            case (_, "f"): mail.answer(.forward)
            case (_, "s"): mail.toggleStar(current)
            case (_, "u"): mail.markUnread(current.id)
            default: return .ignored
            }
        }
        return .handled
    }
}

private struct ConversationRow: View {
    let conversation: Mail.Conversation
    let selected: Bool
    /// Shows who it went to, not who is in it.
    let toWhom: Bool
    @Environment(\.theme) private var theme

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            Circle().fill(conversation.unread ? theme.accent : .clear).frame(width: 7, height: 7).padding(.top, 5)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 5) {
                    Text(who).fontWeight(conversation.unread ? .semibold : .regular)
                    if conversation.count > 1 { Text("\(conversation.count)").foregroundStyle(.dim) }
                    Spacer(minLength: 4)
                    if conversation.files { Image(systemName: "paperclip").foregroundStyle(.dim) }
                    if conversation.starred { Image(systemName: "star.fill").foregroundStyle(theme.needsYou) }
                    Text(mailTime(Date(timeIntervalSince1970: conversation.date / 1000))).foregroundStyle(.dim).fixedSize()
                }
                .font(.system(size: 13))
                Text(conversation.title).font(.system(size: 13, weight: conversation.unread ? .medium : .regular))
                Text(conversation.snippet).font(.system(size: 12)).foregroundStyle(.dim)
            }
            .lineLimit(1)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(selected ? theme.accent.opacity(0.2) : .clear)
        .overlay(alignment: .bottom) { Rectangle().fill(theme.fill(0.07)).frame(height: 1) }
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(conversation.unread ? "Unread. " : "")\(who). \(conversation.title). \(conversation.snippet)")
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private var who: String {
        toWhom && !conversation.to.isEmpty
            ? "To " + conversation.to.map(\.shown).joined(separator: ", ") : conversation.people.joined(separator: ", ")
    }
}

private struct DraftRow: View {
    let draft: Mail.Draft
    let mail: Mail
    @Environment(\.theme) private var theme

    var body: some View {
        Button { mail.open(draft) } label: {
            VStack(alignment: .leading, spacing: 2) {
                Text(draft.to.isEmpty ? "To nobody yet" : "To \(draft.to)")
                Text(draft.subject.isEmpty ? "(no subject)" : draft.subject)
                if draft.stage != "draft" {
                    Text("Sending…").foregroundStyle(.dim)
                } else if let error = draft.error {
                    Text(error).foregroundStyle(theme.failed).lineLimit(3)
                }
            }
            .font(.system(size: 13))
            .lineLimit(1)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .contextMenu { Button("Delete draft", role: .destructive) { mail.delete(draft: draft.id) } }
    }
}

/// The time today, else the day.
func mailTime(_ date: Date) -> String {
    let calendar = Calendar.current
    if calendar.isDateInToday(date) { return date.formatted(date: .omitted, time: .shortened) }
    return calendar.isDate(date, equalTo: .now, toGranularity: .year)
        ? date.formatted(.dateTime.month(.abbreviated).day()) : date.formatted(date: .numeric, time: .omitted)
}

extension Text {
    /// A line of trouble above a list or under a form.
    func note(_ color: Color) -> some View {
        font(.system(size: 12)).foregroundStyle(color).textSelection(.enabled)
            .frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 12).padding(.bottom, 8)
    }
}
