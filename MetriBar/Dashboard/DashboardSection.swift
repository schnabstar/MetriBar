import MetriBarKit
import SwiftUI

enum DashboardSection: String, CaseIterable, Identifiable {
    case overview, history, storage, network, ports, sensors, processes, containers, virtualMachines, alerts

    var id: Self { self }

    var title: String {
        switch self {
        case .overview: String(localized: "Overview")
        case .history: String(localized: "History")
        case .storage: String(localized: "Storage")
        case .network: String(localized: "Network")
        case .ports: String(localized: "Port Checks")
        case .sensors: String(localized: "Sensors")
        case .processes: String(localized: "Processes")
        case .containers: String(localized: "Containers")
        case .virtualMachines: String(localized: "Virtual Machines")
        case .alerts: String(localized: "Alerts")
        }
    }

    var systemImage: String {
        switch self {
        case .overview: "square.grid.2x2"
        case .history: "chart.xyaxis.line"
        case .storage: "internaldrive"
        case .network: "network"
        case .ports: "point.3.connected.trianglepath.dotted"
        case .sensors: "thermometer.medium"
        case .processes: "list.bullet.rectangle"
        case .containers: "shippingbox"
        case .virtualMachines: "macwindow.on.rectangle"
        case .alerts: "bell"
        }
    }

    /// Feeds the section needs while it is visible.
    var feeds: Set<Feed> {
        switch self {
        case .overview: [.core, .overview, .containers, .alerts, .sensors, .storage, .network, .history]
        // Storage and network for the names of the items.
        case .history: [.core, .history, .itemHistory, .storage, .network]
        case .storage: [.core, .storage, .storageHealth]
        case .network: [.core, .network]
        case .ports: [.core, .ports]
        case .sensors: [.core, .sensors]
        case .processes: [.core, .processes]
        case .containers: [.core, .containers]
        case .virtualMachines: [.core, .virtualMachines]
        case .alerts: [.core, .alerts]
        }
    }

    /// ⌘1 … ⌘8 for the sections every server has, ⌘9 and ⌘0 for the others.
    var shortcut: Character {
        switch self {
        case .overview: "1"
        case .history: "2"
        case .storage: "3"
        case .network: "4"
        case .sensors: "5"
        case .processes: "6"
        case .containers: "7"
        case .alerts: "8"
        case .ports: "9"
        case .virtualMachines: "0"
        }
    }

    /// The sections to list for a server: without those whose plugin few
    /// servers have, unless this one does.
    static func available(in snapshot: ServerSnapshot?) -> [DashboardSection] {
        let plugins = snapshot?.plugins ?? []
        return allCases.filter { section in
            switch section {
            case .ports: plugins.contains("ports")
            case .virtualMachines: plugins.contains("vms")
            default: true
            }
        }
    }
}

extension FocusedValues {
    /// Server shown in the focused dashboard, for the menu commands.
    @Entry var dashboardMonitor: ServerMonitor?
    /// Whether the inspector is shown, in a section that has one.
    @Entry var detailInspector: Binding<Bool>?
}

/// Opens a section of the server on screen. The iPhone pushes the section
/// onto its navigation stack; without this action, cards change the
/// selected section, as in the Mac and iPad sidebars.
struct OpenDashboardSectionAction: Sendable {
    let handler: @MainActor @Sendable (DashboardSection) -> Void

    @MainActor
    func callAsFunction(_ section: DashboardSection) {
        handler(section)
    }
}

extension EnvironmentValues {
    @Entry var openDashboardSection: OpenDashboardSectionAction?
}
