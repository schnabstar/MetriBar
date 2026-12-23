import MetriBarKit
import SwiftUI

/// Sensors grouped by kind, and GPUs, as an inset grouped list.
struct CompactSensorsView: View {
    let monitor: ServerMonitor

    var body: some View {
        let snapshot = monitor.snapshot
        if !snapshot.plugins.isEmpty, !snapshot.plugins.contains("sensors"), gpus.isEmpty {
            ContentUnavailableView(
                "Sensors Plugin Not Active", systemImage: "thermometer.medium",
                description: Text("Glances on this server does not publish sensor data."))
        } else if snapshot.sensors == nil {
            FeedPlaceholder(monitor: monitor, feed: .sensors)
        } else if sensors.isEmpty, gpus.isEmpty {
            ContentUnavailableView(
                "No Sensors", systemImage: "thermometer.medium",
                description: Text("Glances reports no sensors on this server."))
        } else {
            List {
                ForEach(kinds, id: \.self) { kind in
                    Section(SensorsView.title(for: kind)) {
                        ForEach(Array(sensors.filter { $0.kind == kind }.enumerated()), id: \.offset) { _, sensor in
                            SensorRow(
                                sensor: sensor, level: snapshot.sensors?.level(of: sensor) ?? .unknown,
                                showsLimits: true
                            )
                            .padding(.vertical, 4)
                        }
                    }
                }
                ForEach(Array(gpus.enumerated()), id: \.offset) { _, gpu in
                    Section(gpu.name ?? gpu.gpuId ?? String(localized: "GPU")) {
                        MeterGroup {
                            MeterRow(
                                title: String(localized: "Load"), percent: gpu.proc, level: level("proc", of: gpu))
                            MeterRow(
                                title: String(localized: "Memory"), percent: gpu.mem, level: level("mem", of: gpu))
                        }
                        .padding(.vertical, 4)
                        if let temperature = gpu.temperature {
                            LabeledContent("Temperature", value: Format.temperature(temperature, unit: "C"))
                        }
                    }
                }
            }
            .monospacedDigit()
        }
    }

    private var sensors: [Sensor] { monitor.snapshot.sensors?.items ?? [] }
    private var gpus: [GPU] { monitor.snapshot.gpus?.items ?? [] }

    private func level(_ field: String, of gpu: GPU) -> Level {
        monitor.snapshot.gpus?.level(field, item: gpu.gpuId ?? "") ?? .unknown
    }

    private var kinds: [Sensor.Kind] {
        [.temperature, .fan, .battery, .other].filter { kind in sensors.contains { $0.kind == kind } }
    }
}
