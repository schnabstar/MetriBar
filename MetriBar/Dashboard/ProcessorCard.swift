import MetriBarKit
import SwiftUI

/// The usage of every CPU core as a row of bars, and what the time of the
/// CPU goes to.
struct ProcessorCard: View {
    let snapshot: ServerSnapshot

    static func hasContent(_ snapshot: ServerSnapshot) -> Bool {
        !cores(snapshot).isEmpty
    }

    private static func cores(_ snapshot: ServerSnapshot) -> [QuickLook.Core] {
        snapshot.quickLook?.value.percpu ?? []
    }

    var body: some View {
        let cores = Self.cores(snapshot)
        DashboardCard(
            title: String(localized: "CPU Cores"), systemImage: "cpu",
            accessory: String(localized: "\(cores.count) cores")
        ) {
            CoreBars(cores: cores)
            if let cpu = snapshot.cpu?.value {
                Grid(alignment: .leading, horizontalSpacing: 20, verticalSpacing: 6) {
                    GridRow {
                        share(String(localized: "User"), cpu.user, field: "user")
                        share(String(localized: "I/O Wait"), cpu.iowait, field: "iowait")
                    }
                    GridRow {
                        share(String(localized: "System"), cpu.system, field: "system")
                        share(String(localized: "Steal"), cpu.steal, field: "steal")
                    }
                }
                .monospacedDigit()
            }
        }
    }

    /// Glances sends no value for what the system does not measure, such as
    /// I/O wait on macOS.
    private func share(_ title: String, _ value: Double?, field: String) -> some View {
        let level = snapshot.cpu?.level(field) ?? .unknown
        return HStack(spacing: 6) {
            Text(title).foregroundStyle(.secondary)
            Spacer(minLength: 4)
            if level >= .careful {
                Image(systemName: level.symbolName)
                    .foregroundStyle(level.color)
                    .imageScale(.small)
                    .accessibilityLabel(AlertText.level(level))
            }
            Text(value.map { Format.percent($0) } ?? Format.placeholder)
                .numericTransition(value)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
    }
}

/// One vertical bar per core. The bars share the width, so 128 cores fit as
/// well as four.
private struct CoreBars: View {
    let cores: [QuickLook.Core]

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        HStack(alignment: .bottom, spacing: cores.count > 32 ? 1 : 4) {
            ForEach(Array(cores.enumerated()), id: \.offset) { _, core in
                GeometryReader { geometry in
                    ZStack(alignment: .bottom) {
                        bar.fill(.quaternary)
                        bar.fill((core.level ?? .unknown).color.gradient)
                            .frame(height: max(2, geometry.size.height * fraction(core)))
                    }
                }
                .help(Text(verbatim: "\(core.cpuNumber.map(String.init) ?? ""): \(Format.percent(core.total))"))
            }
        }
        .frame(maxWidth: .infinity, minHeight: 56, alignment: .leading)
        .animation(reduceMotion ? nil : .default, value: cores)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("CPU Cores"))
        .accessibilityValue(cores.map { Format.percent($0.total) }.joined(separator: ", "))
    }

    private var bar: RoundedRectangle { RoundedRectangle(cornerRadius: 3, style: .continuous) }

    private func fraction(_ core: QuickLook.Core) -> Double {
        guard let total = core.total, total.isFinite else { return 0 }
        return min(max(total / 100, 0), 1)
    }
}
