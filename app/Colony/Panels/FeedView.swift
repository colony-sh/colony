import SwiftUI

/// What needs you first, then everything else, newest first: the viewport's order.
/// With focus (⇧⌘A): ↑↓ or j/k pick an ask, 1–9 answer it, x dismisses it, o opens its evidence, Esc goes back to the terminal.
struct FeedView: View {
    @Environment(\.theme) private var theme
    let store: Store
    var focused: FocusState<Bool>.Binding
    let exit: () -> Void

    private var selected: String? { store.selectedAsk }

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 8, pinnedViews: [.sectionHeaders]) {
                    if !store.urgentHere.isEmpty || store.elsewhere > 0 {
                        Section {
                            ForEach(store.urgentHere, id: \.project) { group in
                                if let name = store.projectTag(group.project) {
                                    HStack {
                                        Text(name).fontWeight(.semibold)
                                        Spacer(minLength: 0)
                                        Text("\(group.reports.count)").foregroundStyle(.dim)
                                    }
                                    .font(.system(size: 12))
                                    .padding(.horizontal, 14)
                                    .padding(.top, 4)
                                    .accessibilityElement(children: .combine)
                                    .accessibilityAddTraits(.isHeader)
                                }
                                ForEach(group.reports) { card($0, urgent: true) }
                            }
                            if store.urgentHere.isEmpty {
                                Text("Nothing needs you here.").font(.system(size: 12)).foregroundStyle(.dim).padding(.horizontal, 14)
                            }
                            if store.elsewhere > 0 {
                                Button("\(store.elsewhere) more \(store.elsewhere == 1 ? "needs" : "need") you in other projects") { store.pick(nil) }
                                    .buttonStyle(.plain)
                                    .font(.system(size: 12, weight: .semibold))
                                    .foregroundStyle(theme.needsYou)
                                    .padding(.horizontal, 14)
                                    .padding(.vertical, 4)
                            }
                        } header: {
                            HStack(spacing: 0) {
                                PanelTitle(text: "NEEDS YOU")
                                if failures.count > 1 {
                                    Button("Dismiss \(failures.count) failed runs") {
                                        for report in failures { store.dismiss(report.address) }
                                    }
                                    .buttonStyle(.plain)
                                    .font(.system(size: 11))
                                    .foregroundStyle(.dim)
                                    .padding(.trailing, 14)
                                }
                            }
                            .background(theme.background)
                        }
                    }
                    Section {
                        ForEach(store.feed.filter { store.isHere(store.home($0)) }) { card($0, urgent: false) }
                    } header: {
                        PanelTitle(text: "FEED")
                    }
                }
                .padding(.bottom, 12)
            }
            .onChange(of: store.selectedAsk) { _, ask in
                if let ask { withAnimation(.snappy(duration: 0.15)) { proxy.scrollTo(ask, anchor: .center) } }
            }
        }
        .focusable()
        .focused(focused)
        .focusEffectDisabled()
        .onChange(of: focused.wrappedValue) { _, isFocused in
            let open = store.asksHere.map(\.id)
            if !isFocused {
                store.selectedAsk = nil
            } else if store.selectedAsk.map({ !open.contains($0) }) ?? true {
                store.selectedAsk = open.first
            }
        }
        .onKeyPress { press in handle(press) }
    }

    private var failures: [Report] { store.urgentHere.flatMap(\.reports).filter(\.isFailure) }

    private func card(_ report: Report, urgent: Bool) -> some View {
        ReportCard(report: report, urgent: urgent, selected: selected, store: store)
    }

    private func handle(_ press: KeyPress) -> KeyPress.Result {
        switch (press.key, press.characters) {
        case (.escape, _): exit()
        case (.downArrow, _), (_, "j"): move(1)
        case (.upArrow, _), (_, "k"): move(-1)
        case (_, "o"): openEvidence()
        case (_, "x"):
            if let ask = store.asksHere.first(where: { $0.id == selected })?.ask { close(ask) { store.dismiss(ask.address) } }
        default:
            guard let digit = Int(press.characters), (1...9).contains(digit) else { return .ignored }
            answer(option: digit - 1)
        }
        return .handled
    }

    private func move(_ step: Int) {
        let open = store.asksHere.map(\.id)
        guard !open.isEmpty else { return }
        let index = selected.flatMap { open.firstIndex(of: $0) } ?? -step
        store.selectedAsk = open[min(max(index + step, 0), open.count - 1)]
    }

    private func openEvidence() {
        guard let item = store.asksHere.first(where: { $0.id == selected }),
              let evidence = item.report.evidence.first else { return }
        store.open(evidence)
    }

    private func answer(option: Int) {
        guard let ask = store.asksHere.first(where: { $0.id == selected })?.ask,
              ask.options.indices.contains(option) else { return }
        close(ask) { store.answer(ask.address, with: ask.options[option]) }
    }

    /// Then the next ask, so a run of asks is gone through without leaving the keys.
    private func close(_ ask: Ask, by action: () -> Void) {
        let open = store.asksHere
        guard let index = open.firstIndex(where: { $0.id == ask.address }) else { return }
        action()
        let rest = open.filter { $0.id != ask.address }
        store.selectedAsk = rest.isEmpty ? nil : rest[min(index, rest.count - 1)].id
    }
}

struct ReportCard: View {
    @Environment(\.theme) private var theme
    let report: Report
    let urgent: Bool
    let selected: String?
    let store: Store
    /// Shown after the run number, such as how long the run took.
    var detail: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                StateDot(state: report.status)
                Text([report.source, detail].compactMap { $0 }.joined(separator: " · "))
                Spacer(minLength: 0)
                Text(shortTime(report.date)).foregroundStyle(.dim)
                if urgent, report.isFailure {
                    CloseButton(label: "Dismiss", size: 18) { store.dismiss(report.address) }
                }
            }
            .font(.system(size: 11))
            .foregroundStyle(.dim)

            Text(report.headline)
                .font(.system(size: 13))
                .lineLimit(3)
            if let error = store.failed[report.address] {
                Text(error).font(.system(size: 11)).foregroundStyle(theme.failed)
            }

            ForEach(report.asks) { ask in
                AskLine(ask: ask, selected: ask.address == selected, store: store).id(ask.address)
            }

            // The mirror's runs are private: they have none.
            let hasSession = !report.isWork && report.agent != "mirror"
            if hasSession || !report.evidence.isEmpty {
                FlowLayout(spacing: 4) {
                    if hasSession {
                        Button("Session") { store.session = report.address }
                            .buttonStyle(.plain)
                            .font(.system(size: 11))
                            .foregroundStyle(theme.link)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(theme.fill(0.06), in: .rect(cornerRadius: 4))
                    }
                    ForEach(report.evidence, id: \.self) { address in
                        Button(evidenceLabel(address)) { store.open(address) }
                            .buttonStyle(.plain)
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundStyle(.dim)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(theme.fill(0.06), in: .rect(cornerRadius: 4))
                    }
                }
            }
        }
        .padding(10)
        .background(theme.fill(urgent ? 0.08 : 0.04), in: .rect(cornerRadius: 8))
        .padding(.horizontal, 10)
    }
}
