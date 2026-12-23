import MetriBarKit
import SwiftUI

/// The page of one server on iPhone: the overview cards, then a grouped
/// list of its sections, as in Health's summary. The card titles and the
/// rows push the sections.
struct IPhoneServerDetailView: View {
    let monitor: ServerMonitor

    @Environment(AppModel.self) private var model
    @Environment(\.pushRoute) private var push
    @Environment(\.openURL) private var openURL
    @State private var editing: ServerSheetItem?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                OverviewContent(monitor: monitor)
                    .opacity(monitor.isStale ? 0.5 : 1)
                SectionLinks(monitor: monitor)
                    .padding([.horizontal, .bottom])
            }
        }
        .background(DashboardCardStyle.background)
        #if DEBUG
            .defaultScrollAnchor(IOSDebugLaunch.scrollsToEnd ? .bottom : nil)
        #endif
        .safeAreaBar(edge: .top) {
            if let problem = monitor.bannerProblem {
                ProblemBanner(problem: problem, monitor: monitor) { editing = ServerSheetItem(id: monitor.id) }
                    .padding(.horizontal)
                    .padding(.bottom, 8)
            }
        }
        .navigationTitle(monitor.displayName)
        .navigationSubtitle(subtitle)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Menu("More", systemImage: "ellipsis") {
                    Button("Refresh", systemImage: "arrow.clockwise") { monitor.refresh() }
                    Button("Edit Server…", systemImage: "pencil") { editing = ServerSheetItem(id: monitor.id) }
                    if let url = monitor.config.url.webURL, monitor.config.url != DemoServer.url {
                        Button("Open Glances Web UI", systemImage: "safari") { openURL(url) }
                    }
                }
            }
        }
        .refreshable { await monitor.refreshed() }
        .sheet(item: $editing) { item in
            AddServerSheet(editingServerID: item.id)
        }
        .task {
            await monitor.keepActive(DashboardSection.overview.feeds)
        }
        .environment(
            \.openDashboardSection,
            OpenDashboardSectionAction { [id = monitor.id, push] section in push?(.section(id, section)) })
    }

    /// The system and how long it runs, or why there are no values.
    private var subtitle: String {
        let snapshot = monitor.snapshot
        let system = snapshot.system.flatMap { $0.linuxDistro ?? $0.osName }
        let uptime = snapshot.uptime.map { String(localized: "up \(Format.duration($0.duration))") }
        return [system, uptime].compactMap { $0 }.joined(separator: " · ")
    }
}

/// Every section of the server with a short summary, as rows of an inset
/// grouped list below the cards.
private struct SectionLinks: View {
    let monitor: ServerMonitor

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Details")
                .font(.title3.bold())
                .padding(.horizontal, 4)
                .accessibilityAddTraits(.isHeader)
            VStack(spacing: 0) {
                ForEach(Array(sections.enumerated()), id: \.element) { index, section in
                    if index > 0 {
                        Divider().padding(.leading, 56)
                    }
                    NavigationLink(value: IPhoneRoute.section(monitor.id, section)) {
                        SectionRow(section: section, summary: summary(section))
                    }
                    .buttonStyle(GroupedRowButtonStyle())
                }
            }
            .background(DashboardCardStyle.fill)
            .clipShape(RoundedRectangle(cornerRadius: DashboardCardStyle.cornerRadius, style: .continuous))
        }
        .padding(.top, 8)
    }

    private var sections: [DashboardSection] {
        DashboardSection.available(in: monitor.snapshot).filter { $0 != .overview }
    }

    /// A word or number per section, like the values in Settings.
    private func summary(_ section: DashboardSection) -> String? {
        let snapshot = monitor.snapshot
        switch section {
        case .overview, .history, .network, .ports, .sensors, .virtualMachines:
            return nil
        case .storage:
            let count = snapshot.fileSystems?.items.count
            return count.map { String(localized: "\($0) file systems") }
        case .processes:
            return snapshot.processCount?.total.map { String(localized: "\($0) processes") }
        case .containers:
            guard let items = snapshot.containers?.items, !items.isEmpty else { return nil }
            return String(localized: "\(items.filter(\.isRunning).count) of \(items.count) running")
        case .alerts:
            let ongoing = snapshot.ongoingIncidents.count
            return ongoing > 0 ? String(localized: "\(ongoing) active") : nil
        }
    }
}

private struct SectionRow: View {
    let section: DashboardSection
    let summary: String?

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: section.systemImage)
                .foregroundStyle(.tint)
                .frame(width: 28)
            Text(section.title)
                .foregroundStyle(.primary)
            Spacer(minLength: 8)
            if let summary {
                Text(summary)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Image(systemName: "chevron.forward")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(.tertiary)
        }
        .padding(.horizontal, 16)
        .frame(minHeight: 52)
        .contentShape(.rect)
    }
}

/// The highlight of a tapped list row, for rows outside a `List`.
struct GroupedRowButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .background(configuration.isPressed ? Color(uiColor: .systemFill) : .clear)
    }
}
