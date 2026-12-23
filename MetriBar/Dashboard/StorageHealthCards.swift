import MetriBarKit
import SwiftUI

/// RAID arrays, SMART values and watched folders, for the few servers that
/// have them, as cards below the storage tables.
struct StorageHealthCards: View {
    let snapshot: ServerSnapshot

    private enum Card: Identifiable {
        case raid, disks, folders
        var id: Self { self }
    }

    static func hasContent(_ snapshot: ServerSnapshot) -> Bool {
        !cards(snapshot).isEmpty
    }

    private static func cards(_ snapshot: ServerSnapshot) -> [Card] {
        [
            snapshot.raidArrays?.items.isEmpty == false ? .raid : nil,
            snapshot.smartDevices?.items.isEmpty == false ? .disks : nil,
            snapshot.folders?.items.isEmpty == false ? .folders : nil,
        ].compactMap { $0 }
    }

    var body: some View {
        CardGrid(items: Self.cards(snapshot)) { card in
            switch card {
            case .raid:
                DashboardCard(title: String(localized: "RAID"), systemImage: "square.stack.3d.up") {
                    rows { RAIDRows(snapshot: snapshot) }
                }
            case .disks:
                DashboardCard(title: String(localized: "Disk Health"), systemImage: "stethoscope") {
                    rows { SMARTRows(snapshot: snapshot) }
                }
            case .folders:
                DashboardCard(title: String(localized: "Folders"), systemImage: "folder") {
                    rows { FolderRows(snapshot: snapshot) }
                }
            }
        }
    }

    private func rows(@ViewBuilder _ content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 12, content: content)
    }
}

/// A symbol for the level, a name with details below it, and a value. The
/// rows of the storage cards, of the iPhone's storage page and of the ports.
struct StatusRow<Accessory: View>: View {
    let name: String
    let detail: String
    let level: Level
    var value: String?
    @ViewBuilder var accessory: Accessory

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Image(systemName: level == .unknown ? "circle.dotted" : level.symbolName)
                .foregroundStyle(level == .unknown ? .secondary : level.color)
                .accessibilityLabel(AlertText.level(level))
            VStack(alignment: .leading, spacing: 2) {
                Text(name)
                    .lineLimit(1)
                    .truncationMode(.middle)
                if !detail.isEmpty {
                    Text(detail)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                }
            }
            Spacer(minLength: 8)
            if let value {
                Text(value)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .layoutPriority(1)
            }
            accessory
        }
        .monospacedDigit()
    }
}

extension StatusRow where Accessory == EmptyView {
    init(name: String, detail: String, level: Level, value: String? = nil) {
        self.init(name: name, detail: detail, level: level, value: value, accessory: { EmptyView() })
    }
}

/// The rows of the RAID arrays.
struct RAIDRows: View {
    let snapshot: ServerSnapshot

    var body: some View {
        ForEach(Array((snapshot.raidArrays?.items ?? []).enumerated()), id: \.offset) { _, array in
            StatusRow(
                name: array.name ?? Format.placeholder, detail: detail(array),
                level: snapshot.raidArrays?.level("status", item: array.name ?? "") ?? .unknown,
                value: array.type?.uppercased()
            )
            .accessibilityElement(children: .combine)
        }
    }

    /// "Degraded · 2 of 3 disks · UU_"
    private func detail(_ array: RAIDArray) -> String {
        let state =
            if !array.isActive {
                String(localized: "Inactive")
            } else if array.isDegraded {
                String(localized: "Degraded")
            } else {
                String(localized: "Active")
            }
        let disks: String? =
            if let used = array.usedDisks, let total = array.totalDisks {
                String(localized: "\(used) of \(total) disks")
            } else {
                nil
            }
        return [state, disks, array.config].compactMap { $0 }.joined(separator: " · ")
    }
}

/// The rows of the disks with SMART values.
struct SMARTRows: View {
    let snapshot: ServerSnapshot

    var body: some View {
        ForEach(Array((snapshot.smartDevices?.items ?? []).enumerated()), id: \.offset) { _, device in
            SMARTRow(device: device)
        }
    }
}

private struct SMARTRow: View {
    let device: SMARTDevice
    @State private var showsValues = false

    var body: some View {
        StatusRow(name: device.name ?? Format.placeholder, detail: detail, level: device.level) {
            Button("All SMART Values", systemImage: "info.circle") { showsValues = true }
                .labelStyle(.iconOnly)
                .buttonStyle(.borderless)
                .help("Show all SMART values of this disk")
                .popover(isPresented: $showsValues) {
                    SMARTValuesView(device: device)
                }
        }
    }

    /// "36 °C · 31,245 h in use · 3 % worn"
    private var detail: String {
        [
            device.temperature.map { Format.temperature($0, unit: "C") },
            device.powerOnHours.map { String(localized: "\(Format.number($0)) h in use") },
            device.percentageUsed.map { String(localized: "\(Format.percent($0)) worn") },
        ].compactMap { $0 }.joined(separator: " · ")
    }
}

/// Every SMART value of a disk; a popover on the Mac and iPad, a sheet on
/// the iPhone.
private struct SMARTValuesView: View {
    @Environment(\.dismiss) private var dismiss
    let device: SMARTDevice

    var body: some View {
        #if os(macOS)
            VStack(alignment: .leading, spacing: 0) {
                Text(device.name ?? "").font(.headline).padding()
                Divider()
                list
            }
            .frame(width: 380, height: 420)
        #else
            NavigationStack {
                list
                    .navigationTitle(device.name ?? "")
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) {
                            Button(role: .close) { dismiss() }
                        }
                    }
            }
            .frame(minWidth: 360, minHeight: 480)
            .presentationDetents([.medium, .large])
        #endif
    }

    private var list: some View {
        List(Array((device.attributes ?? []).enumerated()), id: \.offset) { _, attribute in
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                VStack(alignment: .leading, spacing: 2) {
                    Text((attribute.name ?? attribute.key ?? Format.placeholder).replacing("_", with: " "))
                    if let value = attribute.valueText, let threshold = attribute.thresholdText {
                        Text("Value \(value) · worst \(attribute.worstText ?? value) · limit \(threshold)")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                Spacer(minLength: 8)
                if attribute.level > .ok {
                    Image(systemName: attribute.level.symbolName)
                        .foregroundStyle(attribute.level.color)
                        .accessibilityLabel(AlertText.level(attribute.level))
                }
                Text(attribute.rawText ?? Format.placeholder)
                    .foregroundStyle(.secondary)
                    .textSelection(.enabled)
            }
            .accessibilityElement(children: .combine)
        }
        .monospacedDigit()
    }
}

/// The rows of the folders whose size Glances watches.
struct FolderRows: View {
    let snapshot: ServerSnapshot

    var body: some View {
        ForEach(Array((snapshot.folders?.items ?? []).enumerated()), id: \.offset) { _, folder in
            let level = snapshot.folders?.level("size", item: folder.path ?? "") ?? .unknown
            VStack(alignment: .leading, spacing: 4) {
                StatusRow(
                    name: folder.path ?? Format.placeholder, detail: detail(folder),
                    level: folder.isReadable ? level : .unknown,
                    value: folder.isReadable ? Format.bytes(folder.size) : nil)
                if folder.isReadable, let size = folder.size, let limit = folder.limit, limit > 0 {
                    UsageBar(fraction: size / limit, color: level.color)
                }
            }
            .accessibilityElement(children: .combine)
        }
    }

    private func detail(_ folder: MonitoredFolder) -> String {
        guard folder.isReadable else { return String(localized: "Glances cannot read this folder.") }
        return folder.limit.map { String(localized: "Limit \(Format.bytes($0))") } ?? ""
    }
}
