import MetriBarKit
import SwiftUI

/// The virtual machines of a server as cards, running ones first.
struct VirtualMachinesView: View {
    let monitor: ServerMonitor

    private struct Item: Identifiable {
        let id: Int
        let machine: VirtualMachine
    }

    var body: some View {
        let snapshot = monitor.snapshot
        if snapshot.lacksPlugin("vms") {
            PluginNotActiveView(plugin: "vms", systemImage: DashboardSection.virtualMachines.systemImage)
        } else if snapshot.virtualMachines == nil {
            FeedPlaceholder(monitor: monitor, feed: .virtualMachines)
        } else if items.isEmpty {
            ContentUnavailableView(
                "No Virtual Machines", systemImage: DashboardSection.virtualMachines.systemImage,
                description: Text("Glances finds the machines of libvirt (virsh) and Multipass."))
        } else {
            ScrollView {
                CardGrid(items: items) { card($0.machine) }
                    .padding()
            }
        }
    }

    private var items: [Item] {
        let machines = (monitor.snapshot.virtualMachines?.items ?? []).sorted { lhs, rhs in
            if lhs.isRunning != rhs.isRunning { return lhs.isRunning }
            return (lhs.name ?? "").localizedStandardCompare(rhs.name ?? "") == .orderedAscending
        }
        return machines.enumerated().map { Item(id: $0.offset, machine: $0.element) }
    }

    private func card(_ machine: VirtualMachine) -> some View {
        DashboardCard(
            title: machine.name ?? Format.placeholder, systemImage: DashboardSection.virtualMachines.systemImage
        ) {
            CountPill(
                count: nil, label: machine.status ?? Format.placeholder, color: machine.isRunning ? .green : .secondary)
        } content: {
            VStack(alignment: .leading, spacing: 10) {
                if machine.isRunning {
                    MeterGroup {
                        // Glances reports percent of one core.
                        MeterRow(
                            title: String(localized: "CPU"), percent: machine.cpuTime,
                            level: level("cpu_time", of: machine),
                            detail: machine.cores.map { String(localized: "\($0) cores") })
                        MeterRow(
                            title: String(localized: "Memory"), percent: machine.memoryPercent,
                            level: level("memory_percent", of: machine),
                            detail: "\(Format.bytes(machine.memoryUsage)) / \(Format.bytes(machine.memoryTotal))")
                        if machine.load1 != nil {
                            HStack(spacing: 8) {
                                MeterLabel(title: String(localized: "Load"))
                                Text(
                                    [machine.load1, machine.load5, machine.load15].map(Format.load)
                                        .joined(separator: " · "))
                            }
                            .accessibilityElement(children: .combine)
                        }
                    }
                }
                Text(footnote(machine))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .monospacedDigit()
        }
    }

    /// "Ubuntu 24.04 · 10.0.0.12 · QEMU 8.2.2"
    private func footnote(_ machine: VirtualMachine) -> String {
        [machine.release, machine.ipv4, machine.engineVersion ?? machine.engine]
            .compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · ")
    }

    private func level(_ field: String, of machine: VirtualMachine) -> Level {
        monitor.snapshot.virtualMachines?.level(field, item: machine.name ?? "") ?? .unknown
    }
}
