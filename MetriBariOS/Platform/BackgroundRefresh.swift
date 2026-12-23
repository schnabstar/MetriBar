import BackgroundTasks
import OSLog
import UIKit

/// Asks the system for time to look at the servers while the app is not on
/// screen. The system decides when: often hours apart for an app that is
/// rarely opened, never while Background App Refresh is off.
@MainActor
enum BackgroundRefresh {
    /// Also in `BGTaskSchedulerPermittedIdentifiers` of the Info.plist.
    nonisolated static let identifier = (Bundle.main.bundleIdentifier ?? "it.schnabel.MetriBar") + ".refresh"

    private static let logger = Logger(subsystem: "it.schnabel.MetriBar", category: "background")

    /// Asks for the next run, or withdraws the request when there is no
    /// reason for one.
    static func schedule(for model: AppModel) {
        guard model.needsBackgroundRefresh else {
            BGTaskScheduler.shared.cancel(taskRequestWithIdentifier: identifier)
            return
        }
        let request = BGAppRefreshTaskRequest(identifier: identifier)
        request.earliestBeginDate = Date(timeIntervalSinceNow: 15 * 60)
        do {
            try BGTaskScheduler.shared.submit(request)
        } catch {
            // Always on the simulator, and while Background App Refresh is off.
            logger.notice("No background refresh: \(error.localizedDescription, privacy: .public)")
        }
    }

    /// Runs when the system grants the time, and asks for the next one first,
    /// because it may end this one early.
    static func run(for model: AppModel) async {
        schedule(for: model)
        logger.notice("Background refresh")
        await model.refreshInBackground { UIApplication.shared.applicationState != .active }
    }
}
