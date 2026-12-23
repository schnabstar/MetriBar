/// One item of `/api/5/network`.
public struct NetworkInterface: Decodable, Sendable, Equatable {
    @Lenient public var interfaceName: String?
    /// Name from the `alias` setting of `glances.conf`.
    @Lenient public var alias: String?
    /// Bytes per second.
    @Lenient public var bytesRecv: Double?
    @Lenient public var bytesSent: Double?
    /// Bytes since the interface came up.
    @Lenient public var bytesRecvCumul: Double?
    @Lenient public var bytesSentCumul: Double?
    /// Link capacity per direction in bytes per second, 0 when unknown.
    @Lenient public var linkSpeed: Double?
    @Lenient public var isUp: Bool?
    @Lenient public var hidden: Bool?
    @Lenient public var errorsIn: Double?
    @Lenient public var errorsOut: Double?
    @Lenient public var droppedIn: Double?
    @Lenient public var droppedOut: Double?

    enum CodingKeys: String, CodingKey {
        case interfaceName = "interface_name"
        case alias
        case bytesRecv = "bytes_recv"
        case bytesSent = "bytes_sent"
        case bytesRecvCumul = "bytes_recv_cumul"
        case bytesSentCumul = "bytes_sent_cumul"
        case linkSpeed = "bytes_speed_rate_per_sec"
        case isUp = "is_up"
        case hidden
        case errorsIn = "errors_in"
        case errorsOut = "errors_out"
        case droppedIn = "dropped_in"
        case droppedOut = "dropped_out"
    }
}

extension NetworkInterface {
    /// The name to show: the alias from `glances.conf`, if there is one.
    public var displayName: String? {
        alias.nonEmpty ?? interfaceName
    }

    public var isLoopback: Bool {
        interfaceName.map(Self.isLoopback) ?? false
    }

    static func isLoopback(_ name: String) -> Bool {
        name == "lo" || name.hasPrefix("lo0")
    }

    /// Whether the interface carries traffic that a physical interface
    /// carries as well: bridges, bonds, VLANs, tunnels and the interfaces of
    /// containers and virtual machines. Told by its name, the only hint
    /// Glances gives.
    public var isVirtual: Bool {
        interfaceName.map(Self.isVirtual) ?? false
    }

    static func isVirtual(_ name: String) -> Bool {
        let name = name.lowercased()
        // VLANs (eth0.10) and the container side of a pair (veth1a2b@if7).
        if name.contains(".") || name.contains("@") { return true }
        return virtualPrefixes.contains { name.hasPrefix($0) }
            || name.wholeMatch(of: /(br|bond|team|vlan|wg|tun|tap|ppp|zt|bridge|dummy|gif|stf)\d+/) != nil
    }

    private static let virtualPrefixes = [
        "veth", "docker", "br-", "virbr", "vnet", "podman", "cni", "flannel", "cali", "kube", "vxlan", "lxcbr",
        "lxdbr", "incusbr", "vmbr", "fwbr", "fwpr", "fwln", "ifb", "tailscale", "utun", "awdl", "llw", "ovs-",
    ]
}

extension ItemCollection where Item == NetworkInterface {
    /// The interfaces whose sum is the traffic of the server: up, visible, not
    /// the loopback, and without virtual interfaces, whose traffic would count
    /// twice. If there are only virtual ones, those.
    public var trafficInterfaces: [NetworkInterface] {
        let active = items.filter { $0.isUp != false && $0.hidden != true && !$0.isLoopback }
        let physical = active.filter { !$0.isVirtual }
        return physical.isEmpty ? active : physical
    }

    /// The one with the most traffic since it came up.
    public var mainInterface: NetworkInterface? {
        trafficInterfaces.max {
            ($0.bytesRecvCumul ?? 0) + ($0.bytesSentCumul ?? 0) < ($1.bytesRecvCumul ?? 0) + ($1.bytesSentCumul ?? 0)
        }
    }
}
