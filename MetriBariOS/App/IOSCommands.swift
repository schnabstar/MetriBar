import MetriBarKit
import SwiftUI

/// The commands of the iPad menu bar and of a hardware keyboard: a new
/// server in the File menu, settings in the app menu, sections and refresh
/// in the View menu, as on the Mac.
struct IOSCommands: Commands {
    @Environment(\.openWindow) private var openWindow
    @Environment(\.supportsMultipleWindows) private var supportsMultipleWindows
    /// The state of the window in front.
    @FocusedValue(WindowState.self) private var window
    @FocusedValue(\.dashboardMonitor) private var monitor

    var body: some Commands {
        CommandGroup(replacing: .newItem) {
            Button("New Server…") { window?.isAddingServer = true }
                .keyboardShortcut("n")
                .disabled(window == nil)
            if supportsMultipleWindows {
                Button("New Window") { openWindow(value: WindowTarget(serverID: window?.serverID)) }
                    .keyboardShortcut("n", modifiers: [.command, .option])
            }
        }
        CommandGroup(replacing: .appSettings) {
            Button("Settings…") { window?.isShowingSettings = true }
                .keyboardShortcut(",")
                .disabled(window == nil)
        }
        CommandGroup(before: .toolbar) {
            Group {
                ForEach(DashboardSection.available(in: monitor?.snapshot)) { section in
                    Button(section.title) { window?.show(section) }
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
