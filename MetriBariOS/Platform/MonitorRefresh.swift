import MetriBarKit
import SwiftUI

extension ServerMonitor {
    /// Polls now and returns once an answer or an error arrived, at most
    /// after five seconds, so pull to refresh shows its spinner as long as
    /// the request takes.
    func refreshed() async {
        let lastSuccess = lastSuccess
        let failures = consecutiveFailures
        refresh()
        for _ in 0..<50 {
            try? await Task.sleep(for: .milliseconds(100))
            if Task.isCancelled || self.lastSuccess != lastSuccess || consecutiveFailures != failures { return }
        }
    }
}

extension MonitorCenter {
    /// Refreshes every server and waits for all of them.
    func refreshedAll() async {
        await withTaskGroup(of: Void.self) { group in
            for monitor in monitors {
                group.addTask { await monitor.refreshed() }
            }
        }
    }
}
