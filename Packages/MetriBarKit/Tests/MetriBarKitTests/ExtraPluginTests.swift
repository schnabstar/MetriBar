import Foundation
import Testing

@testable import MetriBarKit

/// Plugins only some servers have: RAID, SMART, folders, virtual machines and
/// port checks. The payloads were produced by the plugins of Glances 5.0.0,
/// those that need hardware with simulated input.
struct ExtraPluginTests {
    private func decode<Item: Decodable & Sendable>(_ item: Item.Type, _ json: String) throws -> ItemCollection<Item> {
        try GlancesClient.decode(ItemCollection<Item>.self, from: Data(json.utf8))
    }

    @Test func raidArraysSendTheirDiskCountsAsText() throws {
        let arrays = try decode(
            RAIDArray.self,
            """
            {"_key": "name", "_levels": {"md1": {"status": {"level": "warning", "prominent": false}}}, "data": [
              {"name": "md0", "type": "raid1", "status": "active", "used": "2", "available": "2", "config": "UU",
               "components": {"sda1": "0", "sdb1": "1"}},
              {"name": "md1", "type": "raid5", "status": "active", "used": "2", "available": "3", "config": "UU_",
               "components": {"sdc1": "0", "sdd1": "1", "sde1": "3"}},
              {"name": "md2", "type": null, "status": "inactive", "used": null, "available": null, "config": null,
               "components": {"sdf1": "0"}}]}
            """)
        #expect(arrays.items.map(\.usedDisks) == [2, 2, nil])
        #expect(arrays.items.map(\.totalDisks) == [2, 3, nil])
        #expect(arrays.items.map(\.isDegraded) == [false, true, false])
        #expect(arrays.items.map(\.isActive) == [true, true, false])
        #expect(arrays.level("status", item: "md1") == .warning)
    }

    private func disk(_ attributes: String) throws -> SMARTDevice {
        try JSONDecoder().decode(
            SMARTDevice.self, from: Data(#"{"name": "/dev/sda Example", "attributes": [\#(attributes)]}"#.utf8))
    }

    private func attribute(
        _ key: String, raw: String, value: String = "100", threshold: String = "000", failed: String = "-"
    ) -> String {
        #"{"name": "\#(key)", "key": "\#(key)", "raw": "\#(raw)", "value": "\#(value)", "worst": "\#(value)", "#
            + #""threshold": "\#(threshold)", "when_failed": "\#(failed)"}"#
    }

    @Test func readsTheSMARTValuesOfAnATADisk() throws {
        let device = try disk(
            [
                attribute("Power_On_Hours", raw: "31245", value: "096"),
                attribute("Temperature_Celsius", raw: "36 (Min/Max 20/45)", value: "166"),
                attribute("Reallocated_Sector_Ct", raw: "0", threshold: "005"),
            ].joined(separator: ","))
        #expect(device.powerOnHours == 31245)
        #expect(device.temperature == 36)
        #expect(device.percentageUsed == nil)
        #expect(device.level == .ok)
        #expect(device.attributes?.last?.thresholdText == "005")
        #expect(device.attributes?.last?.valueText == "100")
    }

    @Test func readsTheSMARTValuesOfAnNVMeDisk() throws {
        func nvme(_ key: String, _ value: Double) -> String {
            #"{"name": "\#(key)", "key": "\#(key)", "raw": \#(value), "value": \#(value), "worst": null, "#
                + #""threshold": null, "when_failed": null}"#
        }
        let healthy = [
            nvme("criticalWarning", 0), nvme("_temperature", 41), nvme("availableSpare", 100),
            nvme("availableSpareThreshold", 10), nvme("percentageUsed", 3), nvme("powerOnHours", 12873),
            #"{"name": "Errors", "key": "errors", "raw": null, "value": null}"#,
        ]
        let device = try disk(healthy.joined(separator: ","))
        #expect(device.temperature == 41)
        #expect(device.powerOnHours == 12873)
        #expect(device.percentageUsed == 3)
        #expect(device.level == .ok)
        // The normalized value belongs to ATA disks.
        #expect(device.attributes?.first?.valueText == nil)

        #expect(try disk((healthy + [nvme("integrityErrors", 2)]).joined(separator: ",")).level == .warning)
        #expect(try disk(nvme("criticalWarning", 4)).level == .critical)
        #expect(try disk(nvme("percentageUsed", 104)).level == .warning)
        #expect(
            try disk([nvme("availableSpare", 5), nvme("availableSpareThreshold", 10)].joined(separator: ",")).level
                == .critical)
    }

    @Test func judgesTheSMARTValuesOfAnATADisk() throws {
        #expect(try disk(attribute("Reallocated_Sector_Ct", raw: "8", threshold: "005")).level == .warning)
        #expect(try disk(attribute("Raw_Read_Error_Rate", raw: "8", threshold: "016")).level == .ok)
        #expect(
            try disk(attribute("Spin_Up_Time", raw: "1", value: "020", threshold: "021", failed: "FAILING_NOW")).level
                == .critical)
        #expect(try disk(attribute("Airflow", raw: "1", threshold: "045", failed: "In_the_past")).level == .warning)
        #expect(try disk("").level == .unknown)
    }

    /// Glances sends the limits from `glances.conf` as text.
    @Test func foldersKnowTheirLimitAndWhetherTheyCanBeRead() throws {
        let folders = try decode(
            MonitoredFolder.self,
            """
            {"_key": "path", "_levels": {"/a": {"size": {"level": "warning", "prominent": false}}}, "data": [
              {"path": "/a", "size": 3000000, "errno": 0, "refresh": 30, "careful": "1", "warning": "2",
               "critical": "1000"},
              {"path": "/b", "size": 0, "errno": 2, "refresh": 30, "careful": null, "warning": null,
               "critical": null}]}
            """)
        #expect(folders.items[0].size == 3_000_000)
        #expect(folders.items[0].limit == 1_000_000_000)
        #expect(folders.items[0].isReadable)
        #expect(folders.items[1].limit == nil)
        #expect(!folders.items[1].isReadable)
        #expect(folders.level("size", item: "/a") == .warning)
    }

    @Test func virtualMachinesCanBeOff() throws {
        let machines = try decode(
            VirtualMachine.self,
            """
            {"_levels": {}, "max_name_size": 20, "data": [
              {"name": "vm-01", "id": "4", "release": "", "status": "running", "cpu_count": 2, "cpu_time": 11.4,
               "memory_usage": 3221225472, "memory_total": 4294967296, "memory_percent": 75.0, "load_1min": null,
               "ipv4": null, "engine": "virsh", "engine_version": "QEMU 8.2.2"},
              {"name": "vm-02", "id": "-", "status": "shut off", "cpu_count": null, "cpu_time": null}]}
            """)
        #expect(machines.items.map(\.isRunning) == [true, false])
        #expect(machines.items[0].cores == 2)
        #expect(machines.items[0].memoryPercent == 75)
        #expect(machines.items[1].memoryUsage == nil)
    }

    @Test func portChecksTellTheirOutcomesApart() throws {
        let checks = try decode(
            PortCheck.self,
            """
            {"_key": "indice", "_levels": {"port_2": {"status": {"level": "critical", "prominent": false}}}, "data": [
              {"indice": "port_1", "host": "127.0.0.1", "port": 61501, "description": "Open", "status": 0.000171},
              {"indice": "port_2", "host": "127.0.0.1", "port": 61999, "description": "", "status": false},
              {"indice": "port_0", "host": "192.0.2.1", "port": 0, "description": "Gateway", "status": null},
              {"indice": "port_3", "host": "fe80::1", "port": 22, "status": 0},
              {"indice": "web_1", "url": "https://example.com", "description": "Web", "status": 404,
               "elapsed": 0.25},
              {"indice": "web_2", "url": "https://example.org", "description": "Down", "status": "Error"}]}
            """)
        #expect(
            checks.items.map(\.outcome) == [
                .answered(0.000171), .noAnswer, .pending, .noAnswer, .http(status: 404, seconds: 0.25), .noAnswer,
            ])
        #expect(
            checks.items.map(\.address) == [
                "127.0.0.1:61501", "127.0.0.1:61999", "192.0.2.1", "[fe80::1]:22", "https://example.com",
                "https://example.org",
            ])
        #expect(checks.items[0].displayName == "Open")
        #expect(checks.items[1].displayName == "127.0.0.1:61999")
        #expect(checks.level("status", item: "port_2") == .critical)
    }
}

struct HistoryRangeTests {
    private let history = History(
        timestamps: [0, 1000, 2000, 3000], series: ["total": [1, 2, nil, 4]],
        itemSeries: ["cpu_percent": ["a": [1, 1, 1, 1], "b": [nil, 9, nil, 1], "c": [nil, nil, nil, nil]]])

    @Test func keepsOnlyTheLastPart() {
        let recent = history.last(.seconds(1500))
        #expect(recent.timestamps == [2000, 3000])
        #expect(recent.series["total"] == [nil, 4])
        #expect(recent.itemSeries["cpu_percent"]?["b"] == [nil, 1])
        #expect(history.last(nil) == history)
        #expect(history.last(.seconds(9000)) == history)
        #expect(History(timestamps: []).last(.seconds(10)).timestamps.isEmpty)
    }

    @Test func offersOnlyRangesShorterThanTheHistory() {
        #expect(history.span == .seconds(3000))
        #expect(HistoryRange.available(for: history.span) == [.minutes15, .all])
        #expect(HistoryRange.available(for: .seconds(10 * 3600)) == [.minutes15, .hour, .hours6, .all])
        #expect(HistoryRange.available(for: .zero) == [.all])
    }

    @Test func startsWithTheBusiestItem() {
        #expect(history.busiestItem(for: "cpu_percent") == "b")
        #expect(history.busiestItem(for: "mem") == nil)
    }

    @Test func offersPhysicalInterfacesOnly() {
        func set(_ names: [String]) -> HistorySet {
            var set = HistorySet()
            set.network = History(
                timestamps: [1],
                itemSeries: ["bytes_recv": Dictionary(uniqueKeysWithValues: names.map { ($0, [1]) })])
            return set
        }
        #expect(set(["lo", "eth0", "veth12", "docker0", "wlan0"]).networkInterfaces == ["eth0", "wlan0"])
        #expect(set(["lo", "wg0"]).networkInterfaces == ["wg0"])
    }
}
