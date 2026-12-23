import Foundation

/// One item of `/api/5/ports`: a port, host or web address Glances tests.
public struct PortCheck: Decodable, Sendable, Equatable {
    /// What a test found. Glances sends one field for all of it: `null`
    /// before the first test, `false` or 0 without an answer, the response
    /// time in seconds for a port, and the HTTP status or `Error` for a web
    /// address.
    public enum Outcome: Sendable, Equatable {
        case pending
        case noAnswer
        /// Seconds until the answer.
        case answered(Double)
        case http(status: Int, seconds: Double?)
    }

    /// `port_1`, `web_1`, …; `port_0` is the default gateway.
    @Lenient public var indice: String?
    @Lenient public var description: String?
    @Lenient public var host: String?
    @Lenient var port: LooseNumber?
    @Lenient public var url: String?
    @Lenient var status: Status?
    /// Response time of a web address in seconds.
    @Lenient var elapsed: Double?

    enum Status: Decodable, Sendable, Equatable {
        case number(Double)
        case failed

        init(from decoder: any Decoder) throws {
            let container = try decoder.singleValueContainer()
            if (try? container.decode(Bool.self)) != nil || (try? container.decode(String.self)) != nil {
                self = .failed
            } else {
                self = .number(try container.decode(Double.self))
            }
        }
    }

    public var outcome: Outcome {
        switch status {
        case nil: .pending
        case .failed: .noAnswer
        case .number(let value) where url != nil && value > 0: .http(status: Int(value), seconds: elapsed)
        case .number(let value): value > 0 ? .answered(value) : .noAnswer
        }
    }

    /// The tested address: a web address, `host:port`, or the host alone for
    /// a ping.
    public var address: String? {
        if let url { return url }
        guard let host, let port = port?.integer, port > 0 else { return host }
        return host.contains(":") ? "[\(host)]:\(port)" : "\(host):\(port)"
    }

    public var displayName: String? {
        description.nonEmpty ?? address ?? indice
    }
}
