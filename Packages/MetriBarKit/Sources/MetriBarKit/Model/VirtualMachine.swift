/// One item of `/api/5/vms`: a virtual machine of libvirt (virsh) or
/// Multipass. The plugin is off unless `glances.conf` turns it on.
public struct VirtualMachine: Decodable, Sendable, Equatable {
    @Lenient public var name: String?
    @Lenient public var id: String?
    /// The guest's system, from Multipass only.
    @Lenient public var release: String?
    /// The state in the words of the engine, such as `running` or `shut off`.
    @Lenient public var status: String?
    @Lenient var cpuCount: LooseNumber?
    /// Percent of one core.
    @Lenient public var cpuTime: Double?
    /// Bytes.
    @Lenient public var memoryUsage: Double?
    @Lenient public var memoryTotal: Double?
    @Lenient public var memoryPercent: Double?
    /// Load averages, from Multipass only.
    @Lenient public var load1: Double?
    @Lenient public var load5: Double?
    @Lenient public var load15: Double?
    @Lenient public var ipv4: String?
    @Lenient public var engine: String?
    @Lenient public var engineVersion: String?

    enum CodingKeys: String, CodingKey {
        case name, id, release, status, ipv4, engine
        case cpuCount = "cpu_count"
        case cpuTime = "cpu_time"
        case memoryUsage = "memory_usage"
        case memoryTotal = "memory_total"
        case memoryPercent = "memory_percent"
        case load1 = "load_1min"
        case load5 = "load_5min"
        case load15 = "load_15min"
        case engineVersion = "engine_version"
    }

    public var cores: Int? { cpuCount?.integer }

    public var isRunning: Bool {
        status?.lowercased() == "running"
    }
}
