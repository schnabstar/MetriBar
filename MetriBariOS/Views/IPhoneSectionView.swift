import MetriBarKit
import SwiftUI

/// One section of a server, pushed from its page. Lists use the system's
/// inset grouped style; charts and cards sit on the grouped background.
struct IPhoneSectionView: View {
    let monitor: ServerMonitor
    let section: DashboardSection

    var body: some View {
        content
            .opacity(monitor.isStale ? 0.5 : 1)
            .navigationTitle(section.title)
            .navigationSubtitle(monitor.displayName)
            .navigationBarTitleDisplayMode(.inline)
            .refreshable { await monitor.refreshed() }
            .task {
                await monitor.keepActive(section.feeds)
            }
    }

    @ViewBuilder
    private var content: some View {
        switch section {
        case .overview:
            IPhoneServerDetailView(monitor: monitor)
        case .history:
            HistoryView(monitor: monitor)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(DashboardCardStyle.background)
        case .storage:
            CompactStorageView(monitor: monitor)
        case .network:
            CompactNetworkView(monitor: monitor)
        case .ports:
            PortsView(monitor: monitor)
        case .virtualMachines:
            VirtualMachinesView(monitor: monitor)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(DashboardCardStyle.background)
        case .sensors:
            CompactSensorsView(monitor: monitor)
        case .processes:
            CompactProcessesView(monitor: monitor)
        case .containers:
            CompactContainersView(monitor: monitor)
        case .alerts:
            CompactAlertsView(monitor: monitor)
        }
    }
}
