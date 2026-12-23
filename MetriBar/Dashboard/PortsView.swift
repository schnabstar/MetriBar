import MetriBarKit
import SwiftUI

/// The ports, hosts and web addresses Glances tests, failures first.
struct PortsView: View {
    let monitor: ServerMonitor

    private struct Item: Identifiable {
        let id: Int
        let check: PortCheck
        let level: Level
    }

    var body: some View {
        let snapshot = monitor.snapshot
        if snapshot.lacksPlugin("ports") {
            PluginNotActiveView(plugin: "ports", systemImage: DashboardSection.ports.systemImage)
        } else if snapshot.ports == nil {
            FeedPlaceholder(monitor: monitor, feed: .ports)
        } else if items.isEmpty {
            ContentUnavailableView(
                "No Port Checks", systemImage: DashboardSection.ports.systemImage,
                description: Text("Glances tests the ports and web addresses in the [ports] section of glances.conf."))
        } else {
            List(items) { item in
                StatusRow(
                    name: item.check.displayName ?? Format.placeholder,
                    detail: item.check.address == item.check.displayName ? "" : item.check.address ?? "",
                    level: item.level, value: outcome(item.check)
                )
                .padding(.vertical, 4)
                .accessibilityElement(children: .combine)
            }
        }
    }

    private var items: [Item] {
        let ports = monitor.snapshot.ports
        return (ports?.items ?? []).enumerated()
            .map { index, check in
                let level = ports?.level("status", item: check.indice ?? "") ?? .unknown
                return Item(id: index, check: check, level: check.outcome == .pending ? .unknown : level)
            }
            .sorted { ($0.level, $1.id) > ($1.level, $0.id) }
    }

    private func outcome(_ check: PortCheck) -> String {
        switch check.outcome {
        case .pending: String(localized: "Not tested yet")
        case .noAnswer: String(localized: "No answer")
        case .answered(let seconds): milliseconds(seconds)
        case .http(let status, let seconds):
            ["HTTP \(status)", seconds.map(milliseconds)].compactMap { $0 }.joined(separator: " · ")
        }
    }

    private func milliseconds(_ seconds: Double) -> String {
        let value = seconds * 1000
        return "\(Format.number(value, fractionDigits: value < 10 ? 1 : 0)) ms"
    }
}
