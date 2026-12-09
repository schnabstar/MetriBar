import MetriBarKit
import SwiftUI

/// The pages of the iPhone app below a tab's root: a server, one of its
/// sections, and a process or container in a section. Hierarchical, as in
/// Settings and Health; detail pages look up their item live.
enum IPhoneRoute: Hashable {
    case server(UUID)
    case section(UUID, DashboardSection)
    case process(UUID, pid: Int)
    case container(UUID, id: String)
}

/// Pushes a page onto the navigation stack of the current tab.
struct PushRouteAction: Sendable {
    let handler: @MainActor @Sendable (IPhoneRoute) -> Void

    @MainActor
    func callAsFunction(_ route: IPhoneRoute) {
        handler(route)
    }
}

extension EnvironmentValues {
    @Entry var pushRoute: PushRouteAction?
}

/// The destination of every `IPhoneRoute`.
struct IPhoneRouteView: View {
    @Environment(AppModel.self) private var model
    let route: IPhoneRoute

    var body: some View {
        switch route {
        case .server(let id):
            if let monitor = model.center.monitor(for: id) {
                IPhoneServerDetailView(monitor: monitor)
            } else {
                serverNotFound
            }
        case .section(let id, let section):
            if let monitor = model.center.monitor(for: id) {
                IPhoneSectionView(monitor: monitor, section: section)
            } else {
                serverNotFound
            }
        case .process(let id, let pid):
            if let monitor = model.center.monitor(for: id) {
                ProcessDetailView(monitor: monitor, pid: pid)
            } else {
                serverNotFound
            }
        case .container(let id, let containerID):
            if let monitor = model.center.monitor(for: id) {
                ContainerDetailView(monitor: monitor, containerID: containerID)
            } else {
                serverNotFound
            }
        }
    }

    /// The server was removed while one of its pages was open.
    private var serverNotFound: some View {
        ContentUnavailableView(
            "Server Not Found", systemImage: "server.rack",
            description: Text("The server was removed."))
    }
}
