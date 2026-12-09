#if os(macOS)
    import SwiftUI

    /// One window with one sidebar, like System Settings: the servers, then the
    /// display, notification and general settings. "About MetriBar" is the standard About
    /// window in the app menu and the menu bar window, not a settings pane.
    struct SettingsView: View {
        @Environment(AppModel.self) private var model

        var body: some View {
            NavigationSplitView {
                SettingsSidebar()
                    .navigationSplitViewColumnWidth(220)
                    // Like System Settings: the sidebar is the navigation and
                    // cannot be hidden.
                    .toolbar(removing: .sidebarToggle)
            } detail: {
                pane
                    // The window is named after the pane, as in System Settings.
                    .navigationTitle(title)
            }
            .frame(width: 760, height: 520)
        }

        @ViewBuilder
        private var pane: some View {
            switch model.settingsTab {
            case .servers: ServerSettingsDetail()
            case .display: DisplaySettingsView()
            case .notifications: NotificationSettingsView()
            case .thresholds: ThresholdSettingsView()
            case .general: GeneralSettingsView()
            }
        }

        private var title: String {
            switch model.settingsTab {
            case .servers:
                model.editingServerID.flatMap(model.server)?.displayName ?? String(localized: "Servers")
            case .display: String(localized: "Display")
            case .notifications: String(localized: "Notifications")
            case .thresholds: String(localized: "Thresholds")
            case .general: String(localized: "General")
            }
        }
    }
#endif
