import Foundation
import Testing

@testable import MetriBarKit

@MainActor
struct ServerMonitorTests {
    let server = FixtureServer()
    let clock = ManualClock()

    /// A wall clock that a test moves.
    @MainActor
    private final class WallClock {
        private(set) var now = Date(timeIntervalSince1970: 1_800_000_000)

        func advance(by seconds: TimeInterval) {
            now += seconds
        }
    }

    private func makeMonitor(wall: WallClock? = nil) -> ServerMonitor {
        ServerMonitor(
            config: ServerConfig(url: URL(string: "https://glances.example.com")!),
            client: server.client(),
            clock: clock,
            now: { wall?.now ?? Date() }
        )
    }

    /// Waits until the monitor sleeps again and returns the delay.
    @discardableResult
    private func nextSleep(sourceLocation: SourceLocation = #_sourceLocation) async -> Duration? {
        await waitUntil("monitor did not sleep", sourceLocation: sourceLocation) { !clock.pendingDelays.isEmpty }
        return clock.pendingDelays.first
    }

    /// Advances the clock to the next wake-up and waits for the next sleep.
    @discardableResult
    private func tick(sourceLocation: SourceLocation = #_sourceLocation) async -> Duration? {
        guard let delay = clock.pendingDelays.first else {
            Issue.record("monitor is not sleeping", sourceLocation: sourceLocation)
            return nil
        }
        clock.advance(by: delay)
        return await nextSleep(sourceLocation: sourceLocation)
    }

    // MARK: - Polling

    @Test func startsWithHandshakeAndBackgroundFeeds() async {
        let monitor = makeMonitor()
        monitor.start()
        defer { monitor.stop() }

        #expect(await nextSleep() == .seconds(10))
        #expect(monitor.state == .connected)
        #expect(monitor.snapshot.status?.version == "5")
        #expect(monitor.snapshot.system?.hostname == "glances-host")
        #expect(monitor.snapshot.plugins.contains("containers"))
        #expect(monitor.snapshot.cpu != nil)
        #expect(monitor.snapshot.memory != nil)
        #expect(monitor.snapshot.load != nil)
        #expect(monitor.snapshot.uptime != nil)
        #expect(monitor.snapshot.containers?.items.isEmpty == false)
        #expect(monitor.lastSuccess != nil)
        #expect(monitor.displayName == "glances-host")
        // Feeds no view asked for are not fetched.
        #expect(monitor.snapshot.fileSystems == nil)
        #expect(server.count("/api/5/fs") == 0)
        #expect(server.count("/api/5/processlist/top/50") == 0)
    }

    @Test func pollsAgainAfterBaseIntervalWithoutRepeatingHandshake() async {
        let monitor = makeMonitor()
        monitor.start()
        defer { monitor.stop() }
        await nextSleep()

        #expect(await tick() == .seconds(10))
        #expect(await tick() == .seconds(10))
        #expect(server.count("/api/5/cpu") == 3)
        #expect(server.count("/status") == 1)
        #expect(server.count("/api/5/system") == 1)
    }

    @Test func keepActiveFetchesFeedsAtLiveInterval() async {
        let monitor = makeMonitor()
        monitor.start()
        defer { monitor.stop() }
        await nextSleep()

        let view = Task { await monitor.keepActive([.storage]) }
        await waitUntil { monitor.snapshot.fileSystems != nil }
        #expect(await nextSleep() == .seconds(2))
        #expect(monitor.snapshot.diskIO != nil)
        #expect(monitor.snapshot.swap != nil)

        // When the view disappears the monitor returns to the base interval
        // and stops fetching the storage feed.
        view.cancel()
        await waitUntil { clock.pendingDelays == [.seconds(10)] }
        let storageRequests = server.count("/api/5/fs")
        await tick()
        #expect(server.count("/api/5/fs") == storageRequests)
    }

    @Test func overlappingSubscriptionsAreCounted() async {
        let monitor = makeMonitor()
        monitor.start()
        defer { monitor.stop() }
        await nextSleep()

        let popover = Task { await monitor.keepActive([.core, .containers]) }
        let dashboard = Task { await monitor.keepActive([.core, .network]) }
        await waitUntil { monitor.snapshot.network != nil }
        popover.cancel()
        // The dashboard still needs live data.
        #expect(await nextSleep() == .seconds(2))
        dashboard.cancel()
        await waitUntil { clock.pendingDelays == [.seconds(10)] }
    }

    @Test func historyIsRefreshedAtItsOwnInterval() async {
        let monitor = makeMonitor()
        monitor.start()
        defer { monitor.stop() }
        await nextSleep()

        let view = Task { await monitor.keepActive([.history]) }
        defer { view.cancel() }
        await waitUntil { monitor.snapshot.history.cpu != nil }
        await nextSleep()
        #expect(monitor.snapshot.history.memory?.points("percent").isEmpty == false)
        #expect(monitor.snapshot.history.network?.items(for: "bytes_recv").isEmpty == false)

        // Live interval 2 s, history every 30 s: 14 more polls without history.
        for _ in 0..<14 { await tick() }
        #expect(server.count("/api/5/cpu/history") == 1)
        await tick()
        #expect(server.count("/api/5/cpu/history") == 2)
    }

    /// The two histories are asked for by different views and have their own age.
    @Test func itemHistoryIsRefreshedOnItsOwn() async {
        server.override("/api/5/fs/history", with: .json(#"{"timestamps": [1], "series": {"percent": {"/": [5]}}}"#))
        server.override("/api/5/diskio/history", with: .json(#"{"timestamps": [], "series": {}}"#))
        server.override("/api/5/containers/history", with: .json(#"{"timestamps": [], "series": {}}"#))
        let monitor = makeMonitor()
        monitor.start()
        defer { monitor.stop() }
        await nextSleep()

        let overview = Task { await monitor.keepActive([.history]) }
        defer { overview.cancel() }
        await waitUntil { monitor.snapshot.hasLoaded(.history) }
        await nextSleep()
        #expect(server.count("/api/5/fs/history") == 0)
        for _ in 0..<5 { await tick() }

        let section = Task { await monitor.keepActive([.history, .itemHistory]) }
        defer { section.cancel() }
        await waitUntil { monitor.snapshot.hasLoaded(.itemHistory) }
        #expect(monitor.snapshot.history.fileSystems?.items(for: "percent") == ["/"])
        #expect(monitor.snapshot.history.gpus == nil)
        #expect(server.count("/api/5/cpu/history") == 1)
        #expect(monitor.feedErrors.isEmpty)
    }

    // MARK: - Restarts of Glances

    /// Glances restarted with another version and with the processes turned on.
    private func restartGlances(plugins: String, version: String = "5.1.0") {
        server.override("/api/5/pluginslist", with: .json(plugins))
        server.override(
            "/status", with: .json(#"{"status": "ok", "version": "5", "glances_version": "\#(version)"}"#))
    }

    @Test func refreshReadsThePluginListAgain() async {
        server.override("/api/5/pluginslist", with: .json(#"["cpu", "mem", "load", "uptime", "system"]"#))
        let monitor = makeMonitor()
        monitor.start()
        defer { monitor.stop() }
        await nextSleep()
        #expect(monitor.snapshot.lacksPlugin("processlist"))

        restartGlances(plugins: #"["cpu", "mem", "load", "uptime", "system", "processlist"]"#)
        monitor.refresh()
        await waitUntil { !monitor.snapshot.lacksPlugin("processlist") }
        #expect(monitor.snapshot.status?.glancesVersion == "5.1.0")
        #expect(monitor.state == .connected)
    }

    @Test func noticesARestartAfterAFailedPoll() async {
        let monitor = makeMonitor()
        monitor.start()
        defer { monitor.stop() }
        await nextSleep()

        server.goOffline()
        await tick()
        server.reset()
        restartGlances(plugins: #"["cpu", "mem"]"#)
        await tick()
        #expect(monitor.state == .connected)
        #expect(monitor.snapshot.plugins == ["cpu", "mem"])
        #expect(monitor.snapshot.load == nil)
        #expect(monitor.snapshot.containers == nil)
    }

    /// A restart takes a second or two and usually falls between two polls.
    @Test func readsThePluginListAgainEveryMinute() async {
        let wall = WallClock()
        let monitor = makeMonitor(wall: wall)
        monitor.start()
        defer { monitor.stop() }
        await nextSleep()

        restartGlances(plugins: #"["cpu", "mem", "system"]"#)
        wall.advance(by: 50)
        await tick()
        #expect(server.count("/status") == 1)
        wall.advance(by: 10)
        await tick()
        #expect(server.count("/status") == 2)
        #expect(monitor.snapshot.plugins == ["cpu", "mem", "system"])
        #expect(monitor.snapshot.status?.glancesVersion == "5.1.0")
    }

    // MARK: - Failures

    @Test func backoffDoublesUpToTheMaximum() async {
        let monitor = makeMonitor()
        monitor.start()
        defer { monitor.stop() }
        await nextSleep()

        server.goOffline()
        #expect(await tick() == .seconds(10))
        #expect(await tick() == .seconds(20))
        #expect(await tick() == .seconds(40))
        #expect(await tick() == .seconds(60))
        #expect(await tick() == .seconds(60))
        #expect(monitor.state == .failed(.transport(.cannotConnectToHost)))
    }

    @Test func valuesTurnStaleAfterThreeFailuresAndRecover() async {
        let monitor = makeMonitor()
        monitor.start()
        defer { monitor.stop() }
        await nextSleep()
        let healthy = monitor.health

        server.goOffline(.timedOut)
        await tick()
        await tick()
        // Single failures keep the last values and their health.
        #expect(!monitor.isStale)
        #expect(monitor.health == healthy)
        await tick()
        #expect(monitor.isStale)
        #expect(monitor.health == .offline)
        #expect(monitor.snapshot.cpu != nil)  // last values stay visible

        server.reset()
        #expect(await tick() == .seconds(10))
        #expect(monitor.state == .connected)
        #expect(!monitor.isStale)
        #expect(monitor.consecutiveFailures == 0)
    }

    @Test func rejectedCredentialsStopPollingUntilRefresh() async {
        let monitor = makeMonitor()
        monitor.start()
        defer { monitor.stop() }
        await nextSleep()

        server.override("/api/5/cpu", with: .json(#"{"detail": "Not authenticated"}"#, status: 401))
        clock.advance(by: .seconds(10))
        await waitUntil { monitor.state == .needsCredentials }
        try? await Task.sleep(for: .milliseconds(50))
        #expect(clock.pendingDelays.isEmpty)
        #expect(monitor.health == .offline)

        // No further login attempts, however much time passes.
        let requests = server.paths.count
        clock.advance(by: .seconds(3600))
        try? await Task.sleep(for: .milliseconds(50))
        #expect(server.paths.count == requests)

        server.reset()
        monitor.refresh()
        await waitUntil { monitor.state == .connected }
        #expect(server.count("/status") == 2)  // handshake repeated
    }

    @Test func rateLimitWaitsForRetryAfter() async {
        let monitor = makeMonitor()
        monitor.start()
        defer { monitor.stop() }
        await nextSleep()

        server.override("/api/5/cpu", with: StubTransport.Reply(status: 429, headers: ["Retry-After": "45"]))
        #expect(await tick() == .seconds(45))
        #expect(monitor.state == .failed(.rateLimited(retryAfter: .seconds(45))))
    }

    @Test func unsupportedVersionStopsPolling() async {
        server.override("/status", with: .json(#"{"status": "ok", "version": "6", "glances_version": "6.0.0"}"#))
        let monitor = makeMonitor()
        monitor.start()
        defer { monitor.stop() }

        await waitUntil { monitor.state == .unsupportedVersion("6.0.0") }
        try? await Task.sleep(for: .milliseconds(50))
        #expect(clock.pendingDelays.isEmpty)
        #expect(server.count("/api/5/cpu") == 0)
    }

    @Test func detectsGlances4() async {
        server.override("/status", with: .json(#"{"detail": "Not Found"}"#, status: 404))
        server.override("/api/4/status", with: .json(#"{"version": "4.5.8"}"#))
        let monitor = makeMonitor()
        monitor.start()
        defer { monitor.stop() }

        await waitUntil { monitor.state == .unsupportedVersion("4") }
    }

    @Test func failingOptionalFeedKeepsTheConnection() async {
        server.override("/api/5/sensors", with: StubTransport.Reply(status: 500))
        let monitor = makeMonitor()
        monitor.start()
        defer { monitor.stop() }
        await nextSleep()

        let view = Task { await monitor.keepActive([.sensors]) }
        defer { view.cancel() }
        await waitUntil { monitor.feedErrors[.sensors] != nil }
        #expect(monitor.feedErrors[.sensors] == .http(status: 500, detail: nil))
        #expect(monitor.state == .connected)
        #expect(monitor.snapshot.cpu != nil)
    }

    @Test func skipsPluginsTheServerDoesNotPublish() async {
        server.override("/api/5/pluginslist", with: .json(#"["cpu", "mem", "load", "uptime", "system"]"#))
        let monitor = makeMonitor()
        monitor.start()
        defer { monitor.stop() }
        await nextSleep()

        let view = Task { await monitor.keepActive([.sensors, .history]) }
        defer { view.cancel() }
        await waitUntil { monitor.snapshot.history.cpu != nil }
        #expect(monitor.snapshot.containers == nil)
        #expect(monitor.snapshot.sensors == nil)
        #expect(monitor.snapshot.history.network == nil)
        #expect(server.count("/api/5/containers") == 0)
        #expect(server.count("/api/5/sensors") == 0)
        #expect(server.count("/api/5/network/history") == 0)
    }

    @Test func worksWithoutTheProcessPlugins() async {
        // A server with `[processlist] disable=True` publishes neither plugin;
        // the overview must not fail because of the process count.
        server.override(
            "/api/5/pluginslist",
            with: .json(#"["cpu", "mem", "load", "uptime", "system", "quicklook", "memswap"]"#))
        let monitor = makeMonitor()
        monitor.start()
        defer { monitor.stop() }
        await nextSleep()

        let view = Task { await monitor.keepActive([.overview, .processes]) }
        defer { view.cancel() }
        await waitUntil { monitor.snapshot.quickLook != nil }
        await waitUntil { monitor.snapshot.updated[.processes] != nil }
        #expect(monitor.snapshot.swap != nil)
        #expect(monitor.snapshot.processCount == nil)
        #expect(monitor.snapshot.processes == nil)
        #expect(monitor.snapshot.lacksPlugin("processlist"))
        #expect(monitor.feedErrors.isEmpty)
        #expect(server.count("/api/5/processcount") == 0)
        #expect(server.count("/api/5/processlist/top/50") == 0)
    }

    /// Each plugin can be turned off in `glances.conf`. The server then leaves
    /// it out of the plugin list and answers 404, which used to make the whole
    /// server unreadable.
    @Test(arguments: ["cpu", "mem", "load", "uptime", "system"])
    func staysConnectedWithoutAPlugin(_ plugin: String) async throws {
        try turnOff([plugin])
        let monitor = makeMonitor()
        monitor.start()
        defer { monitor.stop() }

        #expect(await nextSleep() == .seconds(10))
        #expect(monitor.state == .connected)
        #expect(monitor.health != .offline)
        #expect(monitor.snapshot.hasLoaded(.core))
        #expect((monitor.snapshot.cpu == nil) == (plugin == "cpu"))
        #expect((monitor.snapshot.memory == nil) == (plugin == "mem"))
        #expect((monitor.snapshot.load == nil) == (plugin == "load"))
        #expect((monitor.snapshot.uptime == nil) == (plugin == "uptime"))
        #expect((monitor.snapshot.system == nil) == (plugin == "system"))
        #expect(server.count("/api/5/\(plugin)") == 0)
    }

    @Test func missingPluginsDoNotTakeTheirFeedAlong() async throws {
        try turnOff(["quicklook", "diskio", "mem"])
        let monitor = makeMonitor()
        monitor.start()
        defer { monitor.stop() }
        await nextSleep()

        let view = Task { await monitor.keepActive([.overview, .storage, .network, .history]) }
        defer { view.cancel() }
        await waitUntil {
            [.overview, .storage, .network, .history].allSatisfy { monitor.snapshot.hasLoaded($0) }
        }
        #expect(monitor.feedErrors.isEmpty)
        #expect(monitor.snapshot.quickLook == nil)
        #expect(monitor.snapshot.swap != nil)
        #expect(monitor.snapshot.processCount != nil)
        #expect(monitor.snapshot.diskIO == nil)
        #expect(monitor.snapshot.fileSystems != nil)
        #expect(monitor.snapshot.history.memory == nil)
        #expect(monitor.snapshot.history.cpu != nil)
    }

    @Test func noticesAnOutageWithoutAnyCorePlugin() async throws {
        try turnOff(["cpu", "mem", "load", "uptime"])
        let monitor = makeMonitor()
        monitor.start()
        defer { monitor.stop() }
        await nextSleep()
        #expect(monitor.state == .connected)

        server.goOffline()
        await tick()
        #expect(monitor.state == .failed(.transport(.cannotConnectToHost)))
    }

    /// Takes `names` out of the plugin list and lets them answer like a
    /// plugin that is turned off.
    private func turnOff(_ names: [String]) throws {
        let all = try JSONDecoder().decode([String].self, from: Fixture.data("pluginslist"))
        let list = try JSONEncoder().encode(all.filter { !names.contains($0) })
        server.override("/api/5/pluginslist", with: .json(String(decoding: list, as: UTF8.self)))
        for name in names {
            for path in ["/api/5/\(name)", "/api/5/\(name)/history"] {
                server.override(path, with: .json(#"{"detail": "Plugin '\#(name)' not found"}"#, status: 404))
            }
        }
    }

    @Test func skipsTheHistoryOfAServerThatKeepsNone() async {
        server.override(
            "/status", with: .json(#"{"status": "ok", "version": "5", "glances_version": "5.0.0", "history": false}"#))
        let monitor = makeMonitor()
        monitor.start()
        defer { monitor.stop() }
        await nextSleep()

        let view = Task { await monitor.keepActive([.history, .storage]) }
        defer { view.cancel() }
        await waitUntil { monitor.snapshot.fileSystems != nil }
        #expect(!monitor.snapshot.keepsHistory)
        #expect(monitor.snapshot.history == HistorySet())
        #expect(monitor.feedErrors[.history] == nil)
        #expect(server.count("/api/5/cpu/history") == 0)
        #expect(server.count("/api/5/load/history") == 0)
    }

    @Test func dropsTheHistoryWhenTheServerStopsKeepingIt() async {
        let monitor = makeMonitor()
        monitor.start()
        defer { monitor.stop() }
        await nextSleep()
        let view = Task { await monitor.keepActive([.history]) }
        defer { view.cancel() }
        await waitUntil { monitor.snapshot.history.cpu != nil }

        // Glances restarted with `--disable-history`; a new client for the same
        // server (as after a reconnect) repeats the handshake.
        server.override(
            "/status", with: .json(#"{"status": "ok", "version": "5", "glances_version": "5.0.0", "history": false}"#))
        monitor.update(config: monitor.config, client: server.client())
        await waitUntil { server.count("/status") == 2 }
        await waitUntil { monitor.snapshot.history == HistorySet() }
        #expect(monitor.snapshot.updated[.history] == nil)
        let requests = server.count("/api/5/cpu/history")
        await nextSleep()
        await tick()
        #expect(server.count("/api/5/cpu/history") == requests)
    }

    // MARK: - Lifecycle

    @Test func pauseStopsRequestsAndResumePollsImmediately() async {
        let monitor = makeMonitor()
        monitor.start()
        defer { monitor.stop() }
        await nextSleep()

        monitor.pause()
        #expect(clock.pendingDelays.isEmpty)
        let requests = server.paths.count
        clock.advance(by: .seconds(600))
        try? await Task.sleep(for: .milliseconds(50))
        #expect(server.paths.count == requests)

        monitor.resume()
        #expect(await nextSleep() == .seconds(10))
        #expect(server.count("/api/5/cpu") == 2)
    }

    @Test func changingTheURLStartsOver() async {
        let monitor = makeMonitor()
        monitor.start()
        defer { monitor.stop() }
        await nextSleep()

        let other = FixtureServer()
        let config = ServerConfig(id: monitor.id, url: URL(string: "https://other.example.com")!)
        monitor.update(config: config, client: other.client())
        #expect(monitor.snapshot.cpu == nil)
        await waitUntil { monitor.state == .connected }
        #expect(other.count("/status") == 1)
        #expect(monitor.config.url.host() == "other.example.com")
    }

    @Test func disabledServersDoNotPoll() async {
        let monitor = ServerMonitor(
            config: ServerConfig(url: URL(string: "https://glances.example.com")!, isEnabled: false),
            client: server.client(), clock: clock)
        monitor.start()
        try? await Task.sleep(for: .milliseconds(50))
        #expect(monitor.state == .idle)
        #expect(server.paths.isEmpty)
    }

    // MARK: - Health

    @Test func healthFollowsGlancesLevels() async {
        server.override(
            "/api/5/cpu",
            with: .json(#"{"total": 97.0, "_levels": {"total": {"level": "critical", "prominent": true}}}"#))
        let monitor = makeMonitor()
        monitor.start()
        defer { monitor.stop() }
        await nextSleep()
        #expect(monitor.health == .critical)

        server.override("/api/5/cpu", with: .json(#"{"total": 80.0, "_levels": {"total": {"level": "warning"}}}"#))
        await tick()
        #expect(monitor.health == .warning)
    }

    /// The status must not depend on whether the storage section is open.
    @Test func incidentsOfOtherPluginsCountForTheHealth() async {
        func incident(_ plugin: String, _ level: String, ongoing: Bool) -> StubTransport.Reply {
            .json(
                #"{"is_initializing": false, "incidents": [{"plugin": "\#(plugin)", "key": "x", "field": "percent", "#
                    + #""level": "\#(level)", "ongoing": \#(ongoing)}]}"#)
        }
        server.override("/api/5/alert/incidents", with: incident("fs", "critical", ongoing: true))
        let monitor = makeMonitor()
        monitor.start()
        defer { monitor.stop() }
        await nextSleep()
        #expect(monitor.snapshot.fileSystems == nil)
        #expect(monitor.health == .critical)
        #expect(monitor.snapshot.ongoingIncidents.count == 1)

        server.override("/api/5/alert/incidents", with: incident("raid", "warning", ongoing: true))
        await tick()
        #expect(monitor.health == .warning)

        // Over, or about a value whose current level is known.
        server.override("/api/5/alert/incidents", with: incident("fs", "critical", ongoing: false))
        await tick()
        #expect(monitor.health == .ok)
        server.override("/api/5/alert/incidents", with: incident("cpu", "critical", ongoing: true))
        await tick()
        #expect(monitor.health == .ok)
    }

    @Test func unhealthyContainerIsAWarning() async {
        server.override(
            "/api/5/containers",
            with: .json(
                #"{"_key": "name", "data": [{"name": "db", "status": "unhealthy", "started_at": 1764633600}]}"#))
        let monitor = makeMonitor()
        monitor.start()
        defer { monitor.stop() }
        await nextSleep()
        #expect(monitor.snapshot.hasUnhealthyContainers)
        #expect(monitor.health == .warning)
    }

    /// With `[containers] all=True` Glances lists stopped containers as well.
    @Test func stoppedContainerWithAHealthCheckIsNoWarning() async {
        server.override(
            "/api/5/containers",
            with: .json(#"{"_key": "name", "data": [{"name": "db", "status": "unhealthy", "started_at": null}]}"#))
        let monitor = makeMonitor()
        monitor.start()
        defer { monitor.stop() }
        await nextSleep()
        #expect(monitor.snapshot.containers?.items.count == 1)
        #expect(!monitor.snapshot.hasUnhealthyContainers)
        #expect(monitor.health == .ok)
    }
}
