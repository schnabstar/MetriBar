/// A group of endpoints that is fetched together. Views keep the feeds they
/// show active with `ServerMonitor.keepActive(_:)`. Only the plugins the
/// server publishes are asked for.
public enum Feed: Hashable, Sendable, CaseIterable {
    /// cpu, mem, load, uptime: menu bar, popover and dashboard header.
    case core
    case containers
    /// quicklook, processcount, memswap: dashboard overview.
    case overview
    /// fs, diskio, memswap
    case storage
    /// raid, smart, folders
    case storageHealth
    case network
    /// sensors and gpu; the temperatures count toward the health
    case sensors
    /// processcount and the top processes
    case processes
    /// vms
    case virtualMachines
    /// ports: the ports and web addresses Glances tests
    case ports
    /// The incidents Glances opened, which count toward the health.
    case incidents
    /// The alert events behind the incidents.
    case alerts
    /// cpu, mem, load and network history, refreshed less often; not fetched
    /// from a server that keeps no history
    case history
    /// The history of single items: fs, diskio, containers, gpu. Apart from
    /// `history`, because the overview does not show it and it is large.
    case itemHistory

    /// Fetched at `PollingSettings.historyInterval`.
    var isHistory: Bool {
        self == .history || self == .itemHistory
    }

    /// Feeds every monitor fetches, also when no view is visible.
    public static let background: Set<Feed> = [.core, .containers, .sensors, .incidents]
}

public struct PollingSettings: Sendable, Equatable {
    /// Interval while only the menu bar needs data.
    public var baseInterval: Duration
    /// Interval while the popover or the dashboard shows the server.
    public var liveInterval: Duration
    /// Minimum time between two history downloads.
    public var historyInterval: Duration
    /// Time after which the plugin list, the version and the system
    /// information are read again: a restart of Glances takes a second or
    /// two and usually falls between two polls.
    public var handshakeInterval: Duration
    /// Upper bound for the delay after repeated failures.
    public var maxBackoff: Duration
    /// Consecutive failures after which the last values count as stale.
    public var staleAfterFailures: Int
    public var topProcessCount: Int

    public init(
        baseInterval: Duration = .seconds(10),
        liveInterval: Duration = .seconds(2),
        historyInterval: Duration = .seconds(30),
        handshakeInterval: Duration = .seconds(60),
        maxBackoff: Duration = .seconds(60),
        staleAfterFailures: Int = 3,
        topProcessCount: Int = 50
    ) {
        self.baseInterval = baseInterval
        self.liveInterval = liveInterval
        self.historyInterval = historyInterval
        self.handshakeInterval = handshakeInterval
        self.maxBackoff = maxBackoff
        self.staleAfterFailures = staleAfterFailures
        self.topProcessCount = topProcessCount
    }
}
