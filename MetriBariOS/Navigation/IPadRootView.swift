import MetriBarKit
import SwiftUI

/// Servers, sections and the selected section in three columns, as in Mail.
/// The commands of the menu bar (iPadOS 26) and the keyboard come from
/// `IOSCommands`.
struct IPadRootView: View {
    @Environment(AppModel.self) private var model
    @Environment(WindowState.self) private var window
    @Environment(\.openWindow) private var openWindow
    @Environment(\.supportsMultipleWindows) private var supportsMultipleWindows
    @State private var columnVisibility: NavigationSplitViewVisibility = .all

    var body: some View {
        @Bindable var window = window
        NavigationSplitView(columnVisibility: $columnVisibility) {
            serverSidebar
                .navigationTitle("Servers")
                .navigationSplitViewColumnWidth(min: 220, ideal: 260, max: 320)
                .toolbar {
                    ToolbarItemGroup(placement: .primaryAction) {
                        Button("Settings", systemImage: "gear") { window.isShowingSettings = true }
                        Button("Add Server", systemImage: "plus") { window.isAddingServer = true }
                    }
                }
        } content: {
            if let monitor = window.monitor(in: model) {
                sectionList(monitor: monitor)
                    .navigationTitle(monitor.displayName)
                    .navigationSplitViewColumnWidth(min: 200, ideal: 230, max: 280)
            } else {
                ContentUnavailableView("No Server Selected", systemImage: "server.rack")
            }
        } detail: {
            if let monitor = window.monitor(in: model) {
                IPadDetailView(monitor: monitor, section: window.section)
                    .id(monitor.id)
            } else {
                ContentUnavailableView {
                    Label("No Servers", systemImage: "server.rack")
                } description: {
                    Text("Add a Glances 5 server to see its details here.")
                } actions: {
                    Button("Add Server…") { window.isAddingServer = true }
                        .buttonStyle(.borderedProminent)
                    Button("Try with Demo Data") { model.addDemoServer() }
                }
            }
        }
        .sheet(isPresented: $window.isAddingServer) {
            AddServerSheet()
        }
        .sheet(isPresented: $window.isShowingSettings) {
            NavigationStack {
                IOSSettingsView()
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) {
                            Button(role: .close) { window.isShowingSettings = false }
                        }
                    }
            }
        }
    }

    private var serverSidebar: some View {
        let selection = Binding(
            get: { window.monitor(in: model)?.id },
            set: { if let id = $0 { window.serverID = id } })
        return List(selection: selection) {
            ForEach(model.center.monitors) { monitor in
                Label {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(monitor.displayName)
                        Text(monitor.config.url.host() ?? monitor.config.url.absoluteString)
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                    .lineLimit(1)
                } icon: {
                    HealthBadge(health: monitor.config.isEnabled ? monitor.health : .unknown)
                }
                .tag(monitor.id)
                .contextMenu {
                    if supportsMultipleWindows {
                        Button("Open in New Window", systemImage: "macwindow.badge.plus") {
                            openWindow(value: WindowTarget(serverID: monitor.id))
                        }
                    }
                }
            }
        }
    }

    private func sectionList(monitor: ServerMonitor) -> some View {
        let selection = Binding<DashboardSection?>(
            get: { window.section },
            set: { if let section = $0 { window.section = section } }
        )
        return List(DashboardSection.available(in: monitor.snapshot), selection: selection) { section in
            Label(section.title, systemImage: section.systemImage)
                .tag(section)
        }
    }
}

/// The selected section of a server, titled with the section and the
/// server below it.
private struct IPadDetailView: View {
    let monitor: ServerMonitor
    let section: DashboardSection

    @Environment(WindowState.self) private var window
    @State private var editing: ServerSheetItem?

    var body: some View {
        content
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .opacity(monitor.isStale ? 0.5 : 1)
            .safeAreaBar(edge: .top) {
                if let problem = monitor.bannerProblem {
                    ProblemBanner(problem: problem, monitor: monitor) {
                        editing = ServerSheetItem(id: monitor.id)
                    }
                    .padding([.horizontal, .bottom])
                }
            }
            .navigationTitle(section.title)
            .navigationSubtitle(monitor.displayName)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    Button("Refresh", systemImage: "arrow.clockwise") { monitor.refresh() }
                }
            }
            .refreshable { await monitor.refreshed() }
            .sheet(item: $editing) { item in
                AddServerSheet(editingServerID: item.id)
            }
            .focusedSceneValue(\.dashboardMonitor, monitor)
            .environment(\.openDashboardSection, OpenDashboardSectionAction { [window] in window.section = $0 })
            .task(id: section) {
                await monitor.keepActive(section.feeds)
            }
    }

    /// Cards on the grouped background; tables edge to edge.
    @ViewBuilder
    private var content: some View {
        switch section {
        case .overview:
            ScrollView { OverviewContent(monitor: monitor) }
                .background(DashboardCardStyle.background)
        case .history:
            HistoryView(monitor: monitor)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(DashboardCardStyle.background)
        case .sensors:
            SensorsView(monitor: monitor)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(DashboardCardStyle.background)
        case .storage:
            StorageView(monitor: monitor)
                .background(DashboardCardStyle.background)
        case .network:
            NetworkView(monitor: monitor)
        case .ports:
            PortsView(monitor: monitor)
        case .virtualMachines:
            VirtualMachinesView(monitor: monitor)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(DashboardCardStyle.background)
        case .processes:
            ProcessesView(monitor: monitor)
        case .containers:
            ContainersView(monitor: monitor)
        case .alerts:
            AlertsView(monitor: monitor)
        }
    }
}
