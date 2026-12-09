import MetriBarKit
import SwiftUI

/// The containers of a server, problems first; a row opens the container.
struct CompactContainersView: View {
    let monitor: ServerMonitor

    @State private var search = ""
    @State private var runningOnly = false

    var body: some View {
        let snapshot = monitor.snapshot
        if !snapshot.plugins.isEmpty, !snapshot.plugins.contains("containers") {
            ContentUnavailableView(
                "Containers Plugin Not Active", systemImage: "shippingbox",
                description: Text("Glances on this server does not publish container data."))
        } else if snapshot.containers == nil {
            FeedPlaceholder(monitor: monitor, feed: .containers)
        } else if snapshot.containers?.items.isEmpty == true {
            ContentUnavailableView(
                "No Containers", systemImage: "shippingbox",
                description: Text("Glances reports no containers. Does it have access to the Docker or Podman socket?"))
        } else {
            List {
                Section {
                    ForEach(rows) { row in
                        NavigationLink(value: IPhoneRoute.container(monitor.id, id: row.id)) {
                            ContainerListRow(row: row)
                        }
                        .contextMenu {
                            Button("Copy Name", systemImage: "doc.on.doc") { Clipboard.copy(row.name) }
                            if !row.ports.isEmpty {
                                Button("Copy Ports", systemImage: "network") { Clipboard.copy(row.ports) }
                            }
                        }
                    }
                } header: {
                    if let summary = ContainersView.summary(snapshot) {
                        Text(summary)
                    }
                }
            }
            .monospacedDigit()
            .searchable(text: $search, prompt: Text("Name or image"))
            .overlay {
                if rows.isEmpty {
                    if search.isEmpty {
                        ContentUnavailableView("No Running Containers", systemImage: "shippingbox")
                    } else {
                        ContentUnavailableView.search(text: search)
                    }
                }
            }
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    Toggle(isOn: $runningOnly) {
                        Label("Running Only", systemImage: "line.3.horizontal.decrease")
                    }
                }
            }
        }
    }

    /// Unhealthy first, then running by CPU usage, then stopped by name.
    private var rows: [ContainerTableRow] {
        let now = Date.now
        return (monitor.snapshot.containers?.items ?? []).compactMap { ContainerTableRow($0, now: now) }
            .filter { row in
                (!runningOnly || row.isRunning)
                    && (search.isEmpty || row.name.localizedCaseInsensitiveContains(search)
                        || row.image.localizedCaseInsensitiveContains(search))
            }
            .sorted { lhs, rhs in
                if lhs.isUnhealthy != rhs.isUnhealthy { return lhs.isUnhealthy }
                if lhs.isRunning != rhs.isRunning { return lhs.isRunning }
                if lhs.isRunning, lhs.cpu != rhs.cpu { return lhs.cpu > rhs.cpu }
                return lhs.name.localizedStandardCompare(rhs.name) == .orderedAscending
            }
    }
}

private struct ContainerListRow: View {
    let row: ContainerTableRow

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: row.symbol)
                .foregroundStyle(row.color)
                .imageScale(.small)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(row.name)
                    .lineLimit(1)
                Text(row.image.isEmpty ? row.status : row.image)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            Spacer(minLength: 8)
            if row.isRunning {
                VStack(alignment: .trailing, spacing: 2) {
                    Text(Format.percent(row.cpu))
                    Text(Format.bytes(row.memory))
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            } else {
                Text(row.status)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

/// One container, looked up in every new answer of the server.
struct ContainerDetailView: View {
    let monitor: ServerMonitor
    let containerID: String

    var body: some View {
        Group {
            if let row {
                ContainerDetailForm(row: row)
            } else {
                ContentUnavailableView(
                    "Container Not Found", systemImage: "shippingbox",
                    description: Text("The container was removed from the server."))
            }
        }
        .navigationTitle(row?.name ?? String(localized: "Container"))
        .navigationBarTitleDisplayMode(.inline)
        .task { await monitor.keepActive(DashboardSection.containers.feeds) }
    }

    private var row: ContainerTableRow? {
        let now = Date.now
        return (monitor.snapshot.containers?.items ?? []).lazy.compactMap { ContainerTableRow($0, now: now) }
            .first { $0.id == containerID }
    }
}

/// The values of a container, on its iPhone page and in the iPad inspector.
struct ContainerDetailForm: View {
    let row: ContainerTableRow

    var body: some View {
        Form {
            Section {
                LabeledContent("Status") {
                    HStack(spacing: 6) {
                        Image(systemName: row.symbol)
                            .foregroundStyle(row.color)
                            .imageScale(.small)
                        Text(row.status)
                    }
                }
                LabeledContent("Image", value: row.image.isEmpty ? Format.placeholder : row.image)
                LabeledContent("Up", value: row.uptimeText)
            }
            Section("Usage") {
                LabeledContent("CPU", value: row.cpuText)
                LabeledContent("Memory", value: row.memoryText)
                LabeledContent("Network") {
                    Text(verbatim: "↓ \(Format.bitsPerSecond(row.networkRx))  ↑ \(Format.bitsPerSecond(row.networkTx))")
                }
                LabeledContent("Disk I/O") {
                    Text(verbatim: "R \(Format.bytesPerSecond(row.ioRead))  W \(Format.bytesPerSecond(row.ioWrite))")
                }
            }
            if !row.ports.isEmpty {
                Section("Ports") {
                    Text(row.ports)
                        .font(.footnote.monospaced())
                        .textSelection(.enabled)
                    Button("Copy Ports", systemImage: "doc.on.doc") { Clipboard.copy(row.ports) }
                }
            }
        }
        .monospacedDigit()
    }
}
