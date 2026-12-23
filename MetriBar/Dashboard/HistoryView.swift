import Charts
import MetriBarKit
import SwiftUI

struct HistoryView: View {
    let monitor: ServerMonitor

    var body: some View {
        if !monitor.snapshot.keepsHistory {
            NoHistoryView()
        } else if !monitor.snapshot.hasLoaded(.history) {
            FeedPlaceholder(monitor: monitor, feed: .history)
        } else {
            ScrollView {
                HistoryContent(monitor: monitor)
            }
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
    @State private var interface: String?

    private var history: HistorySet { monitor.snapshot.history }

    var body: some View {
        if monitor.snapshot.keepsHistory {
            charts
        } else {
            NoHistoryView()
        }
    }

    /// One card per plugin the server publishes.
    private var charts: some View {
        VStack(spacing: 16) {
            if let cpu = history.cpu {
                DashboardCard(title: String(localized: "CPU"), systemImage: "cpu") {
                    HistoryChart(
                        title: String(localized: "CPU"), unit: .percent,
                        series: [
                            (String(localized: "User"), cpu.points("user")),
                            (String(localized: "System"), cpu.points("system")),
                        ], stacked: true)
                }
            }
            if let memory = history.memory {
                DashboardCard(title: String(localized: "Memory"), systemImage: "memorychip") {
                    HistoryChart(
                        title: String(localized: "Memory"), unit: .percent,
                        series: [(String(localized: "Used"), memory.points("percent"))])
                }
            }
            if let load = history.load {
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
        }
        .padding()
    }

    @ViewBuilder
    private var networkCard: some View {
        if let network = history.network {
            let interfaces = network.items(for: "bytes_recv").filter { $0 != "lo" }
            let selected = interface.flatMap { interfaces.contains($0) ? $0 : nil } ?? interfaces.first
            if let selected {
                DashboardCard(title: String(localized: "Network \(selected)"), systemImage: "network") {
                    Picker("Interface", selection: Binding(get: { selected }, set: { interface = $0 })) {
                        ForEach(interfaces, id: \.self) { Text($0).tag($0) }
                    }
                    .labelsHidden()
                    .fixedSize()
                } content: {
                    HistoryChart(
                        title: String(localized: "Network \(selected)"), unit: .bytesPerSecond,
                        series: [
                            (String(localized: "Received"), network.points("bytes_recv", item: selected)),
                            (String(localized: "Sent"), network.points("bytes_sent", item: selected)),
                        ])
                }
            }
        }
    }

    /// "History kept by Glances: 2h 48min" for the window subtitle.
    static func summary(_ history: HistorySet) -> String? {
        guard let timestamps = history.timestamps, let first = timestamps.first, let last = timestamps.last,
            last > first
        else { return nil }
        return String(localized: "History kept by Glances: \(Format.duration(.seconds(last - first)))")
    }
}

/// A line or stacked area chart with hover read-out.
struct HistoryChart: View {
    enum Unit {
        case percent, number, bytesPerSecond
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
        return 0...max(maximum * 1.1, unit == .number ? 1 : 1024)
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
        case .percent: Format.percent(value)
        case .number: Format.load(value)
        case .bytesPerSecond: Format.bytesPerSecond(value)
        }
    }
}
