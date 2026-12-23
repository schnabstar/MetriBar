import MetriBarKit
import SwiftUI

/// The values of a container, on its iPhone page and in the inspector of the Mac and iPad.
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
                LabeledContent("Network", value: row.networkText)
                LabeledContent("Disk I/O", value: row.ioText)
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
        .formStyle(.grouped)
        .monospacedDigit()
    }
}
