import MetriBarKit
import SwiftUI

enum DashboardSection: String, CaseIterable, Identifiable {
    case overview, history, storage, network, sensors, processes, containers, alerts

    var id: Self { self }

    var title: String {
        switch self {
        case .overview: String(localized: "Overview")
        case .history: String(localized: "History")
        case .storage: String(localized: "Storage")
        case .network: String(localized: "Network")
        case .sensors: String(localized: "Sensors")
        case .processes: String(localized: "Processes")
        case .containers: String(localized: "Containers")
        case .alerts: String(localized: "Alerts")
        }
    }

    var systemImage: String {
        switch self {
        case .overview: "square.grid.2x2"
        case .history: "chart.xyaxis.line"
        case .storage: "internaldrive"
        case .network: "network"
        case .sensors: "thermometer.medium"
        case .processes: "list.bullet.rectangle"
        case .containers: "shippingbox"
        case .alerts: "bell"
        }
    }

    /// Feeds the section needs while it is visible.
    var feeds: Set<Feed> {
        switch self {
        case .overview: [.core, .overview, .containers, .alerts, .sensors, .storage, .network, .history]
        case .history: [.core, .history]
        case .storage: [.core, .storage]
        case .network: [.core, .network]
        case .sensors: [.core, .sensors]
        case .processes: [.core, .processes]
        case .containers: [.core, .containers]
        case .alerts: [.core, .alerts]
        }
    }

    /// ⌘1 … ⌘8
    var shortcut: Character {
        Character(String((Self.allCases.firstIndex(of: self) ?? 0) + 1))
    }
}

extension FocusedValues {
    /// Server shown in the focused dashboard, for the menu commands.
    @Entry var dashboardMonitor: ServerMonitor?
    /// Whether the process inspector is shown, while the processes are.
    @Entry var processInspector: Binding<Bool>?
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
