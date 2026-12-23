import MetriBarKit
import SwiftUI

/// The servers tab: one row per server with its state and key values.
struct IPhoneServerListView: View {
    @Environment(AppModel.self) private var model
    @State private var editing: ServerSheetItem?
    @State private var removal: ServerConfig?

    var body: some View {
        Group {
            if model.center.monitors.isEmpty {
                ContentUnavailableView {
                    Label("No Servers", systemImage: "server.rack")
                } description: {
                    Text("Add a Glances 5 server to see its metrics and status here.")
                } actions: {
                    Button("Add Server…") { model.isAddingServer = true }
                        .buttonStyle(.borderedProminent)
                    Button("Try with Demo Data") { model.addDemoServer() }
                }
            } else {
                List {
                    ForEach(model.center.monitors) { monitor in
                        NavigationLink(value: IPhoneRoute.server(monitor.id)) {
                            ServerRow(monitor: monitor)
                        }
                        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                            Button("Delete", systemImage: "trash", role: .destructive) {
                                removal = monitor.config
                            }
                            Button(
                                monitor.config.notificationsEnabled ? "Mute" : "Unmute",
                                systemImage: monitor.config.notificationsEnabled ? "bell.slash" : "bell"
                            ) {
                                toggleNotifications(monitor.id)
                            }
                            .tint(.indigo)
                        }
                        .swipeActions(edge: .leading) {
                            Button("Edit", systemImage: "pencil") { editing = ServerSheetItem(id: monitor.id) }
                                .tint(.blue)
                        }
                        .contextMenu {
                            Button("Edit Server…", systemImage: "pencil") { editing = ServerSheetItem(id: monitor.id) }
                            if let url = monitor.config.url.webURL, monitor.config.url != DemoServer.url {
                                Link(destination: url) {
                                    Label("Open Glances Web UI", systemImage: "safari")
                                }
                            }
                            Button("Copy Address", systemImage: "doc.on.doc") {
                                Clipboard.copy(monitor.config.url.absoluteString)
                            }
                            Divider()
                            Button("Delete…", systemImage: "trash", role: .destructive) {
                                removal = monitor.config
                            }
                        }
                    }
                    .onMove { model.move(fromOffsets: $0, toOffset: $1) }
                }
                .refreshable { await model.center.refreshedAll() }
            }
        }
        .navigationTitle("Servers")
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button("Add Server", systemImage: "plus") { model.isAddingServer = true }
            }
        }
        .sheet(item: $editing) { item in
            AddServerSheet(editingServerID: item.id)
        }
        .serverRemovalConfirmation($removal)
    }

    private func toggleNotifications(_ id: UUID) {
        guard var config = model.server(id) else { return }
        config.notificationsEnabled.toggle()
        try? model.save(config, password: .keep)
    }
}

/// Name, address, state and key values of a server.
private struct ServerRow: View {
    let monitor: ServerMonitor

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                HealthBadge(health: monitor.config.isEnabled ? monitor.health : .unknown)
                VStack(alignment: .leading, spacing: 2) {
                    Text(monitor.displayName)
                        .font(.headline)
                    Text(monitor.config.url.host() ?? monitor.config.url.absoluteString)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                .lineLimit(1)
                Spacer(minLength: 8)
                if let status {
                    Text(status)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
            }
            if monitor.config.isEnabled, monitor.health != .offline, !values.isEmpty {
                // As many values as fit, in their order of importance.
                ViewThatFits(in: .horizontal) {
                    ForEach([4, 3, 2], id: \.self) { count in
                        HStack(spacing: 12) {
                            ForEach(values.prefix(count), id: \.self) { ValueView(value: $0) }
                        }
                    }
                }
                .font(.subheadline)
                .monospacedDigit()
                .padding(.leading, 22)
            }
        }
        .padding(.vertical, 2)
        .accessibilityElement(children: .combine)
    }

    /// Why the values are missing, if they are.
    private var status: String? {
        if !monitor.config.isEnabled { return String(localized: "Paused") }
        if monitor.health == .offline { return monitor.health.label }
        if monitor.isStale { return String(localized: "Retrying…") }
        return nil
    }

    private var values: [ServerValue] {
        let snapshot = monitor.snapshot
        var values: [ServerValue] = []
        if let cpu = snapshot.cpu {
            values.append(
                ServerValue(
                    label: String(localized: "CPU"), text: Format.percent(cpu.value.total), level: cpu.level("total")))
        }
        if let memory = snapshot.memory {
            values.append(
                ServerValue(
                    label: String(localized: "RAM"), text: Format.percent(memory.value.percent),
                    level: memory.level("percent")))
        }
        if let disk = fullestDisk(snapshot) {
            values.append(
                ServerValue(label: String(localized: "Disk"), text: Format.percent(disk.percent), level: disk.level))
        }
        if let sensor = hottestSensor(snapshot) {
            values.append(
                ServerValue(
                    label: String(localized: "Temp"), text: Format.temperature(sensor.value, unit: sensor.unit),
                    level: snapshot.sensors?.level(of: sensor) ?? .unknown))
        }
        return values
    }

    private func fullestDisk(_ snapshot: ServerSnapshot) -> (percent: Double, level: Level)? {
        guard let collection = snapshot.fileSystems,
            let fullest = collection.items.max(by: { ($0.percent ?? 0) < ($1.percent ?? 0) }),
            let percent = fullest.percent
        else { return nil }
        return (percent, collection.level("percent", item: fullest.mntPoint ?? ""))
    }

    private func hottestSensor(_ snapshot: ServerSnapshot) -> Sensor? {
        snapshot.sensors?.items.filter { $0.kind == .temperature && $0.value != nil }
            .max { ($0.value ?? 0) < ($1.value ?? 0) }
    }
}

private struct ServerValue: Hashable {
    let label: String
    let text: String
    let level: Level
}

/// "CPU 18 %": the label secondary, the value primary. A warning shows as
/// a symbol, so the text never turns yellow.
private struct ValueView: View {
    let value: ServerValue

    var body: some View {
        HStack(spacing: 3) {
            Text(value.label).foregroundStyle(.secondary)
            Text(value.text)
            if value.level >= .warning {
                Image(systemName: value.level.symbolName)
                    .foregroundStyle(value.level.color)
                    .imageScale(.small)
            }
        }
        .fixedSize()
    }
}

extension View {
    /// Asks before a server and its saved password are removed.
    func serverRemovalConfirmation(_ server: Binding<ServerConfig?>) -> some View {
        modifier(ServerRemovalConfirmation(server: server))
    }
}

private struct ServerRemovalConfirmation: ViewModifier {
    @Environment(AppModel.self) private var model
    @Binding var server: ServerConfig?

    func body(content: Content) -> some View {
        content.confirmationDialog(
            String(localized: "Remove “\(server?.displayName ?? "")”?"),
            isPresented: Binding(get: { server != nil }, set: { if !$0 { server = nil } }),
            titleVisibility: .visible, presenting: server
        ) { config in
            Button("Remove", role: .destructive) { model.remove(config.id) }
        } message: { _ in
            Text("MetriBar forgets the server and deletes its saved password.")
        }
    }
}
