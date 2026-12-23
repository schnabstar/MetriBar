import MetriBarKit
import SwiftUI

/// File systems and disk I/O as an inset grouped list, like the storage
/// pages in Settings.
struct CompactStorageView: View {
    let monitor: ServerMonitor

    var body: some View {
        if monitor.snapshot.lacksPlugin("fs"), monitor.snapshot.lacksPlugin("diskio") {
            PluginNotActiveView(plugin: "fs", systemImage: "internaldrive")
        } else if !monitor.snapshot.hasLoaded(.storage) {
            FeedPlaceholder(monitor: monitor, feed: .storage)
        } else {
            List {
                if !fileSystems.isEmpty {
                    Section("File Systems") {
                        ForEach(fileSystems) { fileSystem in
                            FileSystemListRow(fileSystem: fileSystem)
                        }
                    }
                }
                if !disks.isEmpty {
                    Section("Disk I/O") {
                        ForEach(disks) { disk in
                            DiskListRow(disk: disk)
                        }
                    }
                }
                let snapshot = monitor.snapshot
                if snapshot.raidArrays?.items.isEmpty == false {
                    Section("RAID") { RAIDRows(snapshot: snapshot) }
                }
                if snapshot.smartDevices?.items.isEmpty == false {
                    Section("Disk Health") { SMARTRows(snapshot: snapshot) }
                }
                if snapshot.folders?.items.isEmpty == false {
                    Section("Folders") { FolderRows(snapshot: snapshot) }
                }
            }
            .monospacedDigit()
        }
    }

    /// Fullest first.
    private var fileSystems: [FileSystemRow] {
        FileSystemRow.rows(monitor.snapshot).sorted { $0.percent > $1.percent }
    }

    private var disks: [DiskRow] {
        DiskRow.rows(monitor.snapshot).sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }
}

private struct FileSystemListRow: View {
    let fileSystem: FileSystemRow

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline) {
                Text(fileSystem.mount)
                    .lineLimit(1)
                    .truncationMode(.middle)
                Spacer(minLength: 8)
                if fileSystem.level >= .warning {
                    Image(systemName: fileSystem.level.symbolName)
                        .foregroundStyle(fileSystem.level.color)
                        .accessibilityLabel(AlertText.level(fileSystem.level))
                }
                Text(Format.percent(fileSystem.percent))
                    .foregroundStyle(.secondary)
            }
            UsageBar(fraction: fileSystem.percent / 100, color: fileSystem.level.color)
            Text(details)
                .font(.footnote)
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .combine)
    }

    /// "12 GB of 64 GB · /dev/sda1 (ext4)"
    private var details: String {
        let usage = String(localized: "\(Format.bytes(fileSystem.used)) of \(Format.bytes(fileSystem.size))")
        let device = fileSystem.type.isEmpty ? fileSystem.device : "\(fileSystem.device) (\(fileSystem.type))"
        return device.isEmpty ? usage : "\(usage) · \(device)"
    }
}

private struct DiskListRow: View {
    let disk: DiskRow

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                Text(disk.name)
                Spacer(minLength: 8)
                if disk.latency > 0 {
                    Text(String(localized: "\(Format.number(disk.latency, fractionDigits: 1)) ms latency"))
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
            Grid(alignment: .leading, horizontalSpacing: 16, verticalSpacing: 2) {
                GridRow {
                    value(String(localized: "Read"), Format.bytesPerSecond(disk.readBytes))
                    value(String(localized: "Write"), Format.bytesPerSecond(disk.writeBytes))
                }
                GridRow {
                    value(String(localized: "Read IOPS"), Format.number(disk.readCount, fractionDigits: 1))
                    value(String(localized: "Write IOPS"), Format.number(disk.writeCount, fractionDigits: 1))
                }
            }
            .font(.footnote)
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .combine)
    }

    private func value(_ title: String, _ value: String) -> some View {
        HStack(spacing: 4) {
            Text(title).foregroundStyle(.secondary)
            Text(value)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
