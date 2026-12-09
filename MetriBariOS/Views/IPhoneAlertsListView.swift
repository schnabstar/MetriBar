import MetriBarKit
import SwiftUI

/// What needs attention on all servers: servers that cannot be read, rules
/// that fire and ongoing incidents, grouped by server. A row opens the
/// alerts of its server.
struct IPhoneAlertsListView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let groups = AlertItem.groups(in: model)
        List {
            ForEach(groups, id: \.monitor.id) { group in
                Section {
                    ForEach(group.items) { item in
                        NavigationLink(value: IPhoneRoute.section(group.monitor.id, .alerts)) {
                            AlertItemRow(item: item)
                        }
                    }
                } header: {
                    Label {
                        Text(group.monitor.displayName)
                    } icon: {
                        HealthBadge(health: group.monitor.health)
                    }
                }
            }
        }
        .overlay {
            if groups.isEmpty {
                ContentUnavailableView {
                    Label("No Alerts", systemImage: "checkmark.circle")
                } description: {
                    Text("Your servers report no problems.")
                }
            }
        }
        .refreshable { await model.center.refreshedAll() }
        .navigationTitle("Alerts")
    }
}

/// One thing that needs attention on a server.
enum AlertItem: Identifiable, Hashable {
    case offline
    case rule(Condition)
    case incident(index: Int, AlertIncident)

    var id: String {
        switch self {
        case .offline: "offline"
        case .rule(let condition): "rule-\(condition.hashValue)"
        case .incident(let index, _): "incident-\(index)"
        }
    }

    static func == (lhs: AlertItem, rhs: AlertItem) -> Bool { lhs.id == rhs.id }
    func hash(into hasher: inout Hasher) { hasher.combine(id) }

    @MainActor
    static func groups(in model: AppModel) -> [(monitor: ServerMonitor, items: [AlertItem])] {
        model.center.monitors.filter(\.config.isEnabled).compactMap { monitor in
            let items = items(of: monitor)
            return items.isEmpty ? nil : (monitor, items)
        }
    }

    /// The number for the badge of the Alerts tab.
    @MainActor
    static func count(in model: AppModel) -> Int {
        groups(in: model).reduce(0) { $0 + $1.items.count }
    }

    @MainActor
    private static func items(of monitor: ServerMonitor) -> [AlertItem] {
        if monitor.health == .offline { return [.offline] }
        let rules = monitor.ruleConditions.filter { $0.level >= .warning }.map(AlertItem.rule)
        let incidents = (monitor.snapshot.incidents?.incidents ?? []).enumerated()
            .filter { $0.element.ongoing == true }
            .map { AlertItem.incident(index: $0.offset, $0.element) }
        return rules + incidents
    }
}

private struct AlertItemRow: View {
    let item: AlertItem

    var body: some View {
        switch item {
        case .offline:
            Label {
                Text("Cannot be reached")
            } icon: {
                Image(systemName: "network.slash").foregroundStyle(.secondary)
            }
        case .rule(let condition):
            RuleConditionRow(condition: condition)
        case .incident(_, let incident):
            IncidentRow(incident: incident)
        }
    }
}
