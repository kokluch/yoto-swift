import Foundation

/// A full MYO card (GET /content/{cardId}), editable without losing fields this library does not model.
///
/// Edits go through typed accessors that write back into the original JSON, so a
/// publish sends everything the server gave us plus the user's changes.
public struct Card: Sendable, Identifiable {
    /// Top-level fields the API accepts when creating or updating content.
    static let writableKeys: Set<String> = ["cardId", "title", "content", "metadata"]

    /// Everything the server sent; chapters are kept separately in `chapters`.
    var base: [String: JSONValue]
    public var chapters: [Chapter]

    public init(json: [String: JSONValue]) {
        base = json
        chapters = (json.value(at: ["content", "chapters"])?.arrayValue ?? [])
            .compactMap { $0.objectValue.map(Chapter.init(json:)) }
    }

    /// An empty, not yet created playlist.
    public static func newPlaylist(title: String) -> Card {
        Card(json: [
            "title": .string(title),
            "content": .object([
                "chapters": .array([]),
                "playbackType": .string("linear"),
                "config": .object(["onlineOnly": .bool(false)]),
            ]),
            "metadata": .object([
                "media": .object(["duration": .number(0), "fileSize": .number(0)]),
            ]),
        ])
    }

    /// True until the card has been created on Yoto.
    public var isNew: Bool { cardId.isEmpty }

    /// The same content as a playlist that does not exist on Yoto yet (for imports).
    public func asNewPlaylist() -> Card {
        var copy = self
        copy.base["cardId"] = nil
        return copy
    }

    /// Reuses icon and audio preview URLs of `other` for identical icons and audio,
    /// e.g. after restoring an archived version that has none.
    public mutating func copyMedia(from other: Card) {
        let otherChapters = other.chapters
        let iconURLs = Dictionary(
            otherChapters.flatMap { chapter in
                [(chapter.iconReference, chapter.iconURL)] + chapter.tracks.map { ($0.iconReference, $0.iconURL) }
            }
            .compactMap { reference, url in reference.flatMap { key in url.map { (key, $0) } } },
            uniquingKeysWith: { first, _ in first }
        )
        let streamURLs = Dictionary(
            otherChapters.flatMap(\.tracks).compactMap { track in track.trackURL.flatMap { key in track.streamURL.map { (key, $0) } } },
            uniquingKeysWith: { first, _ in first }
        )
        for chapterIndex in chapters.indices {
            if chapters[chapterIndex].iconURL == nil, let reference = chapters[chapterIndex].iconReference {
                chapters[chapterIndex].iconURL = iconURLs[reference]
            }
            for trackIndex in chapters[chapterIndex].tracks.indices {
                let track = chapters[chapterIndex].tracks[trackIndex]
                if track.iconURL == nil, let reference = track.iconReference {
                    chapters[chapterIndex].tracks[trackIndex].iconURL = iconURLs[reference]
                }
                if track.streamURL == nil, let key = track.trackURL {
                    chapters[chapterIndex].tracks[trackIndex].streamURL = streamURLs[key]
                }
            }
        }
    }

    /// Appends a track played from a URL (radio, live stream, podcast episode). Returns its chapter ID.
    @discardableResult
    public mutating func appendStream(title: String, url: URL, format: String) -> Chapter.ID {
        let chapter = Chapter(json: [
            "title": .string(title),
            "display": .object([:]),
            "tracks": .array([.object([
                "key": .string("01"),
                "title": .string(title),
                "trackUrl": .string(url.absoluteString),
                "type": .string("stream"),
                "format": .string(format),
                "duration": .number(0),
                "fileSize": .number(0),
                "display": .object([:]),
            ])]),
        ])
        chapters.append(chapter)
        renumberChapters()
        return chapter.id
    }

    /// Inserts one chapter per uploaded file right after `anchor` (or at the end if it is gone).
    @discardableResult
    public mutating func insertTracks(_ items: [(audio: TranscodedAudio, title: String)], after anchor: Chapter.ID) -> [Chapter.ID] {
        let added = items.map { Chapter(uploaded: $0.audio, title: $0.title) }
        let index = chapters.firstIndex { $0.id == anchor }.map { $0 + 1 } ?? chapters.endIndex
        chapters.insert(contentsOf: added, at: index)
        renumberChapters()
        return added.map(\.id)
    }

    /// Appends one chapter per uploaded file (the usual MYO layout). Returns the new chapter IDs.
    @discardableResult
    public mutating func appendTracks(_ items: [(audio: TranscodedAudio, title: String)]) -> [Chapter.ID] {
        let added = items.map { Chapter(uploaded: $0.audio, title: $0.title) }
        chapters.append(contentsOf: added)
        renumberChapters()
        return added.map(\.id)
    }

    public var id: String { cardId }

    public var cardId: String { base["cardId"]?.stringValue ?? "" }

    public var title: String {
        get { base["title"]?.stringValue ?? "" }
        set { base["title"] = .string(newValue) }
    }

    /// `metadata.description`; removed when emptied.
    public var summary: String {
        get { base.value(at: ["metadata", "description"])?.stringValue ?? "" }
        set { base.setValue(newValue.isEmpty ? nil : .string(newValue), at: ["metadata", "description"]) }
    }

    public var coverURL: URL? {
        get { base.value(at: ["metadata", "cover", "imageL"])?.stringValue.flatMap(URL.init(string:)) }
        set { base.setValue(newValue.map { .string($0.absoluteString) }, at: ["metadata", "cover", "imageL"]) }
    }

    public var totalDuration: TimeInterval {
        chapters.reduce(0) { $0 + $1.duration }
    }

    /// The card as JSON, with edited chapters and recomputed media totals.
    public var json: [String: JSONValue] {
        var result = base
        result.setValue(.array(chapters.map { .object($0.json) }), at: ["content", "chapters"])
        if result.value(at: ["metadata", "media"]) != nil {
            let tracks = chapters.flatMap(\.tracks)
            result.setValue(.number(tracks.reduce(0) { $0 + $1.duration }), at: ["metadata", "media", "duration"])
            result.setValue(.number(tracks.reduce(0) { $0 + $1.fileSize }), at: ["metadata", "media", "fileSize"])
        }
        return result
    }

    /// Body for `POST /content`: server-managed fields (owner, dates, share links) are left out.
    public var updatePayload: [String: JSONValue] {
        json.filter { Self.writableKeys.contains($0.key) }
    }

    // MARK: - Editing

    public mutating func moveChapters(fromOffsets source: IndexSet, toOffset destination: Int) {
        let moving = source.map { chapters[$0] }
        var remaining = chapters.enumerated().filter { !source.contains($0.offset) }.map(\.element)
        let insertionIndex = destination - source.filter { $0 < destination }.count
        remaining.insert(contentsOf: moving, at: insertionIndex)
        chapters = remaining
        renumberChapters()
    }

    public mutating func removeChapters(atOffsets offsets: IndexSet) {
        for index in offsets.sorted(by: >) where chapters.indices.contains(index) {
            chapters.remove(at: index)
        }
        renumberChapters()
    }

    public mutating func removeChapters(ids: Set<Chapter.ID>) {
        removeChapters(atOffsets: IndexSet(chapters.indices.filter { ids.contains(chapters[$0].id) }))
    }

    /// Renames a chapter, and its track when it has only one (the usual MYO layout).
    public mutating func renameChapter(_ id: Chapter.ID, to title: String) {
        guard let index = chapters.firstIndex(where: { $0.id == id }) else { return }
        chapters[index].title = title
        if chapters[index].tracks.count == 1 {
            chapters[index].tracks[0].title = title
        }
    }

    /// Sets the icon of the given chapters and of all their tracks.
    public mutating func setIcon(_ icon: DisplayIcon, forChapters ids: Set<Chapter.ID>) {
        for index in chapters.indices where ids.contains(chapters[index].id) {
            chapters[index].setIcon(icon)
        }
    }

    /// Gives each track the icon of its position (1, 2, 3…). Returns how many tracks got one.
    @discardableResult
    public mutating func applyNumberIcons(from catalog: IconCatalog) -> Int {
        var applied = 0
        for index in chapters.indices {
            guard let icon = catalog.numberIcon(index + 1) else { continue }
            chapters[index].setIcon(icon)
            applied += 1
        }
        return applied
    }

    /// Gives each chapter in `ids` the best icon for its title. Returns how many matched.
    @discardableResult
    public mutating func applyMatchingIcons(from catalog: IconCatalog, toChapters ids: Set<Chapter.ID>) -> Int {
        var applied = 0
        for index in chapters.indices where ids.contains(chapters[index].id) {
            guard let icon = catalog.suggestions(forTitle: chapters[index].title, limit: 1).first else { continue }
            chapters[index].setIcon(icon)
            applied += 1
        }
        return applied
    }

    /// Gives each chapter with keywords the best catalog icon for them.
    /// Returns how many matched, and the IDs of chapters that found no icon.
    @discardableResult
    public mutating func applyMatchingIcons(
        from catalog: IconCatalog,
        keywords: [Chapter.ID: [String]]
    ) -> (applied: Int, unmatched: [Chapter.ID]) {
        var applied = 0
        var unmatched: [Chapter.ID] = []
        for index in chapters.indices {
            guard let words = keywords[chapters[index].id] else { continue }
            if let icon = catalog.suggestions(forTitle: words.joined(separator: " "), limit: 1).first {
                chapters[index].setIcon(icon)
                applied += 1
            } else {
                unmatched.append(chapters[index].id)
            }
        }
        return (applied, unmatched)
    }

    /// Gives the chapters in `ids`, in playlist order, one icon each from `icons` (an icon set).
    /// Returns how many chapters changed.
    @discardableResult
    public mutating func applyIconsInOrder(_ icons: [DisplayIcon], toChapters ids: Set<Chapter.ID>) -> Int {
        var remaining = icons[...]
        var applied = 0
        for index in chapters.indices where ids.contains(chapters[index].id) {
            guard let icon = remaining.popFirst() else { break }
            chapters[index].setIcon(icon)
            applied += 1
        }
        return applied
    }

    /// Deals `icons` in random order to the chapters in `ids`, avoiding repeats while possible.
    public mutating func dealIcons(
        _ icons: [DisplayIcon],
        toChapters ids: Set<Chapter.ID>,
        using generator: inout some RandomNumberGenerator
    ) {
        guard !icons.isEmpty else { return }
        var deck: [DisplayIcon] = []
        for index in chapters.indices where ids.contains(chapters[index].id) {
            if deck.isEmpty { deck = icons.shuffled(using: &generator) }
            chapters[index].setIcon(deck.removeLast())
        }
    }

    /// Keys follow the position ("00", "01", …); automatic overlay labels follow it too ("1", "2", …,
    /// or empty when track numbers are hidden). Custom, non-numeric labels are kept.
    /// A shuffle range is resized to the new chapter count.
    mutating func renumberChapters() {
        let showsNumbers = !hidesTrackNumbers
        for index in chapters.indices {
            chapters[index].renumber(position: index, showsNumber: showsNumbers)
        }
        if isShuffled {
            base.setValue(shuffleRange, at: ["content", "config", "shuffle"])
        }
    }

    mutating func setContentValue(_ value: JSONValue?, at path: [String]) {
        base.setValue(value, at: ["content"] + path)
    }

    mutating func setMetadataValue(_ value: JSONValue?, forKey key: String) {
        base.setValue(value, at: ["metadata", key])
    }

    /// Copies display and stream URLs from the `playable=true` variant of the same card.
    public mutating func attachMedia(from playable: Card) {
        for (chapterIndex, playableChapter) in playable.chapters.enumerated()
        where chapters.indices.contains(chapterIndex) {
            chapters[chapterIndex].iconURL = playableChapter.iconReference.flatMap(Self.webURL)
            for (trackIndex, playableTrack) in playableChapter.tracks.enumerated()
            where chapters[chapterIndex].tracks.indices.contains(trackIndex) {
                chapters[chapterIndex].tracks[trackIndex].iconURL = playableTrack.iconReference.flatMap(Self.webURL)
                chapters[chapterIndex].tracks[trackIndex].streamURL = playableTrack.trackURL.flatMap(Self.webURL)
            }
        }
    }

    private static func webURL(_ string: String) -> URL? {
        guard string.hasPrefix("https://") || string.hasPrefix("http://") else { return nil }
        return URL(string: string)
    }
}

public struct Chapter: Sendable, Identifiable {
    /// Local identity for UI lists; not part of the card.
    public let id = UUID()
    var fields: [String: JSONValue]
    public var tracks: [Track]
    /// Display URL of the 16×16 icon (from the playable variant); local only.
    public var iconURL: URL?

    init(json: [String: JSONValue]) {
        tracks = (json["tracks"]?.arrayValue ?? []).compactMap { $0.objectValue.map(Track.init(json:)) }
        fields = json
        fields["tracks"] = nil
    }

    /// A single-track chapter for freshly uploaded audio. Keys and labels are set by renumbering.
    init(uploaded audio: TranscodedAudio, title: String) {
        var track: [String: JSONValue] = [
            "key": .string("01"),
            "title": .string(title),
            "trackUrl": .string(audio.trackURL),
            "type": .string("audio"),
            "format": .string(audio.format ?? ""),
            "duration": .number(audio.duration),
            "fileSize": .number(audio.fileSize),
            "display": .object([:]),
        ]
        if let channels = audio.channels { track["channels"] = .string(channels) }
        self.init(json: [
            "title": .string(title),
            "duration": .number(audio.duration),
            "fileSize": .number(audio.fileSize),
            "display": .object([:]),
            "tracks": .array([.object(track)]),
        ])
    }

    var json: [String: JSONValue] {
        var result = fields
        result["tracks"] = .array(tracks.map { .object($0.json) })
        return result
    }

    public var title: String {
        get { fields["title"]?.stringValue ?? "" }
        set { fields["title"] = .string(newValue) }
    }

    /// `display.icon16x16`: `yoto:#<mediaId>`, or a URL in the playable variant.
    public var iconReference: String? { fields.value(at: ["display", "icon16x16"])?.stringValue }

    public var duration: TimeInterval {
        fields["duration"]?.numberValue ?? tracks.reduce(0) { $0 + $1.duration }
    }

    public var displayIconURL: URL? { iconURL ?? tracks.first?.iconURL }

    /// Signed audio URL of the main (longest) track, or the stream URL itself for stream tracks.
    public var previewURL: URL? {
        guard let track = tracks.max(by: { $0.duration < $1.duration }) ?? tracks.first else { return nil }
        if track.isStream { return track.trackURL.flatMap(URL.init(string:)) }
        return track.streamURL
    }

    public var isStream: Bool { tracks.contains(where: \.isStream) }

    mutating func setIcon(_ icon: DisplayIcon) {
        fields.setValue(.string(icon.reference), at: ["display", "icon16x16"])
        iconURL = icon.url
        for index in tracks.indices {
            tracks[index].fields.setValue(.string(icon.reference), at: ["display", "icon16x16"])
            tracks[index].iconURL = icon.url
        }
    }

    mutating func renumber(position: Int, showsNumber: Bool = true) {
        fields["key"] = .string(String(format: "%02d", position))
        let label = showsNumber ? String(position + 1) : ""
        if Self.isAutomaticLabel(fields["overlayLabel"]) {
            fields["overlayLabel"] = .string(label)
        }
        for index in tracks.indices where Self.isAutomaticLabel(tracks[index].fields["overlayLabel"]) {
            tracks[index].fields["overlayLabel"] = .string(label)
        }
    }

    /// Missing, empty or numeric labels are managed by the library; anything else is the user's.
    private static func isAutomaticLabel(_ value: JSONValue?) -> Bool {
        guard let value else { return true }
        guard let label = value.stringValue else { return false }
        return label.allSatisfy(\.isNumber)
    }
}

public struct Track: Sendable, Identifiable {
    public let id = UUID()
    var fields: [String: JSONValue]
    public var iconURL: URL?
    /// Signed, short-lived audio URL (from the playable variant); local only.
    public var streamURL: URL?

    init(json: [String: JSONValue]) {
        fields = json
    }

    var json: [String: JSONValue] { fields }

    public var title: String {
        get { fields["title"]?.stringValue ?? "" }
        set { fields["title"] = .string(newValue) }
    }

    public var duration: TimeInterval { fields["duration"]?.numberValue ?? 0 }

    public var fileSize: Double { fields["fileSize"]?.numberValue ?? 0 }

    public var iconReference: String? { fields.value(at: ["display", "icon16x16"])?.stringValue }

    /// `trackUrl`: `yoto:#<sha256>`, a stream URL, or a signed URL in the playable variant.
    public var trackURL: String? { fields["trackUrl"]?.stringValue }

    public var isStream: Bool { fields["type"]?.stringValue == "stream" }
}

struct CardEnvelope: Decodable {
    let card: [String: JSONValue]
}
