import Foundation
import Testing

@testable import MetriBarKit

/// Runs against a real Glances 5 server when `METRIBAR_LIVE_URL` is set, for
/// example `METRIBAR_LIVE_URL=https://glances.example.com swift test`.
/// Optional: `METRIBAR_LIVE_USER` and `METRIBAR_LIVE_PASSWORD`.
@Suite(.enabled(if: LiveServer.url != nil, "Set METRIBAR_LIVE_URL to run"))
struct LiveServerTests {
    private let client = LiveServer.client()

    @Test func serverIsGlances5() async throws {
        let status = try await client.checkServer()
        #expect(status.version == "5")
    }

    @Test func everyEndpointDecodes() async throws {
        let plugins = Set(try await client.get(.pluginsList))
        _ = try await client.get(.system)
        _ = try await client.get(.cpu)
        _ = try await client.get(.perCPU)
        _ = try await client.get(.quickLook)
        _ = try await client.get(.memory)
        _ = try await client.get(.swap)
        _ = try await client.get(.load)
        _ = try await client.get(.uptime)
        _ = try await client.get(.fileSystems)
        _ = try await client.get(.diskIO)
        _ = try await client.get(.network)
        _ = try await client.get(.alerts)
        _ = try await client.get(.incidents)
        _ = try await client.get(.history("cpu", count: 10))
        // `[processlist] disable=True` turns off both process plugins.
        if plugins.contains("processcount") { _ = try await client.get(.processCount) }
        if plugins.contains("processlist") { _ = try await client.get(.topProcesses(10)) }
        if plugins.contains("containers") { _ = try await client.get(.containers) }
        if plugins.contains("sensors") { _ = try await client.get(.sensors) }
        if plugins.contains("gpu") { _ = try await client.get(.gpu) }
        if plugins.contains("raid") { _ = try await client.get(.raid) }
        if plugins.contains("smart") { _ = try await client.get(.smart) }
        if plugins.contains("folders") { _ = try await client.get(.folders) }
        if plugins.contains("vms") { _ = try await client.get(.virtualMachines) }
        if plugins.contains("ports") { _ = try await client.get(.ports) }
    }

    @MainActor
    @Test func monitorFetchesEveryFeed() async throws {
        let url = try #require(LiveServer.url)
        let monitor = ServerMonitor(config: ServerConfig(url: url), client: client)
        monitor.start()
        defer { monitor.stop() }
        let view = Task { await monitor.keepActive(Set(Feed.allCases)) }
        defer { view.cancel() }

        for _ in 0..<100 where monitor.snapshot.updated.count < Feed.allCases.count {
            try await Task.sleep(for: .milliseconds(100))
        }
        #expect(monitor.state == .connected)
        #expect(Set(monitor.snapshot.updated.keys) == Set(Feed.allCases))
        #expect(monitor.feedErrors.isEmpty, "\(monitor.feedErrors)")
        #expect(monitor.health != .unknown)
    }

    @Test func certificateCanBeInspected() async throws {
        let url = try #require(LiveServer.url)
        guard url.scheme == "https" else { return }
        let info = try await CertificateInspector.inspect(url)
        #expect(info.fingerprint.bytes.count == 32)
        #expect(info.subject != nil)
    }

    @Test func liveValuesAreFilled() async throws {
        let cpu = try await client.get(.cpu)
        #expect(cpu.value.total != nil)
        #expect(cpu.level("total") != .unknown)
        let memory = try await client.get(.memory)
        #expect(memory.value.percent != nil)
        let uptime = try await client.get(.uptime)
        #expect(uptime.value.duration != nil)
    }

    /// The fields the history charts draw. Glances decides per field whether
    /// it keeps a history (5.0.0 dropped the 5 minute load), so a change
    /// shows up here before a chart stays empty.
    @Test func historyHasTheChartedFields() async throws {
        let status = try await client.checkServer()
        try #require(status.history != false, "The server keeps no history")
        var cpu = try await client.get(.history("cpu", count: 5))
        for _ in 0..<30 where cpu.timestamps.isEmpty {
            try await Task.sleep(for: .seconds(1))
            cpu = try await client.get(.history("cpu", count: 5))
        }
        #expect(Set(cpu.series.keys).isSuperset(of: ["total", "user", "system"]), "\(cpu.series.keys)")
        let load = try await client.get(.history("load", count: 5))
        #expect(Set(load.series.keys).isSuperset(of: ["min1", "min15"]), "\(load.series.keys)")
        let memory = try await client.get(.history("mem", count: 5, field: "percent"))
        #expect(memory.series["percent"] != nil)
        let network = try await client.get(.history("network", count: 5))
        #expect(network.itemSeries["bytes_recv"] != nil)
        #expect(network.itemSeries["bytes_sent"] != nil)
        // The disks are read every 30 seconds.
        let plugins = Set(try await client.get(.pluginsList))
        if plugins.contains("diskio") {
            let disks = try await client.get(.history("diskio", count: 5))
            #expect(
                Set(disks.itemSeries.keys).isSuperset(of: ["read_bytes", "write_bytes"]), "\(disks.itemSeries.keys)")
        }
        if plugins.contains("fs") {
            #expect(try await client.get(.history("fs", count: 5, field: "percent")).itemSeries["percent"] != nil)
        }
    }
}

enum LiveServer {
    static var url: URL? {
        ProcessInfo.processInfo.environment["METRIBAR_LIVE_URL"].flatMap(URL.init(string:))
    }

    static func client() -> GlancesClient {
        let environment = ProcessInfo.processInfo.environment
        let credentials = environment["METRIBAR_LIVE_PASSWORD"].map {
            Credentials(username: environment["METRIBAR_LIVE_USER"] ?? "glances", password: $0)
        }
        return GlancesClient(baseURL: url ?? URL(string: "http://localhost:61208")!, credentials: credentials)
    }
}
