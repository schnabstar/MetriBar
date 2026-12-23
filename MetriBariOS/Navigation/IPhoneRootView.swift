import MetriBarKit
import SwiftUI

/// Tabs for servers, alerts and settings; each tab drills down in its own
/// navigation stack.
struct IPhoneRootView: View {
    @Environment(AppModel.self) private var model
    @Environment(WindowState.self) private var window
    @State private var selectedTab: IPhoneTab = .servers
    @State private var serverPath: [IPhoneRoute] = []
    @State private var alertsPath: [IPhoneRoute] = []

    enum IPhoneTab: Hashable {
        case servers, alerts, settings
    }

    var body: some View {
        @Bindable var window = window
        TabView(selection: $selectedTab) {
            Tab("Servers", systemImage: "server.rack", value: .servers) {
                NavigationStack(path: $serverPath) {
                    IPhoneServerListView()
                        .navigationDestination(for: IPhoneRoute.self) { IPhoneRouteView(route: $0) }
                }
                .environment(\.pushRoute, PushRouteAction { serverPath.append($0) })
            }
            Tab("Alerts", systemImage: "bell", value: .alerts) {
                NavigationStack(path: $alertsPath) {
                    IPhoneAlertsListView()
                        .navigationDestination(for: IPhoneRoute.self) { IPhoneRouteView(route: $0) }
                }
                .environment(\.pushRoute, PushRouteAction { alertsPath.append($0) })
            }
            .badge(AlertItem.count(in: model))
            Tab("Settings", systemImage: "gear", value: .settings) {
                NavigationStack {
                    IOSSettingsView()
                }
            }
        }
        // The tab bar steps back while reading long lists and charts.
        .tabBarMinimizeBehavior(.onScrollDown)
        .sheet(isPresented: $window.isAddingServer) {
            AddServerSheet()
        }
        .onChange(of: window.navigationRequest) { showRequestedServer() }
        .onChange(of: window.isShowingSettings) {
            guard window.isShowingSettings else { return }
            selectedTab = .settings
            window.isShowingSettings = false
        }
        #if DEBUG
            .task { await applyDebugLaunch() }
        #endif
    }

    /// A widget or a notification asked for a server, maybe for its alerts.
    private func showRequestedServer() {
        selectedTab = .servers
        guard let monitor = window.monitor(in: model) else {
            serverPath = []
            return
        }
        serverPath = [.server(monitor.id)]
        if window.section != .overview {
            serverPath.append(.section(monitor.id, window.section))
        }
    }

    #if DEBUG
        /// Opens what `-MetriBarTab` and `-MetriBarSection` ask for.
        private func applyDebugLaunch() async {
            switch IOSDebugLaunch.tab {
            case "alerts": selectedTab = .alerts
            case "settings": selectedTab = .settings
            default: break
            }
            guard let id = model.selectedServerID, let name = IOSDebugLaunch.sectionName else { return }
            serverPath = [.server(id)]
            switch name {
            case "server":
                break
            case "process", "container":
                serverPath.append(.section(id, name == "process" ? .processes : .containers))
                for _ in 0..<50 {
                    if let route = IOSDebugLaunch.detailRoute(name, in: model) {
                        serverPath.append(route)
                        return
                    }
                    try? await Task.sleep(for: .milliseconds(100))
                }
            default:
                if let section = DashboardSection(rawValue: name) { serverPath.append(.section(id, section)) }
            }
        }
    #endif
}
