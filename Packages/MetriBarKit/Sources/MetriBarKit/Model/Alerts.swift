import Foundation

/// One item of `/api/5/alert`: a level transition of one field.
///
/// Confirmed with Glances 5.0.0. Events of some fields also carry `top` and
/// `top_sort` (the top processes), which MetriBar does not use.
public struct AlertEvent: Decodable, Sendable, Equatable {
    /// ISO 8601 timestamp in UTC.
    @Lenient public var ts: String?
    @Lenient public var plugin: String?
    /// Item key for collection plugins, for example a mount point.
    @Lenient public var key: String?
    @Lenient public var field: String?
    @Lenient public var level: Level?
    @Lenient public var previousLevel: Level?
    @Lenient public var value: Double?
    @Lenient public var prominent: Bool?
    @Lenient public var isInitial: Bool?

    enum CodingKeys: String, CodingKey {
        case ts, plugin, key, field, level
        case previousLevel = "previous_level"
        case value, prominent
        case isInitial = "is_initial"
    }

    public var date: Date? {
        ts.flatMap(GlancesDate.parse)
    }
}

/// `/api/5/alert/incidents`: the alert history collapsed into incidents.
public struct AlertIncidents: Decodable, Sendable, Equatable {
    @Lenient public var incidents: [AlertIncident]?
    @Lenient public var isInitializing: Bool?

    enum CodingKeys: String, CodingKey {
        case incidents
        case isInitializing = "is_initializing"
    }
}

/// An incident opens when a field leaves `ok` and closes when it returns.
public struct AlertIncident: Decodable, Sendable, Equatable {
    @Lenient public var plugin: String?
    @Lenient public var key: String?
    @Lenient public var field: String?
    /// The current level while the incident is ongoing, the highest level it
    /// reached once it is resolved (Glances 5.0.0; the betas always sent the
    /// highest level).
    @Lenient public var level: Level?
    /// Highest level reached during the incident. Missing before Glances 5.0.0.
    @Lenient public var peakLevel: Level?
    @Lenient public var begin: String?
    @Lenient public var end: String?
    @Lenient public var ongoing: Bool?
    /// `true` when the start of the incident is no longer in the history.
    @Lenient public var partial: Bool?
    @Lenient public var prominent: Bool?
    /// Names of the top processes at the time of the alert.
    @Lenient public var top: [String]?

    enum CodingKeys: String, CodingKey {
        case plugin, key, field, level
        case peakLevel = "peak_level"
        case begin, end, ongoing, partial, prominent, top
    }

    /// The highest level of the incident when it is above the current one,
    /// for an incident that has calmed down but is not over yet.
    public var higherPeak: Level? {
        guard let peakLevel, peakLevel > (level ?? .unknown) else { return nil }
        return peakLevel
    }

    public var beginDate: Date? {
        begin.flatMap(GlancesDate.parse)
    }

    public var endDate: Date? {
        end.flatMap(GlancesDate.parse)
    }
}

enum GlancesDate {
    /// Parses Python `datetime.isoformat()` output, with or without
    /// fractional seconds.
    static func parse(_ string: String) -> Date? {
        let withFraction = Date.ISO8601FormatStyle(includingFractionalSeconds: true)
        return (try? withFraction.parse(string)) ?? (try? Date.ISO8601FormatStyle().parse(string))
    }
}
