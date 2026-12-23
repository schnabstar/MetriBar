#if DEBUG
    import MetriBarKit
    import SwiftUI
    import UIKit

    /// Development tool for checking screens in the simulator with demo data.
    /// Launch with `-MetriBarDemo 1` to use a throwaway model with the demo
    /// server instead of the saved servers. `-MetriBarTab alerts|settings`
    /// chooses the tab; `-MetriBarSection storage` opens a section of the
    /// demo server, `-MetriBarSection process` or `container` the first
    /// process or container. `-MetriBarFakeRule 1` adds a rule that fires,
    /// `-MetriBarScrollToEnd 1` scrolls the server page to its end.
    @MainActor
    enum IOSDebugLaunch {
        static func makeModel() -> AppModel? {
            let arguments = UserDefaults.standard
            guard arguments.bool(forKey: "MetriBarDemo") else { return nil }
            let suite = "MetriBarDemo"
            let defaults = UserDefaults(suiteName: suite)!
            defaults.removePersistentDomain(forName: suite)
            let model = AppModel(
                configStore: ConfigStore(defaults: defaults), ruleStore: RuleStore(defaults: defaults),
                credentials: InMemoryCredentialStore(), defaults: defaults, observeSystemEvents: false,
                deliversNotifications: false)
            model.addDemoServer()
            if arguments.bool(forKey: "MetriBarFakeRule") {
                model.saveRule(ThresholdRule(metric: RuleMetric(.cpu), limit: 5, severity: .critical))
            }
            if let section = arguments.string(forKey: "MetriBarSection").flatMap(DashboardSection.init(rawValue:)) {
                model.dashboardSection = section
            }
            return model
        }

        /// `-MetriBarFakeBackgroundRefresh 1` runs the background refresh right
        /// after the app left the screen. The simulator never does it by itself.
        static func fakeBackgroundRefresh(for model: AppModel) {
            guard UserDefaults.standard.bool(forKey: "MetriBarFakeBackgroundRefresh") else { return }
            let id = UIApplication.shared.beginBackgroundTask()
            Task {
                await BackgroundRefresh.run(for: model)
                UIApplication.shared.endBackgroundTask(id)
            }
        }

        /// `-MetriBarScreen thresholds|notifications|add-server|new-rule`
        /// shows that screen alone, for screens behind a tap.
        static var screen: String? {
            UserDefaults.standard.string(forKey: "MetriBarScreen")
        }

        static var tab: String? {
            UserDefaults.standard.string(forKey: "MetriBarTab")
        }

        /// `-MetriBarScrollToEnd 1` shows the end of the server page.
        static var scrollsToEnd: Bool {
            UserDefaults.standard.bool(forKey: "MetriBarScrollToEnd")
        }

        static var sectionName: String? {
            UserDefaults.standard.string(forKey: "MetriBarSection")
        }

        /// The first process or container of the demo server, once it is there.
        static func detailRoute(_ name: String, in model: AppModel) -> IPhoneRoute? {
            guard let monitor = model.selectedMonitor else { return nil }
            if name == "process" {
                return monitor.snapshot.processes?.first?.pid.map { .process(monitor.id, pid: $0) }
            }
            return monitor.snapshot.containers?.items.first.flatMap { ContainerTableRow($0, now: .now) }
                .map { .container(monitor.id, id: $0.id) }
        }
    }
#endif

#if DEBUG
    /// A screen that is otherwise only reached by tapping, for screenshots.
    struct IOSDebugScreen: View {
        let name: String

        var body: some View {
            switch name {
            case "thresholds":
                NavigationStack { ThresholdSettingsView().navigationTitle("Thresholds") }
            case "notifications":
                NavigationStack { NotificationSettingsView().navigationTitle("Notifications") }
            case "add-server":
                AddServerSheet()
            case "edit-server":
                AddServerSheet(editingServerID: DemoServer.config().id)
            case "new-rule":
                RuleEditorView(rule: RuleTemplate.all[0].rule, isNew: true) { _ in }
            default:
                Text(verbatim: "Unknown screen \(name)")
            }
        }
    }
#endif
