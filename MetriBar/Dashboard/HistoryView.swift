import Charts
import MetriBarKit
import SwiftUI

struct HistoryView: View {
    let monitor: ServerMonitor

    @AppStorage("historyRange") private var range = HistoryRange.all

    var body: some View {
        if !monitor.snapshot.keepsHistory {
            NoHistoryView()
        } else if !monitor.snapshot.hasLoaded(.history) {
            FeedPlaceholder(monitor: monitor, feed: .history)
        } else {
            ScrollView {
                HistoryContent(monitor: monitor, range: range)
            }
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    Picker("Period", systemImage: "clock", selection: $range) {
                        ForEach(ranges) { Text($0.title).tag($0) }
                    }
                    .help("Period shown in the charts")
                }
            }
        }
    }

    /// Only periods shorter than the history, plus the one in use.
    private var ranges: [HistoryRange] {
        let available = HistoryRange.available(for: monitor.snapshot.history.span)
        return HistoryRange.allCases.filter { available.contains($0) || $0 == range }
    }
}

extension HistoryRange {
    var title: String {
        switch self {
        case .minutes15: String(localized: "Last 15 Minutes")
        case .hour: String(localized: "Last Hour")
        case .hours6: String(localized: "Last 6 Hours")
        case .day: String(localized: "Last 24 Hours")
        case .all: String(localized: "Entire History")
        }
    }
}

/// Shown for a server that keeps no history (`[global] history_size=0` or
/// `--disable-history`), which Glances 5.0.0 reports in `/status`.
struct NoHistoryView: View {
    var body: some View {
        ContentUnavailableView(
            "No History", systemImage: "chart.xyaxis.line",
            description: Text(
                "Glances keeps no history on this server. Set history_size in the [global] section of glances.conf to a value above 0, and do not start Glances with --disable-history."
            ))
    }
}

/// The charts without their scroll view, so the snapshot tool can render them.
struct HistoryContent: View {
    let monitor: ServerMonitor
    var range = HistoryRange.all

    @State private var interface: String?
    @State private var fileSystem: String?
    @State private var disk: String?
    @State private var container: String?
    @State private var gpu: String?

    private var snapshot: ServerSnapshot { monitor.snapshot }
    private var history: HistorySet { snapshot.history }

    var body: some View {
        if snapshot.keepsHistory {
            charts
        } else {
            NoHistoryView()
        }
    }

    /// One card per plugin the server publishes.
    private var charts: some View {
        VStack(spacing: 16) {
            if let cpu = history.cpu?.last(range.duration) {
                DashboardCard(title: String(localized: "CPU"), systemImage: "cpu") {
                    HistoryChart(
                        title: String(localized: "CPU"), unit: .percent,
                        series: [
                            (String(localized: "User"), cpu.points("user")),
                            (String(localized: "System"), cpu.points("system")),
                            // macOS and Windows do not measure it.
                            (String(localized: "I/O Wait"), cpu.points("iowait")),
                        ].filter { !$0.1.isEmpty }, stacked: true)
                }
            }
            if let memory = history.memory?.last(range.duration) {
                DashboardCard(title: String(localized: "Memory"), systemImage: "memorychip") {
                    HistoryChart(
                        title: String(localized: "Memory"), unit: .percent,
                        series: [(String(localized: "Used"), memory.points("percent"))])
                }
            }
            if let load = history.load?.last(range.duration) {
                DashboardCard(title: String(localized: "Load"), systemImage: "gauge.with.dots.needle.33percent") {
                    HistoryChart(
                        title: String(localized: "Load"), unit: .number,
                        series: [
                            // Glances 5.0.0 keeps no history of the 5 minute load.
                            (String(localized: "1 min"), load.points("min1")),
                            (String(localized: "15 min"), load.points("min15")),
                        ])
                }
            }
            networkCard
            diskCard
            fileSystemCard
            containerCard
            gpuCard
        }
        .padding()
    }

    // MARK: Items

    /// The charts of one interface, disk, … with a picker for the others.
    @ViewBuilder
    private func itemCard(
        _ title: String, systemImage: String, items: [String], selection: Binding<String?>, start: String?,
        name: @escaping (String) -> String, chart: (String) -> HistoryChart
    ) -> some View {
        let chosen = selection.wrappedValue.flatMap { items.contains($0) ? $0 : nil }
        if let selected = chosen ?? start.flatMap({ items.contains($0) ? $0 : nil }) ?? items.first {
            DashboardCard(title: title, systemImage: systemImage) {
                Picker(title, selection: Binding(get: { selected }, set: { selection.wrappedValue = $0 })) {
                    ForEach(items, id: \.self) { Text(name($0)).tag($0) }
                }
                .labelsHidden()
                .fixedSize()
            } content: {
                chart(selected)
            }
        }
    }

    @ViewBuilder
    private var networkCard: some View {
        if let network = history.network?.last(range.duration) {
            itemCard(
                String(localized: "Network"), systemImage: "network", items: history.networkInterfaces,
                selection: $interface, start: snapshot.network?.mainInterface?.interfaceName
            ) { name in
                snapshot.network?.items.first { $0.interfaceName == name }?.displayName ?? name
            } chart: { item in
                HistoryChart(
                    title: String(localized: "Network"), unit: .bytesPerSecond,
                    series: [
                        (String(localized: "Received"), network.points("bytes_recv", item: item)),
                        (String(localized: "Sent"), network.points("bytes_sent", item: item)),
                    ])
            }
        }
    }

    @ViewBuilder
    private var diskCard: some View {
        if let disks = history.diskIO?.last(range.duration) {
            itemCard(
                String(localized: "Disk I/O"), systemImage: "arrow.up.arrow.down",
                items: disks.items(for: "read_bytes"),
                selection: $disk, start: disks.busiestItem(for: "write_bytes")
            ) { name in
                snapshot.diskIO?.items.first { $0.diskName == name }?.displayName ?? name
            } chart: { item in
                HistoryChart(
                    title: String(localized: "Disk I/O"), unit: .bytesPerSecond,
                    series: [
                        (String(localized: "Read"), disks.points("read_bytes", item: item)),
                        (String(localized: "Write"), disks.points("write_bytes", item: item)),
                    ])
            }
        }
    }

    @ViewBuilder
    private var fileSystemCard: some View {
        if let fileSystems = history.fileSystems?.last(range.duration) {
            itemCard(
                String(localized: "Storage"), systemImage: "internaldrive", items: fileSystems.items(for: "percent"),
                selection: $fileSystem, start: fileSystems.busiestItem(for: "percent")
            ) { mount in
                snapshot.fileSystems?.items.first { $0.mntPoint == mount }?.displayName ?? mount
            } chart: { item in
                HistoryChart(
                    title: String(localized: "Storage"), unit: .percent,
                    series: [(String(localized: "Used"), fileSystems.points("percent", item: item))])
            }
        }
    }

    @ViewBuilder
    private var containerCard: some View {
        if let containers = history.containers?.last(range.duration) {
            itemCard(
                String(localized: "Containers"), systemImage: "shippingbox",
                items: containers.items(for: "cpu_percent"), selection: $container,
                start: containers.busiestItem(for: "cpu_percent")
            ) {
                $0
            } chart: { item in
                HistoryChart(
                    title: String(localized: "Containers"), unit: .percentOfCores,
                    series: [(String(localized: "CPU"), containers.points("cpu_percent", item: item))])
            }
        }
    }

    @ViewBuilder
    private var gpuCard: some View {
        if let gpus = history.gpus?.last(range.duration) {
            itemCard(
                String(localized: "GPU"), systemImage: "cpu", items: gpus.items(for: "proc"), selection: $gpu,
                start: gpus.busiestItem(for: "proc")
            ) { id in
                snapshot.gpus?.items.first { $0.gpuId == id }?.name ?? id
            } chart: { item in
                HistoryChart(
                    title: String(localized: "GPU"), unit: .percent,
                    series: [
                        (String(localized: "Load"), gpus.points("proc", item: item)),
                        (String(localized: "Memory"), gpus.points("mem", item: item)),
                    ])
            }
        }
    }

    /// "History kept by Glances: 2h 48min" for the window subtitle.
    static func summary(_ history: HistorySet) -> String? {
        guard let timestamps = history.timestamps, let first = timestamps.first, let last = timestamps.last,
            last - first >= 60
        else { return nil }
        return String(localized: "History kept by Glances: \(Format.duration(.seconds(last - first)))")
    }
}

/// A line or stacked area chart with hover read-out.
struct HistoryChart: View {
    enum Unit {
        /// 0 … 100
        case percent
        /// Percent of one core: small values have to stay visible, and busy
        /// containers exceed 100.
        case percentOfCores
        case number, bytesPerSecond
    }

    /// Name of the plotted value, for accessibility.
    let title: String
    let unit: Unit
    let series: [(name: String, points: [History.Point])]
    var stacked = false

    @State private var selectedDate: Date?

    var body: some View {
        Chart {
            ForEach(series, id: \.name) { series in
                ForEach(series.points, id: \.date) { point in
                    if stacked {
                        AreaMark(x: .value("Time", point.date), y: .value(title, point.value))
                            .foregroundStyle(by: .value("Series", series.name))
                    } else {
                        LineMark(x: .value("Time", point.date), y: .value(title, point.value))
                            .foregroundStyle(by: .value("Series", series.name))
                    }
                }
            }
            if let selectedDate {
                RuleMark(x: .value("Time", selectedDate))
                    .foregroundStyle(.secondary.opacity(0.5))
                    .annotation(position: .top, overflowResolution: .init(x: .fit, y: .disabled)) {
                        readout(at: selectedDate)
                    }
            }
        }
        .chartYScale(domain: yDomain)
        .chartYAxis {
            AxisMarks { value in
                AxisGridLine()
                AxisValueLabel { Text(format(value.as(Double.self))) }
            }
        }
        .chartXSelection(value: $selectedDate)
        .frame(height: 180)
    }

    /// 0…100 for percentages, otherwise from zero to a bit above the maximum.
    private var yDomain: ClosedRange<Double> {
        if unit == .percent { return 0...100 }
        let maximum = series.flatMap(\.points).map(\.value).filter(\.isFinite).max() ?? 0
        let least: Double =
            switch unit {
            case .bytesPerSecond: 1024
            case .percentOfCores: 5
            default: 1
            }
        return 0...max(maximum * 1.1, least)
    }

    /// Floats above the chart while hovering, so it is a control-layer
    /// element and gets Liquid Glass, unlike the cards.
    private func readout(at date: Date) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(date.formatted(date: .omitted, time: .standard)).font(.caption2).foregroundStyle(.secondary)
            ForEach(series, id: \.name) { series in
                if let point = series.points.min(by: {
                    abs($0.date.timeIntervalSince(date)) < abs($1.date.timeIntervalSince(date))
                }) {
                    Text("\(series.name): \(format(point.value))").font(.caption).monospacedDigit()
                }
            }
        }
        .padding(8)
        .glassEffect(.regular, in: .rect(cornerRadius: 10))
    }

    private func format(_ value: Double?) -> String {
        switch unit {
        case .percent, .percentOfCores: Format.percent(value)
        case .number: Format.load(value)
        case .bytesPerSecond: Format.bytesPerSecond(value)
        }
    }
}
