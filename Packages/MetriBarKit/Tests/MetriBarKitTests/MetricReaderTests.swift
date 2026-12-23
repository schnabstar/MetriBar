import Foundation
import Testing

@testable import MetriBarKit

/// `MetricReader` against the real fixtures.
struct MetricReaderTests {
    private func decode<Response: Decodable>(_ type: Response.Type, _ fixture: String) throws -> Response {
        try GlancesClient.decode(Response.self, from: Fixture.data(fixture))
    }

    private func snapshot() throws -> ServerSnapshot {
        var snapshot = ServerSnapshot()
        snapshot.cpu = try decode(Reading<CPU>.self, "cpu")
        snapshot.memory = try decode(Reading<Memory>.self, "mem")
        snapshot.swap = try decode(Reading<Swap>.self, "memswap")
        snapshot.load = try decode(Reading<Load>.self, "load")
        snapshot.sensors = try decode(ItemCollection<Sensor>.self, "sensors")
        snapshot.fileSystems = try decode(ItemCollection<FileSystem>.self, "fs")
        snapshot.network = try decode(ItemCollection<NetworkInterface>.self, "network")
        return snapshot
    }

    @Test func readsTheValuesOfTheWholeServer() throws {
        let snapshot = try snapshot()
        let cpu = try #require(MetricReader.read(RuleMetric(.cpu), from: snapshot).first)
        #expect(cpu.item == nil)
        #expect(cpu.value == snapshot.cpu?.value.total)
        #expect(MetricReader.read(RuleMetric(.memory), from: snapshot).first?.value == snapshot.memory?.value.percent)
        #expect(MetricReader.read(RuleMetric(.swap), from: snapshot).first?.value == snapshot.swap?.value.percent)
        #expect(MetricReader.read(RuleMetric(.load), from: snapshot).first?.value == snapshot.load?.value.min5)
        #expect((0...100).contains(try #require(MetricReader.read(RuleMetric(.memory), from: snapshot).first).value))
    }

    @Test func readsEveryFileSystemOrOne() throws {
        let snapshot = try snapshot()
        let all = MetricReader.read(RuleMetric(.disk), from: snapshot)
        #expect(all.count == snapshot.fileSystems?.items.count)
        #expect(all.first { $0.item == "/mnt/volume-01" }?.value == 17.9)
        #expect(all.first { $0.item == "/mnt/volume-02" }?.value == 7.4)

        let one = MetricReader.read(RuleMetric(.disk, item: "/mnt/volume-02"), from: snapshot)
        #expect(one == [MetricValue(item: "/mnt/volume-02", value: 7.4, name: "alias-02")])
        #expect(MetricReader.read(RuleMetric(.disk, item: "/nowhere"), from: snapshot).isEmpty)
    }

    @Test func readsTemperaturesOnly() throws {
        let snapshot = try snapshot()
        let all = MetricReader.read(RuleMetric(.temperature), from: snapshot)
        let labels = all.compactMap(\.item)
        #expect(labels.contains("Composite"))
        #expect(!labels.contains("pwmfan 0"))
        #expect(all.first { $0.item == "Composite" }?.value == 35)
        #expect(MetricReader.read(RuleMetric(.temperature, item: "Composite"), from: snapshot).count == 1)
    }

    @Test func addsUpTheInterfacesWithoutLoopbackInMegabytes() throws {
        var snapshot = try snapshot()
        snapshot.network = ItemCollection(items: [
            try interface("lo", recv: 5_000_000, sent: 5_000_000),
            try interface("eth0", recv: 2_000_000, sent: 500_000),
            try interface("wlan0", recv: 1_000_000, sent: 250_000),
            try interface("eth1", recv: 9_000_000, sent: 9_000_000, up: false),
        ])
        #expect(MetricReader.read(RuleMetric(.networkDown), from: snapshot) == [MetricValue(value: 3)])
        #expect(MetricReader.read(RuleMetric(.networkUp), from: snapshot) == [MetricValue(value: 0.75)])
    }

    /// Traffic of a container passes its veth, the bridge and the network card.
    @Test func countsTrafficOnlyOnceOnAServerWithContainers() throws {
        var snapshot = try snapshot()
        let virtual = ["docker0", "br-1a2b3c", "veth12ab", "bond0", "br0", "eth0.10", "wg0", "tailscale0", "virbr0"]
        snapshot.network = ItemCollection(
            items: try (["eth0"] + virtual).map { try interface($0, recv: 10_000_000, sent: 1_000_000) })
        #expect(MetricReader.read(RuleMetric(.networkDown), from: snapshot) == [MetricValue(value: 10)])
        #expect(MetricReader.read(RuleMetric(.networkUp), from: snapshot) == [MetricValue(value: 1)])
        #expect(snapshot.network?.mainInterface?.interfaceName == "eth0")

        // Only virtual ones, as on a router that Glances sees through a VPN.
        snapshot.network = ItemCollection(items: [try interface("wg0", recv: 2_000_000, sent: 0)])
        #expect(MetricReader.read(RuleMetric(.networkDown), from: snapshot) == [MetricValue(value: 2)])
    }

    @Test(arguments: [
        "eth0", "eno1", "enp3s0", "ens18", "wlan0", "wlp2s0", "en0", "wwan0", "ib0", "end0", "bridgeport",
    ])
    func recognizesPhysicalInterfaces(_ name: String) throws {
        #expect(!(try interface(name, recv: 0, sent: 0).isVirtual))
    }

    @Test func readsTheAliasFromTheConfiguration() throws {
        func decode<T: Decodable>(_ type: T.Type, _ json: String) throws -> T {
            try JSONDecoder().decode(type, from: Data(json.utf8))
        }
        let interface = try decode(NetworkInterface.self, #"{"interface_name":"enp3s0","alias":"LAN"}"#)
        #expect(interface.displayName == "LAN")
        #expect(try decode(NetworkInterface.self, #"{"interface_name":"enp3s0"}"#).displayName == "enp3s0")
        #expect(try decode(DiskIO.self, #"{"disk_name":"sda","alias":"Backup"}"#).displayName == "Backup")
        #expect(try decode(DiskIO.self, #"{"disk_name":"sda","alias":""}"#).displayName == "sda")

        // The mount point stays the identity: rules and levels refer to it.
        var snapshot = ServerSnapshot()
        snapshot.fileSystems = ItemCollection(
            items: [try decode(FileSystem.self, #"{"mnt_point":"/mnt/a","alias":"Media","percent":50}"#)],
            levels: ["/mnt/a": ["percent": LevelInfo(level: .warning, prominent: false)]])
        #expect(
            MetricReader.read(RuleMetric(.disk, item: "/mnt/a"), from: snapshot) == [
                MetricValue(item: "/mnt/a", value: 50, name: "Media")
            ])
        #expect(
            snapshot.conditions == [
                Condition(.fileSystem, item: "/mnt/a", level: .warning, value: 50, itemName: "Media")
            ])
    }

    @Test func realNetworkFixtureGivesAFiniteRate() throws {
        let value = try #require(MetricReader.read(RuleMetric(.networkDown), from: try snapshot()).first)
        #expect(value.value >= 0 && value.value.isFinite)
    }

    @Test func missingDataGivesNoValues() {
        let empty = ServerSnapshot()
        for kind in RuleMetric.Kind.allCases {
            #expect(MetricReader.read(RuleMetric(kind), from: empty).isEmpty, "\(kind)")
        }
    }

    @Test func nanIsNotAValue() throws {
        var snapshot = try snapshot()
        snapshot.cpu?.value.total = .nan
        #expect(MetricReader.read(RuleMetric(.cpu), from: snapshot).isEmpty)
    }

    private func interface(_ name: String, recv: Double, sent: Double, up: Bool = true) throws -> NetworkInterface {
        let json = #"{"interface_name":"\#(name)","bytes_recv":\#(recv),"bytes_sent":\#(sent),"is_up":\#(up)}"#
        return try JSONDecoder().decode(NetworkInterface.self, from: Data(json.utf8))
    }
}
