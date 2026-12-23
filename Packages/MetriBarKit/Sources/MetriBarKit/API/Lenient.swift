import Foundation

/// Decodes a field leniently: a missing key, `null` or a value of an
/// unexpected type become `nil` instead of failing the whole payload.
/// Fields differ between platforms, plugins and Glances versions.
@propertyWrapper
public struct Lenient<Value: Decodable & Sendable>: Decodable, Sendable {
    public var wrappedValue: Value?

    public init(wrappedValue: Value?) {
        self.wrappedValue = wrappedValue
    }

    public init(from decoder: any Decoder) throws {
        wrappedValue = try? decoder.singleValueContainer().decode(Value.self)
    }
}

extension Lenient: Equatable where Value: Equatable {}

extension KeyedDecodingContainer {
    // Called by synthesized `init(from:)` for `@Lenient` properties, so that a
    // missing key does not throw `keyNotFound`.
    func decode<Value>(_ type: Lenient<Value>.Type, forKey key: Key) throws -> Lenient<Value> {
        (try? decodeIfPresent(type, forKey: key)) ?? Lenient(wrappedValue: nil)
    }
}

/// A value Glances sends either as a single string or as a list of strings,
/// for example a container's `image`, which Docker and Podman send as a list
/// of tags and LXD as a string.
public struct StringList: Decodable, Sendable, Equatable {
    public var values: [String]

    public init(_ values: [String]) {
        self.values = values
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.singleValueContainer()
        if let single = try? container.decode(String.self) {
            values = [single]
        } else {
            values = try container.decode([String].self)
        }
    }
}

/// Decodes an array and drops the elements that fail to decode instead of
/// failing the whole array.
struct LossyArray<Element: Decodable>: Decodable {
    var elements: [Element]

    init(from decoder: any Decoder) throws {
        var container = try decoder.unkeyedContainer()
        var elements: [Element] = []
        while !container.isAtEnd {
            if let element = try? container.decode(Element.self) {
                elements.append(element)
            } else {
                _ = try container.decode(Skip.self)
            }
        }
        self.elements = elements
    }

    /// Consumes one element of any type.
    private struct Skip: Decodable {
        init(from decoder: any Decoder) throws {}
    }
}

extension String? {
    /// `nil` for an empty string.
    var nonEmpty: String? {
        flatMap { $0.isEmpty ? nil : $0 }
    }
}

/// A number that some Glances plugins send as text, such as the disk counts
/// of a RAID array.
struct LooseNumber: Decodable, Sendable, Equatable {
    var value: Double

    init(from decoder: any Decoder) throws {
        let container = try decoder.singleValueContainer()
        if let number = try? container.decode(Double.self) {
            value = number
            return
        }
        let text = try container.decode(String.self)
        guard let number = Double(text.trimmingCharacters(in: .whitespaces)), number.isFinite else {
            throw DecodingError.dataCorruptedError(in: container, debugDescription: "Not a number")
        }
        value = number
    }

    var integer: Int? {
        Int(exactly: value.rounded())
    }
}

/// Text that some Glances plugins send as a number, such as SMART values.
struct LooseText: Decodable, Sendable, Equatable {
    var text: String

    init(from decoder: any Decoder) throws {
        let container = try decoder.singleValueContainer()
        if let string = try? container.decode(String.self) {
            text = string
        } else if let integer = try? container.decode(Int.self) {
            text = String(integer)
        } else {
            text = String(try container.decode(Double.self))
        }
    }

    /// The number the text starts with: 36 for `36 (Min/Max 20/45)`.
    var leadingNumber: Double? {
        text.prefixMatch(of: /\s*(-?\d+(?:\.\d+)?)/).flatMap { Double($0.output.1) }
    }
}
