import MetriBarKit
import SwiftUI

/// The processes the server reports, searchable and sortable; a row opens
/// the process.
struct CompactProcessesView: View {
    let monitor: ServerMonitor

    @State private var search = ""
    @State private var order: Order = .cpu

    enum Order: CaseIterable {
        case cpu, memory, name, pid

        var title: String {
            switch self {
            case .cpu: String(localized: "CPU")
            case .memory: String(localized: "Memory")
            case .name: String(localized: "Name")
            case .pid: String(localized: "PID")
            }
        }
    }

    var body: some View {
        if monitor.snapshot.lacksPlugin("processlist") {
            NoProcessesView()
        } else if monitor.snapshot.processes == nil {
            FeedPlaceholder(monitor: monitor, feed: .processes)
        } else {
            List {
                Section {
                    ForEach(rows) { row in
                        NavigationLink(value: IPhoneRoute.process(monitor.id, pid: row.pid)) {
                            ProcessListRow(row: row)
                        }
                        .contextMenu {
                            Button("Copy Name", systemImage: "doc.on.doc") { Clipboard.copy(row.name) }
                            Button("Copy PID", systemImage: "number") { Clipboard.copy(String(row.pid)) }
                        }
                    }
                } header: {
                    if let summary {
                        Text(summary)
                    }
                }
            }
            .monospacedDigit()
            .searchable(text: $search, prompt: Text("Name or user"))
            .overlay {
                if rows.isEmpty, !search.isEmpty {
                    ContentUnavailableView.search(text: search)
                }
            }
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    Menu("Sort By", systemImage: "arrow.up.arrow.down") {
                        Picker("Sort By", selection: $order) {
                            ForEach(Order.allCases, id: \.self) { Text($0.title).tag($0) }
                        }
                    }
                }
            }
        }
    }

    /// "Top 50 of 405 processes"
    private var summary: String? {
        guard let processes = monitor.snapshot.processes else { return nil }
        let total = monitor.snapshot.processCount?.total ?? processes.count
        return String(localized: "Top \(processes.count) of \(total) processes")
    }

    private var rows: [ProcessRow] {
        let all = (monitor.snapshot.processes ?? []).compactMap(ProcessRow.init)
        let filtered =
            search.isEmpty
            ? all
            : all.filter {
                $0.name.localizedCaseInsensitiveContains(search) || $0.user.localizedCaseInsensitiveContains(search)
            }
        return filtered.sorted { lhs, rhs in
            switch order {
            case .cpu: lhs.cpu > rhs.cpu
            case .memory: lhs.resident > rhs.resident
            case .name: lhs.name.localizedStandardCompare(rhs.name) == .orderedAscending
            case .pid: lhs.pid < rhs.pid
            }
        }
    }
}

private struct ProcessListRow: View {
    let row: ProcessRow

    var body: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(row.name)
                    .lineLimit(1)
                Text("PID \(String(row.pid)) · \(row.user)")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 8)
            VStack(alignment: .trailing, spacing: 2) {
                Text(Format.percent(row.cpu))
                Text(Format.bytes(row.resident))
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(row.name)
        .accessibilityValue(
            String(localized: "CPU \(Format.percent(row.cpu)), Memory \(Format.bytes(row.resident))"))
    }
}

/// One process, looked up in every new answer of the server.
struct ProcessDetailView: View {
    let monitor: ServerMonitor
    let pid: Int

    @State private var showsCommandLine = false

    var body: some View {
        Group {
            if let process = monitor.snapshot.processes?.first(where: { $0.pid == pid }) {
                form(process)
            } else {
                ContentUnavailableView(
                    "Process Not Listed", systemImage: "list.bullet.rectangle",
                    description: Text("The process has ended or is no longer among the top processes of the server."))
            }
        }
        .navigationTitle(monitor.snapshot.processes?.first(where: { $0.pid == pid })?.name ?? String(pid))
        .navigationBarTitleDisplayMode(.inline)
        .task { await monitor.keepActive(DashboardSection.processes.feeds) }
    }

    private func form(_ process: ProcessEntry) -> some View {
        Form {
            Section {
                LabeledContent("PID", value: process.pid.map(String.init) ?? Format.placeholder)
                LabeledContent("User", value: process.username ?? Format.placeholder)
                LabeledContent("Status", value: process.status ?? Format.placeholder)
                LabeledContent("Threads", value: process.numThreads.map(String.init) ?? Format.placeholder)
                LabeledContent("Nice", value: process.nice.map(String.init) ?? Format.placeholder)
            }
            Section("Usage") {
                LabeledContent("CPU", value: Format.percent(process.cpuPercent))
                LabeledContent("Memory", value: Format.percent(process.memoryPercent))
                LabeledContent("Resident", value: Format.bytes(process.memoryInfo?.rss))
                LabeledContent("Virtual", value: Format.bytes(process.memoryInfo?.vms))
            }
            Section {
                if showsCommandLine {
                    let commandLine = (process.cmdline ?? []).joined(separator: " ")
                    Text(commandLine.isEmpty ? Format.placeholder : commandLine)
                        .font(.footnote.monospaced())
                        .textSelection(.enabled)
                    Button("Copy Command Line", systemImage: "doc.on.doc") { Clipboard.copy(commandLine) }
                } else {
                    // Arguments can contain secrets such as tokens.
                    Button("Show Command Line") { showsCommandLine = true }
                }
            } header: {
                Text("Command Line")
            } footer: {
                if !showsCommandLine {
                    Text("May contain passwords or tokens passed as arguments.")
                }
            }
        }
        .monospacedDigit()
    }
}
