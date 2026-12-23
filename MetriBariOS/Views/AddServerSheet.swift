import MetriBarKit
import SwiftUI

/// The server editor in a sheet, for a new server or an existing one.
struct AddServerSheet: View {
    var editingServerID: UUID?

    @Environment(AppModel.self) private var model
    @Environment(WindowState.self) private var window
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ServerEditorView(
                mode: editingServerID.map { .edit($0) } ?? .add,
                onFinish: {
                    // The editor selected the new server. Only this window goes to it.
                    if editingServerID == nil { window.serverID = model.selectedServerID }
                    dismiss()
                }
            )
            .navigationTitle(editingServerID == nil ? "Add Server" : "Edit Server")
            .navigationBarTitleDisplayMode(.inline)
        }
    }
}

/// A server whose editor is shown in a sheet.
struct ServerSheetItem: Identifiable {
    let id: UUID
}
