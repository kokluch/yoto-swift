import Foundation

/// What the player does when a track ends (`content.config.autoadvance`).
public enum EndOfTrackBehavior: String, Sendable, CaseIterable {
    case next
    case `repeat`
    case none
}

/// `metadata.category` values accepted by Yoto.
public enum CardCategory: String, Sendable, CaseIterable {
    case none, stories, music, radio, podcast, sfx, activities, alarms
}

extension Card {
    /// Yoto's default resume window (30 days) when "always play from start" is off.
    static let defaultResumeTimeout: Double = 2_592_000

    // MARK: Playback

    /// Restart from the first track every time (`resumeTimeout` 0).
    public var playsFromStart: Bool {
        get {
            base.value(at: ["content", "config", "resumeTimeout"]) == .number(0)
                || base.value(at: ["content", "config", "resumeTime"]) == .number(0)
        }
        set {
            setContentValue(.number(newValue ? 0 : Self.defaultResumeTimeout), at: ["config", "resumeTimeout"])
            setContentValue(nil, at: ["config", "resumeTime"])
        }
    }

    /// Random track order on each play (Yoto players only, not the app).
    public var isShuffled: Bool {
        get { !(base.value(at: ["content", "config", "shuffle"])?.arrayValue ?? []).isEmpty }
        set {
            if newValue {
                setContentValue(shuffleRange, at: ["config", "shuffle"])
            } else {
                setContentValue(nil, at: ["config", "shuffle"])
            }
        }
    }

    /// No number shown over the icon on the player.
    public var hidesTrackNumbers: Bool {
        get { base.value(at: ["content", "editSettings", "autoOverlayLabels"]) == .string("disabled") }
        set {
            setContentValue(newValue ? .string("disabled") : nil, at: ["editSettings", "autoOverlayLabels"])
            renumberChapters()
        }
    }

    public var endOfTrack: EndOfTrackBehavior {
        get {
            base.value(at: ["content", "config", "autoadvance"])?.stringValue
                .flatMap(EndOfTrackBehavior.init(rawValue:)) ?? .next
        }
        set {
            setContentValue(newValue == .next ? nil : .string(newValue.rawValue), at: ["config", "autoadvance"])
        }
    }

    // MARK: Details

    public var category: CardCategory {
        get { metadataString("category").flatMap(CardCategory.init(rawValue:)) ?? .none }
        set { setMetadataValue(newValue == .none ? nil : .string(newValue.rawValue), forKey: "category") }
    }

    public var minAge: Int? {
        get { base.value(at: ["metadata", "minAge"])?.numberValue.map(Int.init) }
        set { setMetadataValue(newValue.map { .number(Double($0)) }, forKey: "minAge") }
    }

    public var maxAge: Int? {
        get { base.value(at: ["metadata", "maxAge"])?.numberValue.map(Int.init) }
        set { setMetadataValue(newValue.map { .number(Double($0)) }, forKey: "maxAge") }
    }

    /// BCP 47 codes, e.g. `["fr"]`.
    public var languages: [String] {
        get { base.value(at: ["metadata", "languages"])?.arrayValue?.compactMap(\.stringValue) ?? [] }
        set { setMetadataValue(newValue.isEmpty ? nil : .array(newValue.map(JSONValue.string)), forKey: "languages") }
    }

    public var author: String {
        get { metadataString("author") ?? "" }
        set { setMetadataValue(newValue.isEmpty ? nil : .string(newValue), forKey: "author") }
    }

    /// Narrator (`metadata.readBy`).
    public var readBy: String {
        get { metadataString("readBy") ?? "" }
        set { setMetadataValue(newValue.isEmpty ? nil : .string(newValue), forKey: "readBy") }
    }

    /// Genres (`metadata.genres`, a list of free-form names).
    public var genres: [String] {
        get { base.value(at: ["metadata", "genres"])?.arrayValue?.compactMap(\.stringValue) ?? [] }
        set {
            let cleaned = newValue.map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
            setMetadataValue(cleaned.isEmpty ? nil : .array(cleaned.map(JSONValue.string)), forKey: "genres")
        }
    }

    public var copyright: String {
        get { metadataString("copyright") ?? "" }
        set { setMetadataValue(newValue.isEmpty ? nil : .string(newValue), forKey: "copyright") }
    }

    /// Plays only with an internet connection (`content.config.onlineOnly`), e.g. for streams.
    public var isOnlineOnly: Bool {
        get { base.value(at: ["content", "config", "onlineOnly"]) == .bool(true) }
        set { setContentValue(.bool(newValue), at: ["config", "onlineOnly"]) }
    }

    // MARK: Helpers

    /// Shuffle every chapter, keeping them all.
    var shuffleRange: JSONValue {
        let count = Double(chapters.count)
        return .array([.object([
            "start": .number(0),
            "end": .number(max(0, count - 1)),
            "limit": .number(count),
        ])])
    }

    private func metadataString(_ key: String) -> String? {
        base.value(at: ["metadata", key])?.stringValue
    }
}
