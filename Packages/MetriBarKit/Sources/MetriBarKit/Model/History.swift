import Foundation

/// `/api/5/<plugin>/history`: values Glances keeps in memory, by default the
/// last 1200 collection cycles.
///
/// Plugins with a single set of fields (cpu, mem, load) send one list of
/// values per field. Plugins with items (network, fs, containers) send one
/// list per field and item, even when the request names a single item.
public struct History: Decodable, Sendable, Equatable {
    /// Unix timestamps, one per collection cycle.
    public var timestamps: [Double]
    /// Values per field, aligned with `timestamps`. `nil` marks a gap.
    public var series: [String: [Double?]]
    /// Values per field and item key, aligned with `timestamps`.
    public var itemSeries: [String: [String: [Double?]]]

    public init(
        timestamps: [Double], series: [String: [Double?]] = [:], itemSeries: [String: [String: [Double?]]] = [:]
    ) {
        self.timestamps = timestamps
        self.series = series
        self.itemSeries = itemSeries
    }

    private enum CodingKeys: String, CodingKey {
        case timestamps, series
    }

    private enum Values: Decodable {
        case plain([Double?])
        case perItem([String: [Double?]])
        case unknown

        init(from decoder: any Decoder) throws {
            let container = try decoder.singleValueContainer()
            if let values = try? container.decode([Double?].self) {
                self = .plain(values)
            } else if let values = try? container.decode([String: [Double?]].self) {
                self = .perItem(values)
            } else {
                self = .unknown
            }
        }
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        timestamps = (try? container.decodeIfPresent([Double].self, forKey: .timestamps)) ?? []
        series = [:]
        itemSeries = [:]
        let raw = (try? container.decodeIfPresent([String: Values].self, forKey: .series)) ?? [:]
        for (field, values) in raw {
            switch values {
            case .plain(let values): series[field] = values
            case .perItem(let values): itemSeries[field] = values
            case .unknown: continue
            }
        }
    }

    public struct Point: Sendable, Equatable {
        public var date: Date
        public var value: Double

        public init(date: Date, value: Double) {
            self.date = date
            self.value = value
        }
    }

    /// Points of one field, or of one field of one item, without gaps.
    /// Values beyond the end of `timestamps` are ignored.
    public func points(_ field: String, item: String? = nil) -> [Point] {
        let values = item.map { itemSeries[field]?[$0] } ?? series[field]
        guard let values else { return [] }
        return zip(timestamps, values).compactMap { timestamp, value in
            value.map { Point(date: Date(timeIntervalSince1970: timestamp), value: $0) }
        }
    }

    /// Sum of several fields, point by point. A point is left out when one of
    /// the fields has no value for it, and nothing is returned when one of
    /// the fields is missing.
    public func sum(_ fields: [String]) -> [Point] {
        let columns = fields.compactMap { series[$0] }
        guard !columns.isEmpty, columns.count == fields.count else { return [] }
        return timestamps.enumerated().compactMap { index, timestamp in
            let values = columns.compactMap { index < $0.count ? $0[index] : nil }
            guard values.count == columns.count else { return nil }
            return Point(date: Date(timeIntervalSince1970: timestamp), value: values.reduce(0, +))
        }
    }

    /// Item keys that have values for `field`, sorted.
    public func items(for field: String) -> [String] {
        itemSeries[field]?.keys.sorted() ?? []
    }

    /// The item with the highest average of `field`, to start with.
    public func busiestItem(for field: String) -> String? {
        func average(_ values: [Double?]) -> Double {
            let values = values.compactMap { $0 }
            return values.isEmpty ? -1 : values.reduce(0, +) / Double(values.count)
        }
        return items(for: field).max { average(itemSeries[field]?[$0] ?? []) < average(itemSeries[field]?[$1] ?? []) }
    }

    /// The time from the first to the last value.
    public var span: Duration {
        guard let first = timestamps.first, let last = timestamps.last, last > first else { return .zero }
        return .seconds(last - first)
    }

    /// Only the values of the last `duration` before the newest one.
    public func last(_ duration: Duration?) -> History {
        guard let duration, let end = timestamps.last else { return self }
        let start = end - Double(duration.components.seconds)
        guard let index = timestamps.firstIndex(where: { $0 >= start }), index > 0 else { return self }
        func trim(_ values: [Double?]) -> [Double?] { Array(values.dropFirst(index)) }
        return History(
            timestamps: Array(timestamps.dropFirst(index)), series: series.mapValues(trim),
            itemSeries: itemSeries.mapValues { $0.mapValues(trim) })
    }
}

/// The period the charts show.
public enum HistoryRange: String, CaseIterable, Identifiable, Sendable {
    case minutes15, hour, hours6, day, all

    public var id: Self { self }

    /// `nil` for everything Glances keeps.
    public var duration: Duration? {
        switch self {
        case .minutes15: .seconds(15 * 60)
        case .hour: .seconds(3600)
        case .hours6: .seconds(6 * 3600)
        case .day: .seconds(24 * 3600)
        case .all: nil
        }
    }

    /// The ranges that make a difference for a history of this length.
    public static func available(for span: Duration) -> [HistoryRange] {
        allCases.filter { range in range.duration.map { $0 < span } ?? true }
    }
}
