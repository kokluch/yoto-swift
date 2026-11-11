import Foundation
@testable import YotoAPI

// Tests build models from JSON trees and check the JSON they write, so they test what goes
// over the wire. These helpers go through the models' Codable conformance.

typealias JSONValue = RawJSON

extension RawJSON {
    var stringValue: String? {
        if case .string(let value) = self { value } else { nil }
    }

    var numberValue: Double? {
        if case .number(let value) = self { value } else { nil }
    }

    var arrayValue: [RawJSON]? {
        if case .array(let value) = self { value } else { nil }
    }

    var objectValue: [String: RawJSON]? {
        if case .object(let value) = self { value } else { nil }
    }
}

extension Dictionary where Key == String, Value == RawJSON {
    func value(at path: [String]) -> RawJSON? {
        guard let first = path.first else { return nil }
        let rest = Array(path.dropFirst())
        guard !rest.isEmpty else { return self[first] }
        return self[first]?.objectValue?.value(at: rest)
    }

    /// Sets (or removes, with `nil`) the value at `path`, creating intermediate objects.
    mutating func setValue(_ value: RawJSON?, at path: [String]) {
        guard let first = path.first else { return }
        let rest = Array(path.dropFirst())
        guard !rest.isEmpty else {
            self[first] = value
            return
        }
        var child = self[first]?.objectValue ?? [:]
        child.setValue(value, at: rest)
        self[first] = .object(child)
    }
}

/// A model read from `json`, as if it came from Yoto.
func decoded<T: Decodable>(_ type: T.Type = T.self, from json: [String: RawJSON]) throws -> T {
    try JSONDecoder().decode(T.self, from: JSONEncoder().encode(json))
}

/// The JSON object a model writes.
func encodedJSON(_ value: some Encodable) -> [String: RawJSON] {
    let data = try! JSONEncoder().encode(value)
    return try! JSONDecoder().decode([String: RawJSON].self, from: data)
}

extension Card {
    init(json: [String: RawJSON]) {
        self = try! decoded(from: json)
    }

    var json: [String: RawJSON] { encodedJSON(self) }

    var updatePayload: [String: RawJSON] { encodedJSON(CardUpdate(card: self)) }
}

extension Chapter {
    init(json: [String: RawJSON]) {
        self = try! decoded(from: json)
    }

    /// The chapter's own fields (tracks left out, as they are in `tracks`).
    var fields: [String: RawJSON] {
        get {
            var json = encodedJSON(self)
            json["tracks"] = nil
            return json
        }
        set {
            var json = newValue
            json["tracks"] = .array(tracks.map { .object(encodedJSON($0)) })
            var updated: Chapter = try! decoded(from: json)
            updated.id = id
            updated.iconURL = iconURL
            for index in updated.tracks.indices where tracks.indices.contains(index) {
                updated.tracks[index].id = tracks[index].id
                updated.tracks[index].iconURL = tracks[index].iconURL
                updated.tracks[index].streamURL = tracks[index].streamURL
            }
            self = updated
        }
    }
}

extension Track {
    var json: [String: RawJSON] { encodedJSON(self) }

    var fields: [String: RawJSON] {
        get { encodedJSON(self) }
        set {
            var updated: Track = try! decoded(from: newValue)
            updated.id = id
            updated.iconURL = iconURL
            updated.streamURL = streamURL
            self = updated
        }
    }
}

extension LibraryGroup.Body {
    subscript(key: String) -> RawJSON? { encodedJSON(self)[key] }
}

extension TranscodedAudio {
    init?(transcodedResponse json: [String: RawJSON]) {
        guard let audio = (try? decoded(TranscodeResponse.self, from: json))?.audio else { return nil }
        self = audio
    }
}

extension Player {
    init?(json: [String: RawJSON]) {
        guard let player = try? decoded(Player.self, from: json) else { return nil }
        self = player
    }
}

extension FamilyCard {
    init?(json: [String: RawJSON]) {
        guard let card = try? decoded(FamilyCard.self, from: json) else { return nil }
        self = card
    }
}
