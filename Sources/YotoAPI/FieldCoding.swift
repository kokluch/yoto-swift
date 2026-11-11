import Foundation

// Yoto replaces a whole card (or player config) on update, and sends fields it doesn't
// document. The typed models below read the fields they know and keep everything else as it
// came, so writing back never deletes anything:
//
// - fields a type doesn't model go to its `UnknownFields`;
// - a known field with an unexpected value (null, another type) is kept there too, as it came,
//   until the app sets that field.

/// Not part of what is sent to Yoto: ignored by `==`, hashing and coding
/// (e.g. a chapter's identity in lists, preview URLs of the playable variant).
@propertyWrapper
public struct LocalOnly<Value: Sendable>: Sendable, Hashable {
    public var wrappedValue: Value

    public init(wrappedValue: Value) {
        self.wrappedValue = wrappedValue
    }

    public static func == (lhs: Self, rhs: Self) -> Bool { true }
    public func hash(into hasher: inout Hasher) {}
}

/// Fields of a JSON object that its type doesn't model, kept as they came.
struct UnknownFields: Sendable, Hashable {
    var values: [String: RawJSON] = [:]
}

struct AnyCodingKey: CodingKey {
    let stringValue: String
    var intValue: Int? { nil }

    init(_ stringValue: String) { self.stringValue = stringValue }
    init?(stringValue: String) { self.stringValue = stringValue }
    init?(intValue: Int) { nil }
}

/// Reads a JSON object field by field (see the top of this file).
struct FieldReader<Key: CodingKey & CaseIterable> {
    private let container: KeyedDecodingContainer<Key>
    private(set) var unknown = UnknownFields()

    init(_ decoder: any Decoder, keyedBy: Key.Type) throws {
        container = try decoder.container(keyedBy: Key.self)
        let all = try decoder.container(keyedBy: AnyCodingKey.self)
        let known = Set(Key.allCases.map(\.stringValue))
        for key in all.allKeys where !known.contains(key.stringValue) {
            unknown.values[key.stringValue] = try all.decode(RawJSON.self, forKey: key)
        }
    }

    /// A string; a number or boolean is read as its text (Yoto isn't consistent).
    mutating func string(_ key: Key) -> String? {
        read(key) { raw in
            switch raw {
            case .string(let value): value
            case .bool(let value): String(value)
            case .number(let value): value.rounded() == value && abs(value) < 1e15 ? String(Int64(value)) : String(value)
            default: nil
            }
        }
    }

    /// A number; a string holding one is accepted.
    mutating func number(_ key: Key) -> Double? {
        read(key) { raw in
            switch raw {
            case .number(let value): value
            case .string(let value): Double(value)
            default: nil
            }
        }
    }

    /// A boolean; "true"/"false" strings are accepted.
    mutating func bool(_ key: Key) -> Bool? {
        read(key) { raw in
            switch raw {
            case .bool(let value): value
            case .string("true"): true
            case .string("false"): false
            default: nil
            }
        }
    }

    mutating func strings(_ key: Key) -> [String]? {
        read(key) { raw in
            guard case .array(let items) = raw else { return nil }
            let strings = items.compactMap { item -> String? in
                if case .string(let value) = item { value } else { nil }
            }
            return strings.count == items.count ? strings : nil
        }
    }

    /// A nested object (or list) the app can do without: kept as it came if it doesn't fit.
    mutating func decode<T: Decodable>(_ type: T.Type, _ key: Key) -> T? {
        guard container.contains(key) else { return nil }
        if (try? container.decodeNil(forKey: key)) != true, let value = try? container.decode(T.self, forKey: key) {
            return value
        }
        if let raw = try? container.decode(RawJSON.self, forKey: key) { unknown.values[key.stringValue] = raw }
        return nil
    }

    /// The structure itself (content, chapters, tracks): a card that doesn't fit isn't edited.
    func require<T: Decodable>(_ type: T.Type, _ key: Key) throws -> T? {
        try container.decodeIfPresent(T.self, forKey: key)
    }

    private mutating func read<T>(_ key: Key, _ transform: (RawJSON) -> T?) -> T? {
        guard let raw = try? container.decode(RawJSON.self, forKey: key) else { return nil }
        if let value = transform(raw) { return value }
        unknown.values[key.stringValue] = raw
        return nil
    }
}

/// Writes a JSON object: the typed fields that have a value, then the unknown ones.
struct FieldWriter<Key: CodingKey> {
    private let encoder: any Encoder
    private var container: KeyedEncodingContainer<Key>
    private var written: Set<String> = []

    init(_ encoder: any Encoder, keyedBy: Key.Type) {
        self.encoder = encoder
        container = encoder.container(keyedBy: Key.self)
    }

    mutating func write<T: Encodable>(_ value: T?, _ key: Key) throws {
        guard let value else { return }
        try container.encode(value, forKey: key)
        written.insert(key.stringValue)
    }

    /// Unknown fields, and known ones kept as they came (unless set since).
    func finish(with unknown: UnknownFields) throws {
        var others = encoder.container(keyedBy: AnyCodingKey.self)
        for (key, value) in unknown.values where !written.contains(key) {
            try others.encode(value, forKey: AnyCodingKey(key))
        }
    }
}
