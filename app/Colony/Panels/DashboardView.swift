import SwiftUI

/// A dashboard the coordinator wrote, counted by the daemon now and whenever work moves.
struct DashboardView: View {
    let dashboard: Dashboard
    let store: Store
    @Environment(\.theme) private var theme
    @State private var repo: String?
    @State private var figures: Figures?
    @State private var error: String?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                header
                if let repos = figures?.repos, repos.count > 1 {
                    FlowLayout(spacing: 5) {
                        scope("All repositories", nil)
                        ForEach(repos, id: \.self) { scope($0, $0) }
                    }
                }
                if let error { Text(error).font(.system(size: 13)).foregroundStyle(theme.failed) }
                if let figures { blocks(Array(zip(dashboard.blocks, figures.results))) }
            }
            .padding(.horizontal, 24)
            .padding(.vertical, 20)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .background(theme.panel)
        .onChange(of: dashboard) { figures = nil }
        .onChange(of: store.scope) { repo = nil }
        .task(id: Counted(
            dashboard: dashboard, repo: repo, scope: store.scope, homes: store.projects.map(\.repos),
            steps: (store.work ?? []).map(\.history.count)
        )) {
            do {
                figures = try await store.figures(dashboard, repo: repo)
                error = nil
            } catch is CancellationError {
            } catch {
                self.error = String(describing: error)
            }
        }
    }

    /// What the figures depend on.
    private struct Counted: Equatable {
        let dashboard: Dashboard
        let repo: String?
        let scope: Int64?
        /// Which repositories are in which project.
        let homes: [[String]]
        let steps: [Int]
    }

    private var header: some View {
        HStack(alignment: .top, spacing: 8) {
            VStack(alignment: .leading, spacing: 5) {
                Text(dashboard.name).font(.system(size: 20, weight: .semibold))
                Text([store.projects.isEmpty ? nil : store.scope.map(store.projectName) ?? "All projects", dashboard.span]
                    .compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · "))
                    .font(.system(size: 12)).foregroundStyle(.dim)
            }
            Spacer(minLength: 0)
            if store.isKept(dashboard) {
                Button("Kept in sidebar") { store.tell("remove_dashboard", ["name": dashboard.name]) }
                    .buttonStyle(Pill())
                    .help("Remove it from the sidebar")
            } else if let message = store.chat?.messages.last(where: { $0.dashboard == dashboard }) {
                Button("Keep") { store.tell("keep_dashboard", ["message": message.id]) }
                    .buttonStyle(Pill())
                    .help("Keep it in the sidebar")
            }
            CloseButton(label: "Close dashboard") { store.dashboard = nil }
        }
    }

    private func scope(_ name: String, _ value: String?) -> some View {
        Button(name) { repo = value }
            .buttonStyle(.plain)
            .font(.system(size: 12, weight: .semibold))
            .padding(.horizontal, 11)
            .padding(.vertical, 5)
            .foregroundStyle(repo == value ? theme.background : theme.ink)
            .background(repo == value ? theme.ink : theme.fill(0.1), in: .capsule)
            .accessibilityAddTraits(repo == value ? .isSelected : [])
    }

    @ViewBuilder private func blocks(_ all: [(Dashboard.Block, Figures.Result)]) -> some View {
        let tiles = all.filter { $0.0.kind == "number" }
        if !tiles.isEmpty {
            FlowLayout(spacing: 32) {
                ForEach(Array(tiles.enumerated()), id: \.offset) { _, tile in
                    VStack(alignment: .leading, spacing: 4) {
                        Text((tile.1.rows?.first?.first ?? .none).shown(tile.0.unit)).font(.system(size: 26, weight: .semibold))
                        Text(tile.0.title).font(.system(size: 12)).foregroundStyle(.dim)
                        failure(tile.1)
                    }
                    .accessibilityElement(children: .combine)
                }
            }
        }
        ForEach(Array(all.filter { $0.0.kind != "number" }.enumerated()), id: \.offset) { _, entry in
            VStack(alignment: .leading, spacing: 12) {
                Text(entry.0.title).font(.system(size: 14, weight: .semibold)).accessibilityAddTraits(.isHeader)
                failure(entry.1)
                if entry.1.rows?.isEmpty == true {
                    Text("Nothing to count yet.").font(.system(size: 12)).foregroundStyle(.dim)
                } else if entry.0.kind == "bars" {
                    bars(entry.1.rows ?? [], unit: entry.0.unit)
                } else {
                    table(entry.1)
                }
            }
        }
    }

    @ViewBuilder private func failure(_ result: Figures.Result) -> some View {
        if let error = result.error {
            Text("This could not be counted: \(error)").font(.system(size: 12)).foregroundStyle(theme.failed)
        }
    }

    private func bars(_ rows: [[Figures.Cell]], unit: String?) -> some View {
        let rows = rows.filter { $0.count > 1 }
        let top = rows.compactMap { $0[1].number }.max() ?? 0
        return VStack(spacing: 7) {
            ForEach(Array(rows.enumerated()), id: \.offset) { _, row in
                HStack(spacing: 12) {
                    Text(row[0].shown()).lineLimit(2).multilineTextAlignment(.trailing).frame(width: 118, alignment: .trailing)
                    GeometryReader { geo in
                        HStack(spacing: 8) {
                            UnevenRoundedRectangle(bottomTrailingRadius: 4, topTrailingRadius: 4)
                                .fill(theme.chart)
                                .frame(width: top > 0 ? geo.size.width * 0.8 * max(row[1].number ?? 0, 0) / top : 0, height: 16)
                            Text(row[1].shown(unit)).fixedSize()
                        }
                        .frame(maxHeight: .infinity)
                    }
                    .frame(height: 16)
                }
                .font(.system(size: 12))
                .accessibilityElement(children: .combine)
            }
        }
    }

    private func table(_ result: Figures.Result) -> some View {
        Grid(alignment: .leadingFirstTextBaseline, horizontalSpacing: 18, verticalSpacing: 7) {
            GridRow {
                ForEach(Array((result.columns ?? []).enumerated()), id: \.offset) {
                    Text($1.replacingOccurrences(of: "_", with: " ")).foregroundStyle(.dim)
                }
            }
            ForEach(Array((result.rows ?? []).enumerated()), id: \.offset) { _, row in
                GridRow { ForEach(Array(row.enumerated()), id: \.offset) { Text($1.shown()) } }
            }
        }
        .font(.system(size: 12))
        .textSelection(.enabled)
    }
}
