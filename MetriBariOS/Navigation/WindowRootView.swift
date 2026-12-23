import MetriBarKit
import SwiftUI

/// What one window shows. An iPad can have several, each with its own server
/// and section.
@MainActor
@Observable
final class WindowState {
    /// `nil` only without any server. If it is gone, the last one used is shown.
    var serverID: UUID?
    var section = DashboardSection.overview
    var isAddingServer = false
    var isShowingSettings = false
    /// Increases when a widget, a notification or a menu command wants
    /// `serverID` and `section` on screen. The iPhone layout pushes them onto
    /// its navigation stack then.
    private(set) var navigationRequest = 0

    func monitor(in model: AppModel) -> ServerMonitor? {
        serverID.flatMap(model.center.monitor(for:)) ?? model.selectedMonitor
    }

    func show(_ section: DashboardSection?, of serverID: UUID? = nil) {
        if let serverID { self.serverID = serverID }
        if let section { self.section = section }
        navigationRequest += 1
    }
}

/// Identifies a window and remembers its server when the system restores it.
nonisolated struct WindowTarget: Codable, Hashable {
    /// Makes every window its own, so a server can be open in two of them.
    var id = UUID()
    var serverID: UUID?
}

/// The root of a window: owns its state and takes the requests that come
/// from outside the app's windows.
struct WindowRootView<Content: View>: View {
    @Environment(AppModel.self) private var model
    @Environment(\.scenePhase) private var scenePhase
    @Binding var target: WindowTarget
    @ViewBuilder let content: Content

    @SceneStorage("section") private var savedSection: DashboardSection?
    @State private var window = WindowState()

    var body: some View {
        content
            .environment(window)
            .focusedSceneValue(window)
            .onAppear(perform: restore)
            .onChange(of: window.serverID) { _, id in
                target.serverID = id
                // The next new window and the next launch start with it.
                if let id { model.selectedServerID = id }
            }
            .onChange(of: window.section) { _, section in savedSection = section }
            // After its server was removed, or the first one added.
            .onChange(of: window.monitor(in: model)?.id) { _, id in window.serverID = id }
            .onOpenURL { url in
                model.open(url)
                takeRequest()
            }
            // A notification has no window of its own: the one in front takes it.
            .onChange(of: model.dashboardRequest) { if scenePhase == .active { takeRequest() } }
            .onChange(of: scenePhase) { _, phase in if phase == .active { takeRequest() } }
    }

    private func restore() {
        // Fixed from the start: otherwise this window would follow the server
        // that is chosen in another one.
        window.serverID = target.serverID ?? model.selectedMonitor?.id
        window.section = savedSection ?? .overview
        #if DEBUG
            if IOSDebugLaunch.sectionName != nil { window.section = model.dashboardSection }
        #endif
    }

    private func takeRequest() {
        guard let request = model.takeDashboardRequest() else { return }
        window.show(request.section, of: request.serverID)
    }
}
