import Foundation

/// One thing about a server that can be fine or a problem: the CPU load,
/// one file system, one temperature sensor. `ServerSnapshot.conditions`
/// lists them, `AlertEvaluator` decides which changes are worth a
/// notification.
public struct Condition: Sendable, Hashable {
    public enum Kind: String, Sendable, Hashable, CaseIterable, Codable {
        case cpu, memory, load
        case container
        case sensor
        case fileSystem
        /// An incident of a plugin that has no kind of its own, such as a
        /// degraded RAID array.
        case incident
        /// A rule of the user fired; see `ThresholdRule`.
        case rule
        /// The server cannot be read.
        case offline
    }

    /// What a `rule` condition is about, for the text of a notification.
    public struct RuleDetail: Sendable, Hashable {
        public var metric: RuleMetric
        public var comparison: ThresholdRule.Comparison
        public var limit: Double
        /// The mount point or sensor the value belongs to, if there are several.
        public var itemName: String?

        public init(
            metric: RuleMetric, comparison: ThresholdRule.Comparison, limit: Double, itemName: String? = nil
        ) {
            self.metric = metric
            self.comparison = comparison
            self.limit = limit
            self.itemName = itemName
        }
    }

    /// What an `incident` condition is about, for the text of a notification.
    public struct IncidentDetail: Sendable, Hashable {
        /// Name of the Glances plugin, such as `raid`.
        public var plugin: String
        /// The array, disk or folder; `nil` for plugins with a single set of values.
        public var key: String?
        public var field: String?

        public init(plugin: String, key: String? = nil, field: String? = nil) {
            self.plugin = plugin
            self.key = key
            self.field = field
        }
    }

    public var kind: Kind
    /// Container name, sensor label or mount point, or what identifies a
    /// rule or an incident; `nil` for the others.
    public var item: String?
    /// The name to show for `item` when it differs: an alias from `glances.conf`.
    public var itemName: String?
    public var level: Level
    /// Percent for CPU, memory and file systems, degrees for sensors, the
    /// five minute average for the load; `nil` if there is none.
    public var value: Double?
    /// Only for `rule` conditions.
    public var rule: RuleDetail?
    /// Only for `incident` conditions.
    public var incident: IncidentDetail?

    public init(
        _ kind: Kind, item: String? = nil, level: Level, value: Double? = nil, rule: RuleDetail? = nil,
        incident: IncidentDetail? = nil, itemName: String? = nil
    ) {
        self.kind = kind
        self.item = item
        self.itemName = itemName
        self.level = level
        self.value = value
        self.rule = rule
        self.incident = incident
    }
}

extension Condition.Kind {
    /// The feed that delivers the values of this kind; `nil` for `offline`,
    /// which comes from the connection, and for `rule`, which depends on the rule.
    public var feed: Feed? {
        switch self {
        case .cpu, .memory, .load: .core
        case .container: .containers
        case .sensor: .sensors
        case .fileSystem: .storage
        case .incident: .incidents
        case .rule, .offline: nil
        }
    }
}

/// Identifies a condition of one server over time.
public struct ConditionKey: Hashable, Sendable, Codable {
    public var serverID: UUID
    public var kind: Condition.Kind
    public var item: String?

    public init(serverID: UUID, kind: Condition.Kind, item: String?) {
        self.serverID = serverID
        self.kind = kind
        self.item = item
    }
}

extension ServerSnapshot {
    /// The values the notifications watch, with their current level.
    ///
    /// They are the sources of `worstLevel` and thus of the menu bar icon.
    /// Only file systems differ: the icon knows them from the incidents, the
    /// conditions from the storage feed, which has their usage and runs in the
    /// background while notifications are on.
    public var conditions: [Condition] {
        var result: [Condition] = []
        if let cpu {
            result.append(Condition(.cpu, level: cpu.worstLevel, value: cpu.value.total))
        }
        if let memory {
            result.append(Condition(.memory, level: memory.worstLevel, value: memory.value.percent))
        }
        if let load {
            result.append(Condition(.load, level: load.worstLevel, value: load.value.min5))
        }
        for container in containers?.items ?? [] {
            guard let name = container.name else { continue }
            let reported = containers?.levels[name]?.values.map(\.level).max() ?? .unknown
            result.append(
                Condition(.container, item: name, level: container.isUnhealthy ? max(reported, .warning) : reported))
        }
        for sensor in sensors?.items ?? [] where sensor.kind == .temperature {
            guard let label = sensor.label else { continue }
            let level = sensors?.level(of: sensor) ?? .unknown
            result.append(Condition(.sensor, item: label, level: level, value: sensor.value))
        }
        for fileSystem in fileSystems?.items ?? [] {
            guard let mount = fileSystem.mntPoint else { continue }
            let level = fileSystems?.levels[mount]?.values.map(\.level).max() ?? .unknown
            let name = fileSystem.displayName
            result.append(
                Condition(
                    .fileSystem, item: mount, level: level, value: fileSystem.percent,
                    itemName: name == mount ? nil : name))
        }
        return result + incidentConditions
    }

    /// One condition per value that has or had an incident: Glances lists an
    /// incident for a while after its end, so its end is seen as a recovery.
    private var incidentConditions: [Condition] {
        var levels: [Condition.IncidentDetail: Level] = [:]
        for incident in otherIncidents where incident.plugin != "fs" {
            let detail = Condition.IncidentDetail(
                plugin: incident.plugin ?? "", key: incident.key, field: incident.field)
            let level = incident.ongoing == true ? incident.level ?? .unknown : .ok
            levels[detail] = max(levels[detail] ?? .unknown, level)
        }
        return levels.map { detail, level in
            Condition(
                .incident, item: [detail.plugin, detail.key, detail.field].map { $0 ?? "" }.joined(separator: "/"),
                level: level, incident: detail)
        }
        .sorted { ($0.item ?? "") < ($1.item ?? "") }
    }
}
