import MetriBarKit
import SwiftUI

/// Sortable table with a trailing inspector for the selected container, on
/// the Mac and the iPad.
struct ContainersView: View {
    let monitor: ServerMonitor

    @State private var sortOrder = [KeyPathComparator(\ContainerTableRow.cpu, order: .reverse)]
    @State private var search = ""
    @State private var runningOnly = false
    @State private var selection: ContainerTableRow.ID?
    @State private var width = TableWidth.wide
    @SceneStorage("showsContainerInspector") private var showsInspector = false

    var body: some View {
        if monitor.snapshot.lacksPlugin("containers") {
            ContentUnavailableView(
                "Containers Plugin Not Active", systemImage: "shippingbox",
                description: Text("Glances on this server does not publish container data."))
        } else if monitor.snapshot.containers == nil {
            FeedPlaceholder(monitor: monitor, feed: .containers)
        } else if monitor.snapshot.containers?.items.isEmpty == true {
            ContentUnavailableView(
                "No Containers", systemImage: "shippingbox",
                description: Text("Glances reports no containers. Does it have access to the Docker or Podman socket?"))
        } else {
            table
        }
    }

    /// The columns people compare come first, so they fit into the window
    /// without scrolling. The inspector shows the rest, such as the limits.
    private var table: some View {
        Table(rows, selection: $selection, sortOrder: $sortOrder) {
            TableColumn("Name", value: \.name) { row in
                Label {
                    Text(row.name)
                } icon: {
                    Image(systemName: row.symbol).foregroundStyle(row.color).imageScale(.small)
                        .accessibilityLabel(row.status)
                }
            }
            .width(min: 120, ideal: 150)
            if width == .wide {
                TableColumn("Status", value: \.status).width(min: 60, ideal: 60)
            }
            TableColumn("CPU", value: \.cpu) { Text($0.isRunning ? Format.percent($0.cpu) : Format.placeholder) }
                .width(min: 50, ideal: 50)
                .alignment(.numeric)
            TableColumn("Memory", value: \.memory) { Text($0.isRunning ? Format.bytes($0.memory) : Format.placeholder) }
                .width(min: 70, ideal: 72)
                .alignment(.numeric)
            TableColumn("Up", value: \.started) { Text($0.uptimeText) }
                .width(min: 60, ideal: 62)
                .alignment(.numeric)
            if width == .wide {
                TableColumn("Network", value: \.network) { Text($0.networkText) }
                    .width(min: 120, ideal: 170)
                    .alignment(.numeric)
                #if os(macOS)
                    TableColumn("Disk I/O", value: \.io) { Text($0.ioText) }
                        .width(min: 120, ideal: 150)
                        .alignment(.numeric)
                #endif
            }
            // An iPad has no room for these; the inspector shows them.
            #if os(macOS)
                TableColumn("Image", value: \.image)
                TableColumn("Ports", value: \.ports)
            #endif
        }
        .monospacedDigit()
        .measuresTableWidth($width)
        .contextMenu(forSelectionType: ContainerTableRow.ID.self) { ids in
            if let id = ids.first, let row = rows.first(where: { $0.id == id }) {
                Button("Show Details") { showDetails(id) }
                Divider()
                Button("Copy Name") { Clipboard.copy(row.name) }
                if !row.ports.isEmpty {
                    Button("Copy Ports") { Clipboard.copy(row.ports) }
                }
            }
        } primaryAction: { ids in
            if let id = ids.first { showDetails(id) }
        }
        .scrollEdgeEffectStyle(.hard, for: .top)
        .searchable(text: $search, prompt: Text("Name or image"))
        .inspector(isPresented: $showsInspector) {
            inspector
                .inspectorColumnWidth(min: 250, ideal: 300)
        }
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Toggle(isOn: $runningOnly) {
                    Label("Running Only", systemImage: "line.3.horizontal.decrease")
                }
                .help("Show only running containers")
            }
            ToolbarItem(placement: .primaryAction) {
                // View › Show Details (⌥⌘I) toggles it from the keyboard.
                Button("Container Details", systemImage: "sidebar.trailing") { showsInspector.toggle() }
                    .help("Show or hide the details of the selected container")
            }
        }
        #if os(iOS)
            .onChange(of: selection) { _, value in
                if value != nil { showsInspector = true }
            }
        #endif
        .focusedSceneValue(\.detailInspector, $showsInspector)
    }

    private func showDetails(_ id: ContainerTableRow.ID) {
        selection = id
        showsInspector = true
    }

    @ViewBuilder
    private var inspector: some View {
        if let selection, let row = rows.first(where: { $0.id == selection }) {
            ContainerDetailForm(row: row)
        } else {
            ContentUnavailableView(
                "No Container Selected", systemImage: "shippingbox",
                description: Text("Select a container to see its details."))
        }
    }

    /// "37 of 39 running · docker" for the window subtitle.
    static func summary(_ snapshot: ServerSnapshot) -> String? {
        guard let items = snapshot.containers?.items, !items.isEmpty else { return nil }
        let engines = Set(items.compactMap(\.engine)).sorted().joined(separator: ", ")
        let running = items.filter(\.isRunning).count
        return String(localized: "\(running) of \(items.count) running") + (engines.isEmpty ? "" : " · \(engines)")
    }

    private var rows: [ContainerTableRow] {
        let now = Date.now
        let all = (monitor.snapshot.containers?.items ?? []).compactMap { ContainerTableRow($0, now: now) }
        return all.filter { row in
            (!runningOnly || row.isRunning)
                && (search.isEmpty || row.name.localizedCaseInsensitiveContains(search)
                    || row.image.localizedCaseInsensitiveContains(search))
        }
        .sorted(using: sortOrder)
    }
}

extension ContainerInfo {
    /// The status as Glances reports it, or "stopped" when it is only the
    /// health from before the container stopped.
    nonisolated var statusText: String {
        currentStatus ?? (status == nil ? Format.placeholder : String(localized: "stopped"))
    }
}

/// Plain data for the table; `nonisolated` so its key paths are `Sendable`
/// for `KeyPathComparator` despite the app's `MainActor` default isolation.
nonisolated struct ContainerTableRow: Identifiable, Sendable {
    let id: String
    let name: String
    let status: String
    let image: String
    let isRunning: Bool
    let isUnhealthy: Bool
    let cpu: Double
    let cpuLimit: Double?
    let memory: Double
    let memoryLimit: Double?
    let networkRx: Double
    let networkTx: Double
    let ioRead: Double
    let ioWrite: Double
    /// Seconds since start, 0 when not running; sorts by uptime.
    let started: Double
    let ports: String

    init?(_ container: ContainerInfo, now: Date) {
        guard let name = container.name else { return nil }
        id = container.id ?? name
        self.name = name
        status = container.statusText
        image = container.imageName ?? ""
        isRunning = container.isRunning
        isUnhealthy = container.isUnhealthy
        cpu = container.cpuPercent ?? 0
        cpuLimit = container.cpuLimit
        memory = container.memoryInUse ?? 0
        memoryLimit = container.memoryLimit
        networkRx = container.networkRx ?? 0
        networkTx = container.networkTx ?? 0
        ioRead = container.ioRx ?? 0
        ioWrite = container.ioWx ?? 0
        started = container.startDate.map { now.timeIntervalSince($0) } ?? 0
        ports = container.ports?.values.joined(separator: ", ") ?? ""
    }

    var network: Double { networkRx + networkTx }
    var io: Double { ioRead + ioWrite }

    var cpuText: String {
        guard isRunning else { return Format.placeholder }
        guard let cpuLimit, cpuLimit > 0 else { return Format.percent(cpu) }
        return String(localized: "\(Format.percent(cpu)) of \(Format.number(cpuLimit, fractionDigits: 1)) CPU")
    }

    var memoryText: String {
        guard isRunning else { return Format.placeholder }
        guard let memoryLimit, memoryLimit > 0 else { return Format.bytes(memory) }
        return "\(Format.bytes(memory)) / \(Format.bytes(memoryLimit))"
    }

    var networkText: String {
        "↓ \(Format.bytesPerSecond(networkRx)) ↑ \(Format.bytesPerSecond(networkTx))"
    }

    var ioText: String {
        "R \(Format.bytesPerSecond(ioRead)) W \(Format.bytesPerSecond(ioWrite))"
    }

    var uptimeText: String {
        isRunning && started > 0 ? Format.duration(.seconds(started)) : Format.placeholder
    }

    var symbol: String {
        if isUnhealthy { return "exclamationmark.triangle.fill" }
        return isRunning ? "circle.fill" : "circle"
    }

    var color: Color {
        if isUnhealthy { return .orange }
        return isRunning ? .green : .secondary
    }
}
