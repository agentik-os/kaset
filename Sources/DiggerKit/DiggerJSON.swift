import Foundation

public enum DiggerJSON: Codable, Hashable, Sendable {
    case null
    case bool(Bool)
    case number(Double)
    case string(String)
    case array([DiggerJSON])
    case object([String: DiggerJSON])

    public init(from decoder: any Decoder) throws {
        let container = try decoder.singleValueContainer()
        if container.decodeNil() {
            self = .null
        } else if let value = try? container.decode(Bool.self) {
            self = .bool(value)
        } else if let value = try? container.decode(Double.self) {
            self = .number(value)
        } else if let value = try? container.decode(String.self) {
            self = .string(value)
        } else if let value = try? container.decode([DiggerJSON].self) {
            self = .array(value)
        } else if let value = try? container.decode([String: DiggerJSON].self) {
            self = .object(value)
        } else {
            throw DecodingError.dataCorruptedError(in: container, debugDescription: "Unsupported JSON value")
        }
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        switch self {
        case .null:
            try container.encodeNil()
        case let .bool(value):
            try container.encode(value)
        case let .number(value):
            if value.rounded() == value, abs(value) < 9_007_199_254_740_992 {
                try container.encode(Int64(value))
            } else {
                try container.encode(value)
            }
        case let .string(value):
            try container.encode(value)
        case let .array(value):
            try container.encode(value)
        case let .object(value):
            try container.encode(value)
        }
    }

    public init(parsing text: String) throws {
        self = try JSONDecoder().decode(DiggerJSON.self, from: Data(text.utf8))
    }

    public init(encoding value: some Encodable) throws {
        let data = try Self.encoder(sorted: true).encode(value)
        self = try JSONDecoder().decode(DiggerJSON.self, from: data)
    }

    public func decode<T: Decodable>(_ type: T.Type) throws -> T {
        let data = try Self.encoder(sorted: false).encode(self)
        return try JSONDecoder().decode(type, from: data)
    }

    public func encodedString(sorted: Bool = true) -> String {
        guard let data = try? Self.encoder(sorted: sorted).encode(self) else { return "null" }
        return String(bytes: data, encoding: .utf8) ?? ""
    }

    public func prettyString() -> String {
        let encoder = Self.encoder(sorted: true)
        encoder.outputFormatting.insert(.prettyPrinted)
        guard let data = try? encoder.encode(self) else { return "null" }
        return String(bytes: data, encoding: .utf8) ?? ""
    }

    static func encoder(sorted: Bool) -> JSONEncoder {
        let encoder = JSONEncoder()
        var formatting: JSONEncoder.OutputFormatting = [.withoutEscapingSlashes]
        if sorted {
            formatting.insert(.sortedKeys)
        }
        encoder.outputFormatting = formatting
        return encoder
    }

    public subscript(key: String) -> DiggerJSON? {
        guard case let .object(object) = self else { return nil }
        return object[key]
    }

    public subscript(index: Int) -> DiggerJSON? {
        guard case let .array(array) = self, array.indices.contains(index) else { return nil }
        return array[index]
    }

    public var stringValue: String? {
        if case let .string(value) = self {
            return value
        }
        return nil
    }

    public var doubleValue: Double? {
        if case let .number(value) = self {
            return value
        }
        return nil
    }

    public var intValue: Int? {
        guard case let .number(value) = self, value.rounded() == value, abs(value) < 1e15 else { return nil }
        return Int(value)
    }

    public var boolValue: Bool? {
        if case let .bool(value) = self {
            return value
        }
        return nil
    }

    public var arrayValue: [DiggerJSON]? {
        if case let .array(value) = self {
            return value
        }
        return nil
    }

    public var objectValue: [String: DiggerJSON]? {
        if case let .object(value) = self {
            return value
        }
        return nil
    }

    public var isNull: Bool {
        self == .null
    }
}

extension DiggerJSON: ExpressibleByStringLiteral {
    public init(stringLiteral value: String) {
        self = .string(value)
    }
}

extension DiggerJSON: ExpressibleByIntegerLiteral {
    public init(integerLiteral value: Int) {
        self = .number(Double(value))
    }
}

extension DiggerJSON: ExpressibleByFloatLiteral {
    public init(floatLiteral value: Double) {
        self = .number(value)
    }
}

extension DiggerJSON: ExpressibleByBooleanLiteral {
    public init(booleanLiteral value: Bool) {
        self = .bool(value)
    }
}

extension DiggerJSON: ExpressibleByArrayLiteral {
    public init(arrayLiteral elements: DiggerJSON...) {
        self = .array(elements)
    }
}

extension DiggerJSON: ExpressibleByDictionaryLiteral {
    public init(dictionaryLiteral elements: (String, DiggerJSON)...) {
        self = .object(Dictionary(elements) { _, last in last })
    }
}

extension DiggerJSON: ExpressibleByNilLiteral {
    public init(nilLiteral _: ()) {
        self = .null
    }
}
