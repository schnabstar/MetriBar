import Foundation
import Testing

@testable import MetriBarKit

/// Decodes the fixtures captured from a real Glances 5 server. The checks are
/// structural so that re-capturing the fixtures does not break them.
struct ModelDecodingTests {
    private func decode<Response>(_ endpoint: Endpoint<Response>, fixture: String) throws -> Response {
        try GlancesClient.decode(Response.self, from: Fixture.data(fixture))
    }

    private let percent = 0.0...100.0

    @Test func status() throws {
        let status = try decode(.status, fixture: "status")
        #expect(status.version == "5")
        #expect(status.glancesVersion?.hasPrefix("5.") == true)
        #expect(status.history == true)
    }

    @Test func pluginsList() throws {
        let plugins = try decode(.pluginsList, fixture: "pluginslist")
        #expect(plugins.contains("cpu"))
        #expect(plugins.contains("containers"))
    }

    @Test func system() throws {
        let system = try decode(.system, fixture: "system").value
        #expect(system.hostname == "glances-host")
        #expect(system.osName != nil)
        #expect(system.hrName != nil)
    }

    @Test func cpu() throws {
        let reading = try decode(.cpu, fixture: "cpu")
        #expect(reading.value.total.map(percent.contains) == true)
        #expect(reading.value.cpucore ?? 0 > 0)
        #expect(reading.level("total") != .unknown)
    }

    @Test func perCPU() throws {
        let cores = try decode(.perCPU, fixture: "percpu")
        #expect(!cores.items.isEmpty)
        #expect(cores.items.allSatisfy { $0.cpuNumber != nil && $0.total != nil })
    }

    @Test func quickLook() throws {
        let quickLook = try decode(.quickLook, fixture: "quicklook").value
        #expect(quickLook.cpu.map(percent.contains) == true)
        #expect(quickLook.percpu?.isEmpty == false)
        #expect(quickLook.percpu?.allSatisfy { $0.level != nil } == true)
    }

    @Test func memoryAndSwap() throws {
        let memory = try decode(.memory, fixture: "mem").value
        #expect(memory.percent.map(percent.contains) == true)
        #expect(memory.total ?? 0 > memory.used ?? .infinity)
        let swap = try decode(.swap, fixture: "memswap").value
        #expect(swap.total != nil)
    }

    @Test func loadAndUptime() throws {
        let load = try decode(.load, fixture: "load").value
        #expect(load.min1 != nil && load.min5 != nil && load.min15 != nil)
        #expect(load.cpucore ?? 0 > 0)
        let uptime = try decode(.uptime, fixture: "uptime").value
        #expect(uptime.duration ?? .zero > .zero)
    }

    @Test func processCount() throws {
        let count = try decode(.processCount, fixture: "processcount").value
        #expect(count.total ?? 0 > 0)
    }

    @Test func containers() throws {
        let containers = try decode(.containers, fixture: "containers")
        #expect(containers.key == "name")
        #expect(!containers.items.isEmpty)
        for container in containers.items {
            #expect(container.name != nil)
            #expect(container.imageName != nil)
            #expect(container.status != nil)
        }
        // On the capture server every container is up, most with a health check.
        #expect(containers.items.allSatisfy { $0.isRunning })
        #expect(containers.items.contains { $0.status == "healthy" })
        #expect(containers.items.contains { $0.startDate != nil })
    }

    @Test func containerMemoryLeavesTheFileCacheOut() throws {
        func container(_ json: String) throws -> ContainerInfo {
            try JSONDecoder().decode(ContainerInfo.self, from: Data(json.utf8))
        }
        let cached = try container(#"{"name":"a","memory_usage":900,"memory_usage_no_cache":300}"#)
        #expect(cached.memoryInUse == 300)
        #expect(try container(#"{"name":"a","memory_usage":900}"#).memoryInUse == 900)
        #expect(try container(#"{"name":"a","memory_usage":900,"memory_usage_no_cache":null}"#).memoryInUse == 900)
    }

    @Test func stoppedContainersKeepOnlyTheirOldHealth() throws {
        func container(_ json: String) throws -> ContainerInfo {
            try JSONDecoder().decode(ContainerInfo.self, from: Data(json.utf8))
        }
        for health in ["healthy", "unhealthy", "starting"] {
            let running = try container(#"{"name":"a","status":"\#(health)","started_at":1764633600}"#)
            #expect(running.isRunning)
            #expect(running.isUnhealthy == (health == "unhealthy"))
            #expect(running.currentStatus == health)
            let stopped = try container(#"{"name":"a","status":"\#(health)","started_at":null}"#)
            #expect(!stopped.isRunning)
            #expect(!stopped.isUnhealthy)
            #expect(stopped.currentStatus == nil)
        }
        // Without a health check the status says it all; LXD writes it with a
        // capital letter and may leave the start time out.
        #expect(try container(#"{"name":"a","status":"Running"}"#).isRunning)
        let exited = try container(#"{"name":"a","status":"exited"}"#)
        #expect(!exited.isRunning)
        #expect(exited.currentStatus == "exited")
    }

    @Test func storage() throws {
        let fileSystems = try decode(.fileSystems, fixture: "fs")
        #expect(fileSystems.key == "mnt_point")
        #expect(fileSystems.items.allSatisfy { $0.mntPoint != nil && $0.percent.map(percent.contains) == true })
        let disks = try decode(.diskIO, fixture: "diskio")
        #expect(disks.items.allSatisfy { $0.diskName != nil && $0.readBytes != nil })
    }

    @Test func network() throws {
        let interfaces = try decode(.network, fixture: "network")
        #expect(interfaces.key == "interface_name")
        #expect(interfaces.items.contains { $0.isUp == true && $0.bytesRecv != nil })
    }

    @Test func sensors() throws {
        let sensors = try decode(.sensors, fixture: "sensors")
        #expect(!sensors.items.isEmpty)
        #expect(sensors.items.contains { $0.kind == .temperature })
        #expect(sensors.items.allSatisfy { $0.value != nil && $0.unit != nil })
    }

    @Test func temperatureLevelFollowsHardwareThresholds() throws {
        func sensor(_ json: String) throws -> Sensor {
            try JSONDecoder().decode(Sensor.self, from: Data(json.utf8))
        }
        let base = #""type":"temperature_core","unit":"C""#
        #expect(try sensor("{\(base),\"value\":50,\"warning\":80,\"critical\":95}").level == .ok)
        #expect(try sensor("{\(base),\"value\":85,\"warning\":80,\"critical\":95}").level == .warning)
        #expect(try sensor("{\(base),\"value\":96,\"warning\":80,\"critical\":95}").level == .critical)
        #expect(try sensor("{\(base),\"value\":96,\"warning\":0,\"critical\":0}").level == .ok)
        #expect(try sensor(#"{"type":"fan_speed","value":9000,"warning":10,"critical":20}"#).level == .unknown)
    }

    @Test func temperatureWithoutThresholdsFollowsReportedLevel() throws {
        let sensors = try GlancesClient.decode(
            ItemCollection<Sensor>.self,
            from: Data(
                """
                {"_key": "label",
                 "_levels": {
                   "cpu_thermal 0": {"value": {"level": "warning"}},
                   "pwmfan 0": {"value": {"level": "critical"}}},
                 "data": [
                   {"label": "cpu_thermal 0", "type": "temperature_core", "unit": "C",
                    "value": 52, "warning": null, "critical": null},
                   {"label": "pwmfan 0", "type": "fan_speed", "unit": "R", "value": 1123}]}
                """.utf8))
        #expect(sensors.items[0].level == .ok)
        #expect(sensors.hottestLevel == .warning)

        var snapshot = ServerSnapshot()
        snapshot.sensors = sensors
        #expect(snapshot.worstLevel == .warning)
    }

    @Test func processes() throws {
        let processes = try decode(.topProcesses(25), fixture: "processlist-top")
        #expect(!processes.isEmpty)
        #expect(processes.allSatisfy { $0.pid != nil && $0.name != nil })
        #expect(processes.contains { $0.memoryInfo?.rss != nil })
    }

    @Test func alertsAndIncidents() throws {
        let alerts = try decode(.alerts, fixture: "alert")
        #expect(alerts.isEmpty)  // nothing was alerting during the capture
        let incidents = try decode(.incidents, fixture: "alert-incidents")
        #expect(incidents.incidents != nil)
        #expect(incidents.isInitializing != nil)
    }

    @Test func alertEvent() throws {
        // A real event of Glances 5.0.0 (host and process names replaced).
        let json = #"""
            [{"ts": "2026-12-09T10:51:51.931367+00:00", "plugin": "mem", "key": null, "field": "percent",
              "level": "warning", "previous_level": "ok", "value": 59.2, "prominent": true, "is_initial": true,
              "hostname": "glances-host", "top": ["process-01", "process-02"], "top_sort": "memory_percent"},
             {"ts": "2026-12-09T10:51:51.932239+00:00", "plugin": "fs", "key": "/mnt/data", "field": "percent",
              "level": "critical", "previous_level": "warning", "value": 91.2, "prominent": false,
              "is_initial": false, "hostname": "glances-host"}]
            """#
        let events = try GlancesClient.decode([AlertEvent].self, from: Data(json.utf8))
        #expect(events.count == 2)
        #expect(events[0].level == .warning)
        #expect(events[0].previousLevel == .ok)
        #expect(events[0].key == nil)
        #expect(events[0].isInitial == true)
        let date = try #require(events[0].date)
        #expect(abs(date.timeIntervalSince1970 - 1_796_813_511.931_367) < 0.001)
        #expect(events[1].key == "/mnt/data")
        #expect(events[1].level == .critical)
    }

    @Test func incidentsCarryTheCurrentAndThePeakLevel() throws {
        // Glances 5.0.0: `level` is the current level of an ongoing incident.
        let json = #"""
            {"is_initializing": false, "incidents": [
              {"plugin": "load", "key": null, "field": "min15", "level": "warning", "peak_level": "critical",
               "begin": "2026-12-09T10:51:51.932262+00:00", "end": null, "ongoing": true, "partial": false,
               "prominent": true, "top": ["process-01"], "top_sort": "cpu_percent", "duration": "8s"},
              {"plugin": "mem", "key": null, "field": "percent", "level": "critical", "peak_level": "critical",
               "begin": "2026-12-09T09:00:00+00:00", "end": "2026-12-09T09:05:00+00:00", "ongoing": false,
               "partial": false, "prominent": true, "top": [], "top_sort": null, "duration": "5m"}]}
            """#
        let incidents = try #require(try GlancesClient.decode(AlertIncidents.self, from: Data(json.utf8)).incidents)
        #expect(incidents.count == 2)
        #expect(incidents[0].level == .warning)
        #expect(incidents[0].peakLevel == .critical)
        #expect(incidents[0].higherPeak == .critical)
        #expect(incidents[0].top == ["process-01"])
        #expect(incidents[1].peakLevel == .critical)
        #expect(incidents[1].higherPeak == nil)
        #expect(incidents[1].endDate != nil)
    }

    @Test func incidentsOfTheBetasHaveNoPeak() throws {
        let json = #"{"incidents": [{"plugin": "cpu", "field": "total", "level": "critical", "ongoing": true}]}"#
        let incidents = try GlancesClient.decode(AlertIncidents.self, from: Data(json.utf8))
        let incident = try #require(incidents.incidents?.first)
        #expect(incident.peakLevel == nil)
        #expect(incident.higherPeak == nil)
    }

    @Test func historyFlagOfTheStatus() throws {
        func snapshot(_ json: String) throws -> ServerSnapshot {
            var snapshot = ServerSnapshot()
            snapshot.status = try GlancesClient.decode(ServerStatus.self, from: Data(json.utf8))
            return snapshot
        }
        #expect(try snapshot(#"{"version": "5", "history": true}"#).keepsHistory)
        #expect(try !snapshot(#"{"version": "5", "history": false}"#).keepsHistory)
        // The betas did not say; their history was on by default.
        #expect(try snapshot(#"{"version": "5", "glances_version": "5.0.0b1"}"#).keepsHistory)
        #expect(ServerSnapshot().keepsHistory)
    }

    @Test func history() throws {
        let cpu = try decode(.history("cpu", count: 30), fixture: "cpu-history")
        #expect(cpu.timestamps.count == 30)
        #expect(cpu.points("user").count == 30)
        #expect(cpu.points("total").count == 30)
        #expect(cpu.points("missing").isEmpty)
        let memory = try decode(.history("mem", count: 30, field: "percent"), fixture: "mem-history")
        #expect(Set(memory.series.keys) == ["percent"])
        // Glances 5.0.0 keeps no history of the 5 minute load.
        let load = try decode(.history("load", count: 30), fixture: "load-history")
        #expect(Set(load.series.keys) == ["min1", "min15"])
        // Collection plugins nest the values per item.
        let network = try decode(.history("network", count: 30), fixture: "network-history")
        #expect(network.series.isEmpty)
        #expect(network.items(for: "bytes_recv").contains("eth0"))
        #expect(network.points("bytes_recv", item: "eth0").count == 30)
        #expect(network.points("bytes_recv").isEmpty)
    }

    @Test func historyAcceptsBothSeriesShapes() throws {
        let json = #"{"timestamps": [1, 2], "series": {"user": [1.5, null], "bytes_recv": {"eth0": [10, 20]}}}"#
        let history = try GlancesClient.decode(History.self, from: Data(json.utf8))
        #expect(history.points("user").map(\.value) == [1.5])
        #expect(history.points("bytes_recv", item: "eth0").map(\.value) == [10, 20])
    }

    @Test func sumAddsFieldsPointByPoint() {
        let history = History(timestamps: [1, 2, 3], series: ["user": [1, 2, nil], "system": [10, 20, 30]])
        #expect(history.sum(["user", "system"]).map(\.value) == [11, 22])
        let dates = [Date(timeIntervalSince1970: 1), Date(timeIntervalSince1970: 2)]
        #expect(history.sum(["user", "system"]).map(\.date) == dates)
        #expect(history.sum(["user", "missing"]).isEmpty)
        #expect(history.sum([]).isEmpty)
    }

    @Test func cpuTotalPrefersTheTotalOfGlances() throws {
        var set = HistorySet()
        #expect(set.cpuTotal.isEmpty)
        set.cpu = History(timestamps: [1, 2], series: ["total": [30, 40], "user": [10, 10], "system": [5, 5]])
        #expect(set.cpuTotal.map(\.value) == [30, 40])
        // The betas kept only user and system.
        set.cpu = History(timestamps: [1, 2], series: ["user": [10, 10], "system": [5, 6]])
        #expect(set.cpuTotal.map(\.value) == [15, 16])
        set.cpu = try decode(.history("cpu", count: 30), fixture: "cpu-history")
        #expect(set.cpuTotal == set.cpu?.points("total"))
    }

    @Test func historySkipsGaps() {
        let history = History(timestamps: [1, 2, 3], series: ["v": [1, nil, 3, 4]])
        #expect(history.points("v").map(\.value) == [1, 3])
    }

    @Test func limits() throws {
        let limits = try decode(.limits("cpu"), fixture: "cpu-limits")
        let total = try #require(limits["total"])
        #expect(total.careful ?? 0 < total.warning ?? 0)
        #expect(total.warning ?? 0 < total.critical ?? 0)
    }
}
