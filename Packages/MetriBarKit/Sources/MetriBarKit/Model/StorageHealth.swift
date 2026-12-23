import Foundation

/// One item of `/api/5/raid`: a Linux software RAID array.
public struct RAIDArray: Decodable, Sendable, Equatable {
    @Lenient public var name: String?
    /// The RAID level, such as `raid1`; missing for an inactive array.
    @Lenient public var type: String?
    /// `active` or `inactive`.
    @Lenient public var status: String?
    /// Glances 5.0.0 sends both counts as text.
    @Lenient var used: LooseNumber?
    @Lenient var available: LooseNumber?
    /// One letter per disk, `U` for up and `_` for missing, such as `UU_`.
    @Lenient public var config: String?

    /// Disks that work.
    public var usedDisks: Int? { used?.integer }
    /// Disks the array should have.
    public var totalDisks: Int? { available?.integer }

    /// `false` while the array cannot be used.
    public var isActive: Bool {
        status?.lowercased() == "active"
    }

    /// Whether the array works without all of its disks.
    public var isDegraded: Bool {
        guard isActive, let usedDisks, let totalDisks else { return false }
        return usedDisks < totalDisks
    }
}

/// One item of `/api/5/smart`: a disk with its SMART values. Glances needs
/// root and pySMART for them and sends an empty list otherwise.
public struct SMARTDevice: Decodable, Sendable, Equatable {
    /// Path and model, such as `/dev/sda WDC WD80EFAX`.
    @Lenient public var name: String?
    @Lenient public var attributes: [SMARTAttribute]?

    /// Degrees Celsius.
    public var temperature: Double? {
        number(of: ["_temperature", "Temperature_Celsius", "Airflow_Temperature_Cel", "Temperature_Internal"])
    }

    public var powerOnHours: Double? {
        number(of: ["powerOnHours", "Power_On_Hours", "Power_On_Hours_and_Msec"])
    }

    /// Percent of the rated life of an NVMe disk; can exceed 100.
    public var percentageUsed: Double? {
        number(of: ["percentageUsed"])
    }

    /// Glances shows the values without judging them. This is the judgment
    /// of the disk itself (a value below its threshold), and a warning for
    /// the few counters that announce a failure.
    public var level: Level {
        guard let attributes, !attributes.isEmpty else { return .unknown }
        var level = attributes.map(\.level).max() ?? .ok
        if let spare = number(of: ["availableSpare"]), let limit = number(of: ["availableSpareThreshold"]),
            spare < limit
        {
            level = .critical
        }
        return level
    }

    private func number(of keys: [String]) -> Double? {
        for key in keys {
            if let value = attributes?.first(where: { $0.key == key })?.raw?.leadingNumber { return value }
        }
        return nil
    }
}

/// One SMART value. ATA disks have a normalized value with a threshold,
/// NVMe disks only the raw value.
public struct SMARTAttribute: Decodable, Sendable, Equatable {
    @Lenient public var name: String?
    @Lenient public var key: String?
    @Lenient var raw: LooseText?
    @Lenient var value: LooseText?
    @Lenient var worst: LooseText?
    @Lenient var threshold: LooseText?
    /// `-` or missing as long as the value never fell below its threshold.
    @Lenient var whenFailed: String?

    enum CodingKeys: String, CodingKey {
        case name, key, raw, value, worst, threshold
        case whenFailed = "when_failed"
    }

    public var rawText: String? { raw?.text }
    /// The normalized values of an ATA disk.
    public var valueText: String? { threshold == nil ? nil : value?.text }
    public var worstText: String? { worst?.text }
    public var thresholdText: String? { threshold?.text }

    /// Counters whose first count already announces trouble.
    private static let counters: Set = [
        "Reallocated_Sector_Ct", "Current_Pending_Sector", "Offline_Uncorrectable", "Reported_Uncorrect",
        "integrityErrors",
    ]

    public var level: Level {
        if let value = value?.leadingNumber, let threshold = threshold?.leadingNumber, threshold > 0,
            value <= threshold
        {
            return .critical
        }
        let number = raw?.leadingNumber ?? 0
        switch key {
        case "criticalWarning" where number > 0: return .critical
        case "percentageUsed" where number >= 100: return .warning
        case let key? where Self.counters.contains(key) && number > 0: return .warning
        default: break
        }
        if let whenFailed = whenFailed?.lowercased(), !["", "-", "never"].contains(whenFailed) {
            return whenFailed.contains("now") ? .critical : .warning
        }
        return .ok
    }
}

/// One item of `/api/5/folders`: a folder whose size Glances watches.
public struct MonitoredFolder: Decodable, Sendable, Equatable {
    @Lenient public var path: String?
    /// Bytes.
    @Lenient public var size: Double?
    /// Not 0 if the folder could not be read.
    @Lenient var errno: LooseNumber?
    /// Limits in megabytes, sent as text.
    @Lenient var careful: LooseNumber?
    @Lenient var warning: LooseNumber?
    @Lenient var critical: LooseNumber?

    public var isReadable: Bool {
        (errno?.value ?? 0) == 0
    }

    /// The highest limit set in `glances.conf`, in bytes.
    public var limit: Double? {
        // Glances compares with 1 MB = 1,000,000 bytes.
        (critical ?? warning ?? careful).map { $0.value * 1_000_000 }
    }
}
