import Foundation

/// Everything MetriBar knows about one server. Each feed fills its own
/// fields; fields of feeds that were never active stay `nil`.
public struct ServerSnapshot: Sendable, Equatable {
    public var status: ServerStatus?
    public var system: SystemInfo?
    /// Plugins the server publishes (`/api/5/pluginslist`).
    public var plugins: Set<String> = []

    public var cpu: Reading<CPU>?
    public var memory: Reading<Memory>?
    public var load: Reading<Load>?
    public var uptime: Uptime?

    public var quickLook: Reading<QuickLook>?
    public var swap: Reading<Swap>?
    public var processCount: ProcessCount?

    public var containers: ItemCollection<ContainerInfo>?
    public var fileSystems: ItemCollection<FileSystem>?
    public var diskIO: ItemCollection<DiskIO>?
    public var raidArrays: ItemCollection<RAIDArray>?
    public var smartDevices: ItemCollection<SMARTDevice>?
    public var folders: ItemCollection<MonitoredFolder>?
    public var virtualMachines: ItemCollection<VirtualMachine>?
    public var ports: ItemCollection<PortCheck>?
    public var network: ItemCollection<NetworkInterface>?
    public var sensors: ItemCollection<Sensor>?
    public var gpus: ItemCollection<GPU>?
    public var processes: [ProcessEntry]?
    public var alerts: [AlertEvent]?
    public var incidents: AlertIncidents?
    public var history = HistorySet()

    /// When each feed was last fetched successfully.
    public var updated: [Feed: Date] = [:]

    public init() {}

    /// Highest threshold level of the values the menu bar watches: those
    /// fetched in the background, and for all other plugins, such as file
    /// systems or RAID arrays, the incidents Glances has open.
    public var worstLevel: Level {
        [
            cpu?.worstLevel, memory?.worstLevel, load?.worstLevel, containers?.worstLevel, hottestSensorLevel,
            otherIncidents.filter { $0.ongoing == true }.compactMap(\.level).max(),
        ]
        .compactMap { $0 }
        .max() ?? .unknown
    }

    /// The incidents that are not over yet, the most serious first.
    public var ongoingIncidents: [AlertIncident] {
        (incidents?.incidents ?? []).filter { $0.ongoing == true }
            .sorted { ($0.level ?? .unknown) > ($1.level ?? .unknown) }
    }

    /// Incidents of plugins whose current levels are not read directly.
    /// Glances closes an incident with a short delay, so for the others the
    /// level of the value itself is more recent.
    var otherIncidents: [AlertIncident] {
        let watched: Set = ["cpu", "mem", "load", "containers", "sensors"]
        return (incidents?.incidents ?? []).filter { $0.plugin.map { !watched.contains($0) } ?? false }
    }

    private var hottestSensorLevel: Level? {
        sensors?.hottestLevel
    }

    public var hasUnhealthyContainers: Bool {
        containers?.items.contains { $0.isUnhealthy } ?? false
    }

    /// Whether the server keeps a history. Only a server that says it does
    /// not (`/status` of Glances 5.0.0 and later) counts as without one.
    public var keepsHistory: Bool {
        status?.history != false
    }

    /// Whether `feed` has delivered its values. Single values can still be
    /// missing: those of plugins the server does not publish.
    public func hasLoaded(_ feed: Feed) -> Bool {
        updated[feed] != nil
    }

    /// Whether the server is known not to publish `plugin`. Unknown until
    /// the plugin list has been loaded.
    public func lacksPlugin(_ plugin: String) -> Bool {
        !plugins.isEmpty && !plugins.contains(plugin)
    }
}

public struct HistorySet: Sendable, Equatable {
    public var cpu: History?
    public var memory: History?
    public var load: History?
    public var network: History?
    public var fileSystems: History?
    public var diskIO: History?
    public var containers: History?
    public var gpus: History?

    public init() {}

    /// The time stamps of the first plugin that has a history, for the period
    /// the charts cover.
    public var timestamps: [Double]? {
        [cpu, memory, load, network].compactMap { $0?.timestamps }.first { !$0.isEmpty }
    }

    /// The longest period one of the plugins covers. Glances keeps a number
    /// of values, so plugins it reads less often reach further back.
    public var span: Duration {
        let spans = [cpu, memory, load, network, fileSystems, diskIO, containers, gpus].compactMap { $0?.span }
        return spans.max() ?? .zero
    }

    /// The interfaces to offer: without the loopback, and without virtual
    /// ones unless there is nothing else.
    public var networkInterfaces: [String] {
        let names = (network?.items(for: "bytes_recv") ?? []).filter { !NetworkInterface.isLoopback($0) }
        let physical = names.filter { !NetworkInterface.isVirtual($0) }
        return physical.isEmpty ? names : physical
    }

    /// CPU usage over time: Glances' `total`, which matches the CPU value of
    /// the menu bar, or `user` plus `system` from servers without it (the
    /// Glances 5 betas kept no history of the total).
    public var cpuTotal: [History.Point] {
        guard let cpu else { return [] }
        return cpu.series["total"] != nil ? cpu.points("total") : cpu.sum(["user", "system"])
    }
}

public enum ConnectionState: Sendable, Equatable {
    /// Not started, paused or disabled.
    case idle
    /// First request in progress.
    case connecting
    case connected
    /// The last attempt failed; polling continues with backoff.
    case failed(GlancesError)
    /// The server rejected the credentials. Polling stops until the
    /// credentials change or the user refreshes, so a wrong password cannot
    /// trigger the server's login rate limit.
    case needsCredentials
    /// Not a Glances 5 server. Polling stops.
    case unsupportedVersion(String)
}

/// Summary for the menu bar icon, ordered by severity.
public enum ServerHealth: Int, Sendable, Comparable {
    case unknown
    case ok
    case warning
    case critical
    case offline

    public static func < (lhs: ServerHealth, rhs: ServerHealth) -> Bool {
        lhs.rawValue < rhs.rawValue
    }
}
