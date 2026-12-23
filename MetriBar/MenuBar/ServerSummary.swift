import MetriBarKit
import SwiftUI

/// Problem banner, key metrics, active alerts and containers of one server.
struct ServerSummary: View {
    let monitor: ServerMonitor
    let onShowSettings: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            if let problem = monitor.bannerProblem {
                ProblemBanner(problem: problem, monitor: monitor, onShowSettings: onShowSettings)
            }
            if monitor.snapshot.hasLoaded(.core) {
                Group {
                    MetricsSection(snapshot: monitor.snapshot)
                    ActiveAlertsSection(monitor: monitor)
                    ContainersSection(snapshot: monitor.snapshot)
                }
                .opacity(monitor.isStale ? 0.45 : 1)
                if monitor.isStale, let lastSuccess = monitor.lastSuccess {
                    Text("Showing values from \(Format.relative(lastSuccess)).")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            } else if monitor.bannerProblem == nil {
                HStack {
                    Spacer()
                    ProgressView().controlSize(.small)
                    Text("Connecting…").foregroundStyle(.secondary)
                    Spacer()
                }
                .padding(.vertical, 20)
            }
        }
        .padding(14)
    }

}

struct MetricsSection: View {
    let snapshot: ServerSnapshot

    /// Labels measured instead of a fixed width, so longer translations fit.
    var body: some View {
        MeterGroup {
            if let cpu = snapshot.cpu {
                MeterRow(title: String(localized: "CPU"), percent: cpu.value.total, level: cpu.level("total"))
            }
            if let memory = snapshot.memory {
                MeterRow(
                    title: String(localized: "Memory"), percent: memory.value.percent, level: memory.level("percent"),
                    detail: "\(Format.bytes(memory.value.used)) / \(Format.bytes(memory.value.total))")
            }
            if let disk = snapshot.fileSystems?.fullest {
                MeterRow(
                    title: String(localized: "Storage"), percent: disk.percent,
                    level: snapshot.fileSystems?.level("percent", item: disk.mntPoint ?? "") ?? .unknown,
                    detail: "\(disk.displayName ?? "") · \(Format.bytes(disk.used)) / \(Format.bytes(disk.size))")
            }
            if let load = snapshot.load?.value {
                HStack(spacing: 8) {
                    MeterLabel(title: String(localized: "Load"))
                    Text([load.min1, load.min5, load.min15].map(Format.load).joined(separator: " · "))
                        .monospacedDigit()
                    Spacer()
                    if let cores = load.cpucore {
                        Text("\(cores) cores").foregroundStyle(.secondary)
                    }
                }
                .accessibilityElement(children: .combine)
            }
            if let uptime = snapshot.uptime {
                HStack(spacing: 8) {
                    MeterLabel(title: String(localized: "Uptime"))
                    Text(Format.duration(uptime.duration)).monospacedDigit()
                }
                .accessibilityElement(children: .combine)
            }
        }
    }
}

/// Why the icon in the menu bar is not green: the rules that fire and the
/// incidents Glances has open. Not there without any.
struct ActiveAlertsSection: View {
    @Environment(AppModel.self) private var model
    @Environment(\.openWindow) private var openWindow
    let monitor: ServerMonitor
    private let limit = 3

    private struct Row: Identifiable {
        let id: Int
        let level: Level
        let subject: String
        let detail: String
    }

    var body: some View {
        let rows = rows
        if !rows.isEmpty {
            VStack(alignment: .leading, spacing: 4) {
                Text("Active Alerts")
                    .font(.subheadline.weight(.semibold))
                Group {
                    ForEach(rows.prefix(limit)) { row in
                        Button(action: showAlerts) { label(row) }
                            .help("Show the alerts in the dashboard")
                    }
                    if rows.count > limit {
                        Button("Show All \(rows.count) Alerts", action: showAlerts)
                    }
                }
                .buttonStyle(.menuRow)
                // Text in line with the other sections.
                .padding(.horizontal, -8)
            }
        }
    }

    private func label(_ row: Row) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Image(systemName: row.level.symbolName)
                .foregroundStyle(row.level.color)
                .imageScale(.small)
                .accessibilityLabel(AlertText.level(row.level))
            VStack(alignment: .leading, spacing: 1) {
                Text(row.subject)
                    .lineLimit(1)
                    .truncationMode(.middle)
                if !row.detail.isEmpty {
                    Text(row.detail)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
        }
        .font(.callout)
        .accessibilityElement(children: .combine)
    }

    private var rows: [Row] {
        let rules = monitor.ruleConditions.filter { $0.level >= .warning }.map { condition in
            (condition.level, NoticeText.subject(condition), NoticeText.value(condition) ?? "")
        }
        let incidents = monitor.snapshot.ongoingIncidents.map { incident in
            // The processes that used the most while it lasted: usually the cause.
            let since = incident.beginDate.map { String(localized: "Since \(Format.time($0))") }
            let top = incident.top.flatMap { $0.isEmpty ? nil : $0.joined(separator: ", ") }
            return (
                incident.level ?? .unknown,
                AlertText.subject(plugin: incident.plugin, field: incident.field, key: incident.key),
                [since, top].compactMap { $0 }.joined(separator: " · ")
            )
        }
        return (rules + incidents).enumerated().map {
            Row(id: $0.offset, level: $0.element.0, subject: $0.element.1, detail: $0.element.2)
        }
    }

    private func showAlerts() {
        model.dashboardSection = .alerts
        openDashboard(using: openWindow)
    }
}

struct ContainersSection: View {
    @Environment(AppModel.self) private var model
    @Environment(\.openWindow) private var openWindow
    let snapshot: ServerSnapshot
    private let limit = 6

    var body: some View {
        if let containers = snapshot.containers?.items {
            VStack(alignment: .leading, spacing: 6) {
                let running = containers.filter(\.isRunning).count
                Text("Containers \(running)/\(containers.count) running")
                    .font(.subheadline.weight(.semibold))
                if containers.isEmpty {
                    Text("No containers found. Does Glances have access to the Docker socket?")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(Array(sorted(containers).prefix(limit).enumerated()), id: \.offset) { _, container in
                        ContainerRow(container: container)
                    }
                    if containers.count > limit {
                        Button("Show All \(containers.count) Containers") {
                            model.dashboardSection = .containers
                            openDashboard(using: openWindow)
                        }
                        .buttonStyle(.menuRow)
                        // Text in line with the container names.
                        .padding(.horizontal, -8)
                    }
                }
            }
        } else if snapshot.plugins.isEmpty == false, !snapshot.plugins.contains("containers") {
            Text("The containers plugin is not active on this server.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    /// Unhealthy first, then running by CPU usage, then stopped.
    private func sorted(_ containers: [ContainerInfo]) -> [ContainerInfo] {
        containers.sorted { lhs, rhs in
            if lhs.isUnhealthy != rhs.isUnhealthy { return lhs.isUnhealthy }
            if lhs.isRunning != rhs.isRunning { return lhs.isRunning }
            return (lhs.cpuPercent ?? 0) > (rhs.cpuPercent ?? 0)
        }
    }
}

struct ContainerRow: View {
    let container: ContainerInfo

    @ScaledMetric(relativeTo: .callout) private var cpuWidth: CGFloat = 44
    @ScaledMetric(relativeTo: .callout) private var memoryWidth: CGFloat = 72

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: symbol)
                .foregroundStyle(color)
                .imageScale(.small)
                .accessibilityHidden(true)
            Text(container.name ?? "–")
                .lineLimit(1)
                .truncationMode(.middle)
            Spacer(minLength: 8)
            if container.isRunning {
                Text(Format.percent(container.cpuPercent))
                    .monospacedDigit()
                    .frame(width: cpuWidth, alignment: .trailing)
                Text(Format.bytes(container.memoryInUse))
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                    .frame(width: memoryWidth, alignment: .trailing)
            } else {
                Text(container.statusText).foregroundStyle(.secondary)
            }
        }
        .font(.callout)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(container.name ?? "")
        .accessibilityValue(accessibilityValue)
    }

    private var symbol: String {
        if container.isUnhealthy { return "exclamationmark.triangle.fill" }
        return container.isRunning ? "circle.fill" : "circle"
    }

    private var color: Color {
        if container.isUnhealthy { return .orange }
        return container.isRunning ? .green : .secondary
    }

    private var accessibilityValue: String {
        var parts = [container.statusText]
        if container.isRunning {
            parts.append(String(localized: "CPU \(Format.percent(container.cpuPercent))"))
            parts.append(String(localized: "Memory \(Format.bytes(container.memoryInUse))"))
        }
        return parts.joined(separator: ", ")
    }
}
