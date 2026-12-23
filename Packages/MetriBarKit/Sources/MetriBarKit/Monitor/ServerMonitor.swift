import Foundation
import OSLog
import Observation

/// Polls one Glances server and publishes what it knows as `snapshot`.
///
/// The background feeds (`Feed.background`) are fetched every
/// `baseInterval` so the menu bar stays current. Views keep further feeds
/// active with `keepActive(_:)`; while any view does, all active feeds are
/// fetched every `liveInterval`.
@MainActor
@Observable
public final class ServerMonitor: Identifiable {
    public nonisolated let id: UUID
    public private(set) var config: ServerConfig
    public private(set) var state: ConnectionState = .idle
    public private(set) var snapshot = ServerSnapshot()
    /// Errors of individual feeds while the connection itself works, for
    /// example a plugin that fails on this server.
    public private(set) var feedErrors: [Feed: GlancesError] = [:]
    public private(set) var lastSuccess: Date?
    /// `true` after `staleAfterFailures` failed attempts in a row: the values
    /// in `snapshot` are outdated.
    public private(set) var isStale = false
    public private(set) var consecutiveFailures = 0
    /// The user's rules for this server, with the hold time applied: `ok`
    /// while a rule does not fire, its level while it does. They count for
    /// `health` like the levels Glances reports.
    public private(set) var ruleConditions: [Condition] = []

    @ObservationIgnored private var client: GlancesClient
    @ObservationIgnored private var settings: PollingSettings
    @ObservationIgnored private let clock: any Clock<Duration>
    /// The wall clock, for the time stamps of the feeds and the rules.
    @ObservationIgnored private let now: @MainActor () -> Date
    @ObservationIgnored private var loopTask: Task<Void, Never>?
    @ObservationIgnored private var isRunning = false
    @ObservationIgnored private var isPaused = false
    @ObservationIgnored private var needsHandshake = true
    @ObservationIgnored private var lastHandshake: Date?
    @ObservationIgnored private var subscriptions: [Feed: Int] = [:]
    @ObservationIgnored private var rules: [ThresholdRule] = []
    @ObservationIgnored private var ruleEvaluator = RuleEvaluator()
    @ObservationIgnored private var backgroundFeeds = Feed.background
    /// Time since the last download of each history.
    @ObservationIgnored private var historyAges: [Feed: Duration] = [:]
    @ObservationIgnored private var retryAfter: Duration?

    public init(
        config: ServerConfig,
        client: GlancesClient,
        settings: PollingSettings = PollingSettings(),
        clock: any Clock<Duration> = ContinuousClock(),
        now: @escaping @MainActor () -> Date = { Date() }
    ) {
        self.id = config.id
        self.config = config
        self.client = client
        self.settings = settings
        self.clock = clock
        self.now = now
    }

    // MARK: - Derived state

    public var displayName: String {
        config.name.isEmpty ? (snapshot.system?.hostname ?? config.displayName) : config.name
    }

    public var health: ServerHealth {
        switch state {
        case .idle, .connecting:
            return .unknown
        case .needsCredentials, .unsupportedVersion:
            return .offline
        case .failed:
            // Tolerate single failures as long as the last values are recent.
            return isStale || lastSuccess == nil ? .offline : dataHealth
        case .connected:
            return dataHealth
        }
    }

    private var dataHealth: ServerHealth {
        let level = max(snapshot.worstLevel, ruleConditions.map(\.level).max() ?? .unknown)
        if level >= .critical { return .critical }
        if level >= .warning || snapshot.hasUnhealthyContainers { return .warning }
        return .ok
    }

    /// The conditions the notifications may look at, and the kinds whose
    /// values must not be trusted right now.
    ///
    /// When an optional feed fails (the file systems, say) while the core
    /// feed works, the monitor keeps the old values and records the error
    /// separately. Those values say nothing about the present, so they are
    /// left out, as are values of a feed that was not fetched for `maxAge`.
    public func watchedConditions(now: Date, maxAge: TimeInterval = 300) -> WatchedConditions {
        var unavailable: Set<Condition.Kind> = []
        for kind in Condition.Kind.allCases {
            guard let feed = kind.feed else { continue }
            let fresh = snapshot.updated[feed].map { now.timeIntervalSince($0) <= maxAge } ?? false
            if feedErrors[feed] != nil || !fresh { unavailable.insert(kind) }
        }
        return WatchedConditions(
            conditions: snapshot.conditions.filter { !unavailable.contains($0.kind) }, unavailable: unavailable)
    }

    private var isHalted: Bool {
        switch state {
        case .needsCredentials, .unsupportedVersion: true
        default: false
        }
    }

    private var currentInterval: Duration {
        subscriptions.isEmpty ? settings.baseInterval : settings.liveInterval
    }

    // MARK: - Lifecycle

    public func start() {
        guard !isRunning, config.isEnabled else { return }
        isRunning = true
        isPaused = false
        reschedule(pollNow: true)
    }

    public func stop() {
        ruleEvaluator.suspend()
        isRunning = false
        loopTask?.cancel()
        loopTask = nil
        state = .idle
    }

    /// Stops polling until `resume()`, for example while the Mac sleeps.
    public func pause() {
        // Sleeping must not count towards a hold time either.
        ruleEvaluator.suspend()
        isPaused = true
        loopTask?.cancel()
        loopTask = nil
    }

    /// Continues polling with an immediate request. Does not retry after the
    /// server rejected the credentials or the version; use `refresh()`.
    public func resume() {
        guard isRunning, !isHalted else { return }
        // The time since the last look in the background was not observed.
        if isPaused { ruleEvaluator.suspend() }
        isPaused = false
        reschedule(pollNow: true)
    }

    /// Fetches the background feeds once and does not go on polling, for a
    /// background refresh while the app is not on screen. Call `resume()` to
    /// continue.
    ///
    /// - Returns: Whether the server answered.
    public func pollOnce() async -> Bool {
        guard config.isEnabled, !isHalted else { return false }
        isRunning = true
        isPaused = true
        loopTask?.cancel()
        loopTask = nil
        await poll(backgroundFeeds)
        return !Task.isCancelled && state == .connected
    }

    /// Polls immediately and reads the plugin list again. Also retries after
    /// rejected credentials or an unsupported version, because the user asked
    /// for it.
    public func refresh() {
        guard isRunning else { return start() }
        isPaused = false
        needsHandshake = true
        reschedule(pollNow: true)
    }

    /// Sets the rules for this server; rules of other servers are ignored.
    public func setRules(_ rules: [ThresholdRule]) {
        let mine = rules.filter { $0.appliesTo(id) }
        guard mine != self.rules else { return }
        self.rules = mine
        refreshRuleConditions()
    }

    private func refreshRuleConditions() {
        let unavailable = Set(Feed.allCases.filter { feedErrors[$0] != nil || snapshot.updated[$0] == nil })
        ruleConditions = ruleEvaluator.evaluate(
            rules: rules, snapshot: snapshot, unavailable: unavailable, now: now())
    }

    /// Fetches `feeds` in the background besides the ones every monitor
    /// fetches, for example the file systems while notifications watch them.
    public func setExtraBackgroundFeeds(_ feeds: Set<Feed>) {
        let next = Feed.background.union(feeds)
        guard next != backgroundFeeds else { return }
        let added = next.subtracting(backgroundFeeds)
        backgroundFeeds = next
        if !added.isEmpty, isRunning, !isPaused, !isHalted { reschedule(pollNow: true) }
    }

    /// Applies a changed configuration or new credentials.
    public func update(config: ServerConfig, client: GlancesClient) {
        // A setting that does not concern the connection must not restart it.
        // Not for an unchanged config: that is a new client for the same server.
        var connectionOnly = self.config
        connectionOnly.notificationsEnabled = config.notificationsEnabled
        if config != self.config, connectionOnly == config {
            self.config = config
            return
        }
        let endpointChanged = config.url != self.config.url || config.username != self.config.username
        self.config = config
        self.client = client
        needsHandshake = true
        if endpointChanged {
            snapshot = ServerSnapshot()
            ruleEvaluator = RuleEvaluator()
            ruleConditions = []
            feedErrors = [:]
            lastSuccess = nil
            isStale = false
            consecutiveFailures = 0
            historyAges = [:]
        }
        guard config.isEnabled else { return stop() }
        if isRunning {
            state = .connecting
            reschedule(pollNow: true)
        } else {
            start()
        }
    }

    public func update(settings: PollingSettings) {
        guard settings != self.settings else { return }
        self.settings = settings
        if isRunning, !isPaused, !isHalted { reschedule(pollNow: false) }
    }

    // MARK: - Subscriptions

    /// Keeps `feeds` active until the calling task is cancelled. Use it from
    /// a view's `.task` modifier.
    public func keepActive(_ feeds: Set<Feed>) async {
        addSubscription(feeds)
        defer { removeSubscription(feeds) }
        let (stream, continuation) = AsyncStream<Never>.makeStream()
        await withTaskCancellationHandler {
            for await _ in stream {}
        } onCancel: {
            continuation.finish()
        }
    }

    private func addSubscription(_ feeds: Set<Feed>) {
        let wasLive = !subscriptions.isEmpty
        let newlyActive = feeds.filter { subscriptions[$0, default: 0] == 0 && !backgroundFeeds.contains($0) }
        for feed in feeds {
            subscriptions[feed, default: 0] += 1
        }
        for feed in newlyActive where feed.isHistory { historyAges[feed] = nil }
        if isRunning, !isPaused, !isHalted, !wasLive || !newlyActive.isEmpty {
            reschedule(pollNow: true)
        }
    }

    private func removeSubscription(_ feeds: Set<Feed>) {
        for feed in feeds {
            let count = subscriptions[feed, default: 1] - 1
            subscriptions[feed] = count > 0 ? count : nil
        }
        if subscriptions.isEmpty, isRunning, !isPaused, !isHalted {
            reschedule(pollNow: false)
        }
    }

    // MARK: - Polling loop

    private func reschedule(pollNow: Bool) {
        loopTask?.cancel()
        loopTask = Task { [weak self] in
            await self?.runLoop(pollNow: pollNow)
        }
    }

    private func runLoop(pollNow: Bool) async {
        if !pollNow {
            guard await sleep(for: currentInterval) else { return }
        }
        while !Task.isCancelled {
            await poll(backgroundFeeds.union(subscriptions.keys))
            if Task.isCancelled || isHalted { return }
            guard await sleep(for: nextDelay()) else { return }
        }
    }

    private func sleep(for delay: Duration) async -> Bool {
        do {
            try await clock.sleep(for: delay)
        } catch {
            return false
        }
        historyAges = historyAges.mapValues { $0 + delay }
        return !Task.isCancelled
    }

    private func nextDelay() -> Duration {
        let interval = currentInterval
        guard consecutiveFailures > 0 else { return interval }
        let backoff = min(interval * (1 << min(consecutiveFailures - 1, 16)), max(settings.maxBackoff, interval))
        return max(backoff, retryAfter ?? .zero)
    }

    private func dueFeeds(of active: Set<Feed>) -> [Feed] {
        Feed.allCases.filter { feed in
            guard active.contains(feed) else { return false }
            guard feed.isHistory else { return true }
            // A server without history would answer every request with 404.
            guard snapshot.keepsHistory else { return false }
            return historyAges[feed].map { $0 >= settings.historyInterval } ?? true
        }
    }

    /// Glances can be restarted with other plugins or another version at any
    /// time, so what the handshake reads is only trusted for a while.
    private var isHandshakeDue: Bool {
        guard !needsHandshake, let lastHandshake else { return true }
        // `abs`, because the clock can be set back.
        return abs(now().timeIntervalSince(lastHandshake)) >= settings.handshakeInterval / .seconds(1)
    }

    private func poll(_ active: Set<Feed>) async {
        if case .idle = state { state = .connecting }
        if isHandshakeDue {
            guard await handshake() else { return }
        }

        let client = client
        let plugins = snapshot.plugins
        let settings = settings
        let results = await withTaskGroup(of: (Feed, Result<SnapshotUpdate, GlancesError>).self) { group in
            for feed in dueFeeds(of: active) {
                group.addTask {
                    (feed, await Self.fetch(feed, client: client, plugins: plugins, settings: settings))
                }
            }
            var results: [(Feed, Result<SnapshotUpdate, GlancesError>)] = []
            for await result in group {
                results.append(result)
            }
            return results
        }
        guard !Task.isCancelled else { return }
        apply(results)
    }

    /// Confirms Glances 5 and loads the plugin list and system information.
    private func handshake() async -> Bool {
        do throws(GlancesError) {
            let status = try await client.checkServer()
            let plugins = Set(try await client.get(.pluginsList))
            let system = plugins.contains("system") ? try await client.get(.system) : nil
            guard !Task.isCancelled else { return false }
            snapshot.status = status
            snapshot.plugins = plugins
            snapshot.system = system?.value
            lastHandshake = now()
            if !snapshot.keepsHistory {
                // The server stopped keeping a history: drop what it sent before.
                snapshot.history = HistorySet()
                for feed in Feed.allCases where feed.isHistory {
                    snapshot.updated[feed] = nil
                    feedErrors[feed] = nil
                }
            }
            needsHandshake = false
            return true
        } catch {
            if !Task.isCancelled { recordFailure(error) }
            return false
        }
    }

    private func apply(_ results: [(Feed, Result<SnapshotUpdate, GlancesError>)]) {
        // A failing core feed or rejected credentials make the server unusable;
        // errors of the other feeds are then only symptoms.
        for (feed, result) in results {
            if case .failure(let error) = result, feed == .core || error == .unauthorized {
                return recordFailure(error)
            }
        }
        let now = now()
        var next = snapshot
        for (feed, result) in results {
            switch result {
            case .success(let update):
                update(&next)
                next.updated[feed] = now
                feedErrors[feed] = nil
                if feed.isHistory { historyAges[feed] = .zero }
            case .failure(.cancelled):
                continue
            case .failure(let error):
                feedErrors[feed] = error
            }
        }
        snapshot = next
        refreshRuleConditions()
        consecutiveFailures = 0
        retryAfter = nil
        isStale = false
        lastSuccess = now
        transition(to: .connected)
    }

    private func recordFailure(_ error: GlancesError) {
        guard error != .cancelled else { return }
        // The time of the outage must not count towards a hold time.
        ruleEvaluator.suspend()
        consecutiveFailures += 1
        retryAfter = nil
        // Whatever went wrong, the server may come back as a different one.
        needsHandshake = true
        switch error {
        case .unauthorized:
            transition(to: .needsCredentials)
        case .unsupportedVersion(let version):
            transition(to: .unsupportedVersion(version))
        case .rateLimited(let after):
            transition(to: .failed(error))
            retryAfter = after
        default:
            transition(to: .failed(error))
        }
        if consecutiveFailures >= settings.staleAfterFailures {
            isStale = true
        }
    }

    @ObservationIgnored private static let logger = Logger(subsystem: "it.schnabel.MetriBar", category: "monitor")

    /// Sets `state` and logs changes. The error text may contain server
    /// details, so it stays private in the log; credentials never reach it.
    private func transition(to newState: ConnectionState) {
        guard newState != state else { return }
        state = newState
        Self.logger.notice("Server \(self.id, privacy: .public): \(String(describing: newState))")
    }

    // MARK: - Fetching

    typealias SnapshotUpdate = @Sendable (inout ServerSnapshot) -> Void

    nonisolated private static func fetch(
        _ feed: Feed, client: GlancesClient, plugins: Set<String>, settings: PollingSettings
    ) async -> Result<SnapshotUpdate, GlancesError> {
        do {
            return .success(try await update(for: feed, client: client, plugins: plugins, settings: settings))
        } catch let error as GlancesError {
            return .failure(error)
        } catch is CancellationError {
            return .failure(.cancelled)
        } catch {
            return .failure(.transport(.unknown))
        }
    }

    /// Asks only for the plugins the server publishes: each one can be turned
    /// off in `glances.conf` and answers with 404 then, which must not take
    /// the other values of its feed along.
    nonisolated private static func update(
        for feed: Feed, client: GlancesClient, plugins: Set<String>, settings: PollingSettings
    ) async throws -> SnapshotUpdate {
        func get<Response>(_ endpoint: Endpoint<Response>, if plugin: String) async throws -> Response? {
            plugins.contains(plugin) ? try await client.get(endpoint) : nil
        }

        switch feed {
        case .core:
            async let cpu = get(.cpu, if: "cpu")
            async let memory = get(.memory, if: "mem")
            async let load = get(.load, if: "load")
            async let uptime = get(.uptime, if: "uptime")
            let values = try await (cpu, memory, load, uptime)
            if plugins.isDisjoint(with: ["cpu", "mem", "load", "uptime"]) {
                // Something still has to show that the server answers and
                // accepts the credentials.
                _ = try await client.get(.pluginsList)
            }
            return {
                $0.cpu = values.0
                $0.memory = values.1
                $0.load = values.2
                $0.uptime = values.3?.value
            }
        case .containers:
            let containers = try await get(.containers, if: "containers")
            return { $0.containers = containers }
        case .overview:
            async let quickLook = get(.quickLook, if: "quicklook")
            async let processCount = get(.processCount, if: "processcount")
            async let swap = get(.swap, if: "memswap")
            let values = try await (quickLook, processCount, swap)
            return {
                $0.quickLook = values.0
                $0.processCount = values.1?.value
                $0.swap = values.2
            }
        case .storage:
            async let fileSystems = get(.fileSystems, if: "fs")
            async let diskIO = get(.diskIO, if: "diskio")
            async let swap = get(.swap, if: "memswap")
            let values = try await (fileSystems, diskIO, swap)
            return {
                $0.fileSystems = values.0
                $0.diskIO = values.1
                $0.swap = values.2
            }
        case .storageHealth:
            async let raid = get(.raid, if: "raid")
            async let smart = get(.smart, if: "smart")
            async let folders = get(.folders, if: "folders")
            let values = try await (raid, smart, folders)
            return {
                $0.raidArrays = values.0
                $0.smartDevices = values.1
                $0.folders = values.2
            }
        case .virtualMachines:
            let machines = try await get(.virtualMachines, if: "vms")
            return { $0.virtualMachines = machines }
        case .ports:
            let ports = try await get(.ports, if: "ports")
            return { $0.ports = ports }
        case .network:
            let network = try await get(.network, if: "network")
            return { $0.network = network }
        case .sensors:
            async let sensors = get(.sensors, if: "sensors")
            async let gpus = get(.gpu, if: "gpu")
            let values = try await (sensors, gpus)
            return {
                $0.sensors = values.0
                $0.gpus = values.1
            }
        case .processes:
            async let processCount = get(.processCount, if: "processcount")
            async let processes = get(.topProcesses(settings.topProcessCount), if: "processlist")
            let values = try await (processCount, processes)
            return {
                $0.processCount = values.0?.value
                $0.processes = values.1
            }
        case .incidents:
            let incidents = try await client.get(.incidents)
            return { $0.incidents = incidents }
        case .alerts:
            let alerts = try await client.get(.alerts)
            return { $0.alerts = alerts }
        case .history:
            async let cpu = get(.history("cpu"), if: "cpu")
            async let memory = get(.history("mem", field: "percent"), if: "mem")
            async let load = get(.history("load"), if: "load")
            async let network = get(.history("network"), if: "network")
            let values = try await (cpu, memory, load, network)
            return {
                $0.history.cpu = values.0
                $0.history.memory = values.1
                $0.history.load = values.2
                $0.history.network = values.3
            }
        case .itemHistory:
            async let fileSystems = get(.history("fs", field: "percent"), if: "fs")
            async let diskIO = get(.history("diskio"), if: "diskio")
            async let containers = get(.history("containers", field: "cpu_percent"), if: "containers")
            async let gpus = get(.history("gpu"), if: "gpu")
            let values = try await (fileSystems, diskIO, containers, gpus)
            return {
                $0.history.fileSystems = values.0
                $0.history.diskIO = values.1
                $0.history.containers = values.2
                $0.history.gpus = values.3
            }
        }
    }
}

public struct WatchedConditions: Sendable, Equatable {
    /// Conditions with current values.
    public var conditions: [Condition]
    /// Kinds without current values: their feed failed or is outdated.
    public var unavailable: Set<Condition.Kind>
}
