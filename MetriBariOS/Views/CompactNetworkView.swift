import MetriBarKit
import SwiftUI

/// The network interfaces as an inset grouped list: rates, totals and the
/// link speed. Interfaces that are up and busy come first.
struct CompactNetworkView: View {
    let monitor: ServerMonitor

    var body: some View {
        if monitor.snapshot.lacksPlugin("network") {
            PluginNotActiveView(plugin: "network", systemImage: "network")
        } else if monitor.snapshot.network == nil {
            FeedPlaceholder(monitor: monitor, feed: .network)
        } else if interfaces.isEmpty {
            ContentUnavailableView(
                "No Interfaces", systemImage: "network",
                description: Text("Glances reports no network interfaces."))
        } else {
            List {
                Section("Interfaces") {
                    ForEach(interfaces) { interface in
                        InterfaceListRow(interface: interface)
                    }
                }
            }
            .monospacedDigit()
        }
    }

    private var interfaces: [InterfaceRow] {
        (monitor.snapshot.network?.items ?? []).compactMap { item in
            guard let name = item.interfaceName, item.hidden != true else { return nil }
            return InterfaceRow(
                id: name, name: name, isUp: item.isUp ?? false, received: item.bytesRecv ?? 0,
                sent: item.bytesSent ?? 0, totalReceived: item.bytesRecvCumul ?? 0,
                totalSent: item.bytesSentCumul ?? 0, linkSpeed: item.linkSpeed ?? 0)
        }
        .sorted { lhs, rhs in
            if lhs.isUp != rhs.isUp { return lhs.isUp }
            return lhs.totalReceived + lhs.totalSent > rhs.totalReceived + rhs.totalSent
        }
    }
}

private struct InterfaceListRow: View {
    let interface: InterfaceRow

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Image(systemName: interface.isUp ? "circle.fill" : "circle")
                    .foregroundStyle(interface.isUp ? .green : .secondary)
                    .imageScale(.small)
                    .accessibilityHidden(true)
                Text(interface.name)
                    .lineLimit(1)
                Spacer(minLength: 8)
                Text(interface.isUp ? linkSpeed : String(localized: "Down"))
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            HStack(spacing: 16) {
                Label(Format.bytesPerSecond(interface.received), systemImage: "arrow.down")
                    .accessibilityLabel(String(localized: "Received \(Format.bytesPerSecond(interface.received))"))
                Label(Format.bytesPerSecond(interface.sent), systemImage: "arrow.up")
                    .accessibilityLabel(String(localized: "Sent \(Format.bytesPerSecond(interface.sent))"))
            }
            .labelStyle(RateLabelStyle())
            Text(
                "Total \(Format.bytes(interface.totalReceived)) received · \(Format.bytes(interface.totalSent)) sent"
            )
            .font(.footnote)
            .foregroundStyle(.secondary)
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .combine)
    }

    private var linkSpeed: String {
        interface.linkSpeed > 0 ? Format.bytesPerSecond(interface.linkSpeed) : ""
    }
}

/// An arrow in the tint color before a rate.
private struct RateLabelStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 4) {
            configuration.icon
                .foregroundStyle(.tint)
                .imageScale(.small)
            configuration.title
        }
    }
}
