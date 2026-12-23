import MetriBarKit
import SwiftUI

/// The commands of the iPad menu bar and of a hardware keyboard: a new
/// server in the File menu, settings in the app menu, sections and refresh
/// in the View menu, as on the Mac.
struct IOSCommands: Commands {
    let model: AppModel
    @FocusedValue(\.dashboardMonitor) private var monitor

    var body: some Commands {
        CommandGroup(replacing: .newItem) {
            Button("New Server…") { model.isAddingServer = true }
                .keyboardShortcut("n")
        }
        CommandGroup(replacing: .appSettings) {
            Button("Settings…") { model.isShowingSettings = true }
                .keyboardShortcut(",")
        }
        CommandGroup(before: .toolbar) {
            Group {
                ForEach(DashboardSection.available(in: monitor?.snapshot)) { section in
                    Button(section.title) { model.dashboardSection = section }
                        .keyboardShortcut(KeyEquivalent(section.shortcut), modifiers: .command)
                }
                Divider()
                Button("Refresh") { monitor?.refresh() }
                    .keyboardShortcut("r")
            }
            .disabled(monitor == nil)
        }
    }
}
