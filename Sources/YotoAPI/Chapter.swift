import Foundation

/// One chapter of a card: what a press of the player's button plays (usually one track).
public struct Chapter: Sendable, Hashable, Identifiable {
    /// Local identity for UI lists; not part of the card.
    @LocalOnly public var id = UUID()
    var key: String?
    public var title: String = ""
    var overlayLabel: String?
    var recordedDuration: Double?
    var recordedFileSize: Double?
    var display: Display?
    public var tracks: [Track] = []
    /// Display URL of the 16×16 icon (from the playable variant); local only.
    @LocalOnly public var iconURL: URL? = nil
    var unknown = UnknownFields()

    enum CodingKeys: String, CodingKey, CaseIterable {
        case key, title, overlayLabel, display, tracks
        case recordedDuration = "duration"
        case recordedFileSize = "fileSize"
    }

    /// `display.icon16x16`: `yoto:#<mediaId>`, or a URL in the playable variant.
    public var iconReference: String? { display?.icon16x16 }

    public var duration: TimeInterval {
        recordedDuration ?? tracks.reduce(0) { $0 + $1.duration }
    }

    public var displayIconURL: URL? { iconURL ?? tracks.first?.iconURL }

    /// The chapter and every track have a real icon (not none, not Yoto's default).
    public var hasIcon: Bool {
        !DisplayIcon.isPlaceholder(iconReference) && !tracks.contains { DisplayIcon.isPlaceholder($0.iconReference) }
    }

    /// Signed audio URL of the main (longest) track, or the stream URL itself for stream tracks.
    public var previewURL: URL? {
        guard let track = tracks.max(by: { $0.duration < $1.duration }) ?? tracks.first else { return nil }
        if track.isStream { return track.trackURL.flatMap(URL.init(string:)) }
        return track.streamURL
    }

    public var isStream: Bool { tracks.contains(where: \.isStream) }

    mutating func setIcon(_ icon: DisplayIcon) {
        display.setIcon(icon.reference)
        iconURL = icon.url
        for index in tracks.indices {
            tracks[index].display.setIcon(icon.reference)
            tracks[index].iconURL = icon.url
        }
    }

    mutating func renumber(position: Int, showsNumber: Bool = true) {
        key = String(format: "%02d", position)
        let label = showsNumber ? String(position + 1) : ""
        if Self.isAutomaticLabel(overlayLabel) { overlayLabel = label }
        for index in tracks.indices where Self.isAutomaticLabel(tracks[index].overlayLabel) {
            tracks[index].overlayLabel = label
        }
    }

    /// Missing, empty or numeric labels are managed by the library; anything else is the user's.
    private static func isAutomaticLabel(_ label: String?) -> Bool {
        label?.allSatisfy(\.isNumber) ?? true
    }

    /// The same chapter with a new identity (and new track identities), e.g. for a copy.
    func copy() -> Chapter {
        var copy = self
        copy.id = UUID()
        for index in copy.tracks.indices { copy.tracks[index].id = UUID() }
        return copy
    }
}

extension Chapter: Codable {
    public init(from decoder: any Decoder) throws {
        var fields = try FieldReader(decoder, keyedBy: CodingKeys.self)
        key = fields.string(.key)
        title = fields.string(.title) ?? ""
        overlayLabel = fields.string(.overlayLabel)
        recordedDuration = fields.number(.recordedDuration)
        recordedFileSize = fields.number(.recordedFileSize)
        display = fields.decode(Display.self, .display)
        tracks = try fields.require([Track].self, .tracks) ?? []
        unknown = fields.unknown
    }

    public func encode(to encoder: any Encoder) throws {
        var fields = FieldWriter(encoder, keyedBy: CodingKeys.self)
        try fields.write(key, .key)
        try fields.write(title, .title)
        try fields.write(overlayLabel, .overlayLabel)
        try fields.write(recordedDuration, .recordedDuration)
        try fields.write(recordedFileSize, .recordedFileSize)
        try fields.write(display, .display)
        try fields.write(tracks, .tracks)
        try fields.finish(with: unknown)
    }
}

/// One audio file (or stream) of a chapter.
public struct Track: Sendable, Hashable, Identifiable {
    @LocalOnly public var id = UUID()
    var key: String?
    public var title: String = ""
    /// `trackUrl`: `yoto:#<sha256>`, a stream URL, or a signed URL in the playable variant.
    public internal(set) var trackURL: String?
    var type: String?
    var format: String?
    var recordedDuration: Double?
    var recordedFileSize: Double?
    var channels: String?
    var overlayLabel: String?
    var display: Display?
    var events: TrackEvents?
    @LocalOnly public var iconURL: URL? = nil
    /// Signed, short-lived audio URL (from the playable variant); local only.
    @LocalOnly public var streamURL: URL? = nil
    var unknown = UnknownFields()

    enum CodingKeys: String, CodingKey, CaseIterable {
        case key, title, type, format, channels, overlayLabel, display, events
        case trackURL = "trackUrl"
        case recordedDuration = "duration"
        case recordedFileSize = "fileSize"
    }

    public var duration: TimeInterval { recordedDuration ?? 0 }

    public var fileSize: Double { recordedFileSize ?? 0 }

    public var iconReference: String? { display?.icon16x16 }

    public var isStream: Bool { type == "stream" }
}

extension Track: Codable {
    public init(from decoder: any Decoder) throws {
        var fields = try FieldReader(decoder, keyedBy: CodingKeys.self)
        key = fields.string(.key)
        title = fields.string(.title) ?? ""
        trackURL = fields.string(.trackURL)
        type = fields.string(.type)
        format = fields.string(.format)
        recordedDuration = fields.number(.recordedDuration)
        recordedFileSize = fields.number(.recordedFileSize)
        channels = fields.string(.channels)
        overlayLabel = fields.string(.overlayLabel)
        display = fields.decode(Display.self, .display)
        events = fields.decode(TrackEvents.self, .events)
        unknown = fields.unknown
    }

    public func encode(to encoder: any Encoder) throws {
        var fields = FieldWriter(encoder, keyedBy: CodingKeys.self)
        try fields.write(key, .key)
        try fields.write(title, .title)
        try fields.write(trackURL, .trackURL)
        try fields.write(type, .type)
        try fields.write(format, .format)
        try fields.write(recordedDuration, .recordedDuration)
        try fields.write(recordedFileSize, .recordedFileSize)
        try fields.write(channels, .channels)
        try fields.write(overlayLabel, .overlayLabel)
        try fields.write(display, .display)
        try fields.write(events, .events)
        try fields.finish(with: unknown)
    }
}

/// `display` of a chapter or track.
struct Display: Sendable, Hashable {
    var icon16x16: String?
    var unknown = UnknownFields()

    enum CodingKeys: String, CodingKey, CaseIterable {
        case icon16x16
    }
}

extension Display: Codable {
    init(from decoder: any Decoder) throws {
        var fields = try FieldReader(decoder, keyedBy: CodingKeys.self)
        icon16x16 = fields.string(.icon16x16)
        unknown = fields.unknown
    }

    func encode(to encoder: any Encoder) throws {
        var fields = FieldWriter(encoder, keyedBy: CodingKeys.self)
        try fields.write(icon16x16, .icon16x16)
        try fields.finish(with: unknown)
    }
}

extension Display? {
    /// Sets `icon16x16`, creating `display` if needed.
    mutating func setIcon(_ reference: String) {
        var display = self ?? Display()
        display.icon16x16 = reference
        self = display
    }
}

/// A track's `events`: what happens when it ends (`onEnd`) or on the player's left and right
/// buttons (`onLhb`, `onRhb`, kept as they came).
struct TrackEvents: Sendable, Hashable {
    var onEnd: EventCommand?
    var unknown = UnknownFields()

    enum CodingKeys: String, CodingKey, CaseIterable {
        case onEnd
    }

    var isEmpty: Bool { onEnd == nil && unknown.values.isEmpty }
}

extension TrackEvents: Codable {
    init(from decoder: any Decoder) throws {
        var fields = try FieldReader(decoder, keyedBy: CodingKeys.self)
        onEnd = fields.decode(EventCommand.self, .onEnd)
        unknown = fields.unknown
    }

    func encode(to encoder: any Encoder) throws {
        var fields = FieldWriter(encoder, keyedBy: CodingKeys.self)
        try fields.write(onEnd, .onEnd)
        try fields.finish(with: unknown)
    }
}

/// `{ "cmd": "stop" | "repeat" | "goto", "params": … }`; params are kept as they came.
struct EventCommand: Sendable, Hashable {
    var cmd: String?
    var unknown = UnknownFields()

    enum CodingKeys: String, CodingKey, CaseIterable {
        case cmd
    }
}

extension EventCommand: Codable {
    init(from decoder: any Decoder) throws {
        var fields = try FieldReader(decoder, keyedBy: CodingKeys.self)
        cmd = fields.string(.cmd)
        unknown = fields.unknown
    }

    func encode(to encoder: any Encoder) throws {
        var fields = FieldWriter(encoder, keyedBy: CodingKeys.self)
        try fields.write(cmd, .cmd)
        try fields.finish(with: unknown)
    }
}

extension Chapter {
    /// A single-track chapter for freshly uploaded audio. Keys and labels are set by renumbering.
    init(uploaded audio: TranscodedAudio, title: String) {
        self.init(
            key: "01",
            title: title,
            recordedDuration: audio.duration,
            recordedFileSize: audio.fileSize,
            display: Display(),
            tracks: [Self.track(uploaded: audio, title: title)]
        )
    }

    static func track(uploaded audio: TranscodedAudio, title: String) -> Track {
        Track(
            key: "01",
            title: title,
            trackURL: audio.trackURL,
            type: "audio",
            format: audio.format ?? "",
            recordedDuration: audio.duration,
            recordedFileSize: audio.fileSize,
            channels: audio.channels,
            display: Display()
        )
    }
}

extension Chapter {
    /// A chapter's icon and its tracks', to put back exactly as they were (e.g. after trying
    /// a suggested icon).
    public struct IconSnapshot: Sendable, Hashable {
        struct Item: Sendable, Hashable {
            let display: Display?
            let url: URL?
        }

        let chapter: Item
        let tracks: [Item]
    }

    public var iconSnapshot: IconSnapshot {
        IconSnapshot(
            chapter: .init(display: display, url: iconURL),
            tracks: tracks.map { .init(display: $0.display, url: $0.iconURL) }
        )
    }

    mutating func restore(_ snapshot: IconSnapshot) {
        display = snapshot.chapter.display
        iconURL = snapshot.chapter.url
        for (index, item) in snapshot.tracks.enumerated() where tracks.indices.contains(index) {
            tracks[index].display = item.display
            tracks[index].iconURL = item.url
        }
    }
}

extension Card {
    /// Puts a chapter's icons back as they were in `snapshot`.
    public mutating func restoreIcon(_ snapshot: Chapter.IconSnapshot, ofChapter id: Chapter.ID) {
        guard let index = chapters.firstIndex(where: { $0.id == id }) else { return }
        chapters[index].restore(snapshot)
    }
}
