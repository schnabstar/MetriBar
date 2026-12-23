import Foundation
import Observation

/// Owns one `ServerMonitor` per configured server and summarizes their
/// health for the menu bar.
@MainActor
@Observable
public final class MonitorCenter {
    /// Monitors in the order of the configuration.
    public private(set) var monitors: [ServerMonitor] = []
    public private(set) var settings: PollingSettings
    /// Feeds every monitor fetches in the background besides the usual ones.
    public private(set) var extraBackgroundFeeds: Set<Feed> = []
    public private(set) var rules: [ThresholdRule] = []

    @ObservationIgnored private let clock: any Clock<Duration>
    @ObservationIgnored private let makeClient: @MainActor (ServerConfig) -> GlancesClient

    public init(
        settings: PollingSettings = PollingSettings(),
        clock: any Clock<Duration> = ContinuousClock(),
        makeClient: @escaping @MainActor (ServerConfig) -> GlancesClient
    ) {
        self.settings = settings
        self.clock = clock
        self.makeClient = makeClient
    }

    /// Worst health of all enabled servers.
    public var health: ServerHealth {
        monitors.filter { $0.config.isEnabled }.map(\.health).max() ?? .unknown
    }

    public func monitor(for id: UUID) -> ServerMonitor? {
        monitors.first { $0.id == id }
    }

    /// Creates, updates, reorders and removes monitors to match `configs`.
    public func apply(_ configs: [ServerConfig]) {
        var seen = Set<UUID>()
        let configs = configs.filter { seen.insert($0.id).inserted }
        let existing = Dictionary(monitors.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })

        monitors = configs.map { config in
            if let monitor = existing[config.id] {
                if monitor.config != config {
                    monitor.update(config: config, client: makeClient(config))
                }
                return monitor
            }
            let monitor = ServerMonitor(config: config, client: makeClient(config), settings: settings, clock: clock)
            monitor.setExtraBackgroundFeeds(extraBackgroundFeeds)
            monitor.setRules(rules)
            monitor.start()
            return monitor
        }
        for (id, monitor) in existing where !seen.contains(id) {
            monitor.stop()
        }
    }

    /// Rebuilds the client of one server, for example after its password
    /// changed in the Keychain.
    public func reconnect(_ id: UUID) {
        guard let monitor = monitor(for: id) else { return }
        monitor.update(config: monitor.config, client: makeClient(monitor.config))
    }

    public func update(settings: PollingSettings) {
        self.settings = settings
        for monitor in monitors {
            monitor.update(settings: settings)
        }
    }

    /// Hands the rules to the monitors; each one keeps those for its server.
    public func setRules(_ rules: [ThresholdRule]) {
        guard rules != self.rules else { return }
        self.rules = rules
        for monitor in monitors {
            monitor.setRules(rules)
        }
    }

    public func setExtraBackgroundFeeds(_ feeds: Set<Feed>) {
        guard feeds != extraBackgroundFeeds else { return }
        extraBackgroundFeeds = feeds
        for monitor in monitors {
            monitor.setExtraBackgroundFeeds(feeds)
        }
    }

    public func refreshAll() {
        for monitor in monitors where monitor.config.isEnabled {
            monitor.refresh()
        }
    }

    /// Polls every server once, for a background refresh, and leaves polling
    /// paused.
    ///
    /// - Parameters:
    ///   - ids: Only these servers; `nil` for all.
    ///   - timeout: How long to wait for a server. The time of a background
    ///     refresh is short, and one that is off must not use it up.
    /// - Returns: The servers that answered.
    public func pollOnce(only ids: Set<UUID>? = nil, timeout: Duration = .seconds(8)) async -> Set<UUID> {
        let clock = clock
        return await withTaskGroup(of: UUID?.self) { group in
            for monitor in monitors where ids?.contains(monitor.id) ?? true {
                group.addTask {
                    await withTaskGroup(of: Bool.self) { race in
                        race.addTask { await monitor.pollOnce() }
                        race.addTask {
                            try? await clock.sleep(for: timeout)
                            return false
                        }
                        let answered = await race.next() ?? false
                        race.cancelAll()
                        return answered ? monitor.id : nil
                    }
                }
            }
            var answered: Set<UUID> = []
            for await case let id? in group { answered.insert(id) }
            return answered
        }
    }

    public func handle(_ event: SystemEvent) {
        for monitor in monitors {
            switch event {
            case .willSleep: monitor.pause()
            case .didWake, .networkChanged: monitor.resume()
            }
        }
    }

    public func stopAll() {
        for monitor in monitors {
            monitor.stop()
        }
    }
}
