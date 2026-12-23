/// One item of `/api/5/sensors`.
public struct Sensor: Decodable, Sendable, Equatable {
    @Lenient public var label: String?
    /// Raw sensor type, for example `temperature_core` or `fan_speed`.
    @Lenient public var type: String?
    @Lenient public var unit: String?
    @Lenient public var value: Double?
    /// Hardware thresholds.
    @Lenient public var warning: Double?
    @Lenient public var critical: Double?
    /// Battery charge status.
    @Lenient public var status: String?

    public enum Kind: Sendable {
        case temperature
        case fan
        case battery
        case other
    }

    public var kind: Kind {
        switch type {
        case let type? where type.hasPrefix("temperature"): .temperature
        case "fan_speed": .fan
        case "battery": .battery
        default: .other
        }
    }

    /// Level of a temperature against its hardware thresholds, for sensors
    /// without a level from Glances; see `ItemCollection.level(of:)`. Other
    /// sensor kinds, and thresholds Glances reports as 0, do not raise a level.
    public var level: Level {
        guard kind == .temperature, let value else { return .unknown }
        if let critical, critical > 0, value >= critical { return .critical }
        if let warning, warning > 0, value >= warning { return .warning }
        return .ok
    }
}

extension ItemCollection where Item == Sensor {
    /// The level of a sensor. Glances decides: its `_levels` follow the
    /// limits in `glances.conf` and, without any, those of the hardware. The
    /// hardware limits are only compared here for a sensor without a level.
    public func level(of sensor: Sensor) -> Level {
        let reported = sensor.label.map { level("value", item: $0) } ?? .unknown
        return reported == .unknown ? sensor.level : reported
    }

    /// Highest level among the temperatures.
    public var hottestLevel: Level? {
        items.filter { $0.kind == .temperature }.map(level(of:)).max()
    }
}

/// One item of `/api/5/gpu`.
public struct GPU: Decodable, Sendable, Equatable {
    @Lenient public var gpuId: String?
    @Lenient public var name: String?
    /// Processor usage in percent.
    @Lenient public var proc: Double?
    /// Memory usage in percent.
    @Lenient public var mem: Double?
    /// Degrees Celsius.
    @Lenient public var temperature: Double?
    @Lenient public var fanSpeed: Double?

    enum CodingKeys: String, CodingKey {
        case gpuId = "gpu_id"
        case name, proc, mem, temperature
        case fanSpeed = "fan_speed"
    }
}
