import Foundation

/// A full MYO card (GET /content/{cardId}), as typed Swift values that lose nothing.
///
/// Yoto replaces the whole card on update and sends fields it doesn't document, so every
/// level keeps the fields this library doesn't model and writes them back unchanged
/// (see FieldCoding.swift). Equality compares what would be sent to Yoto: local values
/// (list identities, preview URLs) are left out.
public struct Card: Sendable, Hashable, Identifiable {
    /// `nil` until the card exists on Yoto.
    var storedCardId: String?
    public var title: String = ""
    public var chapters: [Chapter] = []
    /// Everything in `content` but the chapters (kept in `chapters`).
    var content = CardContent()
    var metadata = CardMetadata()
    var unknown = UnknownFields()

    enum CodingKeys: String, CodingKey, CaseIterable {
        case title, content, metadata
        case storedCardId = "cardId"
    }

    /// An empty, not yet created playlist.
    public static func newPlaylist(title: String) -> Card {
        Card(
            title: title,
            content: CardContent(playbackType: "linear", config: CardConfig(onlineOnly: false)),
            metadata: CardMetadata(media: CardMedia())
        )
    }

    public var id: String { cardId }

    /// Empty until the card exists on Yoto.
    public var cardId: String { storedCardId ?? "" }

    /// True until the card has been created on Yoto.
    public var isNew: Bool { cardId.isEmpty }

    /// The same content as a playlist that does not exist on Yoto yet (for imports).
    public func asNewPlaylist() -> Card {
        var copy = self
        copy.storedCardId = nil
        return copy
    }

    /// `metadata.description`; removed when emptied.
    public var summary: String {
        get { metadata.description ?? "" }
        set { metadata.description = newValue.isEmpty ? nil : newValue }
    }

    public var coverURL: URL? {
        get { metadata.cover?.imageL.flatMap(URL.init(string:)) }
        set {
            var cover = metadata.cover ?? CardCover()
            cover.imageL = newValue?.absoluteString
            metadata.cover = cover
        }
    }

    public var totalDuration: TimeInterval {
        chapters.reduce(0) { $0 + $1.duration }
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

extension Card: Codable {
    public init(from decoder: any Decoder) throws {
        var fields = try FieldReader(decoder, keyedBy: CodingKeys.self)
        storedCardId = fields.string(.storedCardId)
        title = fields.string(.title) ?? ""
        content = try fields.require(CardContent.self, .content) ?? CardContent()
        metadata = try fields.require(CardMetadata.self, .metadata) ?? CardMetadata()
        unknown = fields.unknown
        chapters = content.chapters
        content.chapters = []
    }

    /// The whole card, as stored or exported (server-managed fields included).
    public func encode(to encoder: any Encoder) throws {
        var fields = FieldWriter(encoder, keyedBy: CodingKeys.self)
        try fields.write(storedCardId, .storedCardId)
        try fields.write(title, .title)
        try fields.write(contentToSend, .content)
        try fields.write(metadataToSend, .metadata)
        try fields.finish(with: unknown)
    }

    var contentToSend: CardContent {
        var content = content
        content.chapters = chapters
        return content
    }

    /// With the media totals recomputed from the tracks.
    var metadataToSend: CardMetadata {
        var metadata = metadata
        if metadata.media != nil {
            let tracks = chapters.flatMap(\.tracks)
            metadata.media?.duration = tracks.reduce(0) { $0 + $1.duration }
            metadata.media?.fileSize = tracks.reduce(0) { $0 + $1.fileSize }
        }
        return metadata
    }
}

/// Body for `POST /content`: only what the API accepts; server-managed fields (owner, dates,
/// share links) are left out, and so is the card ID when creating a card.
struct CardUpdate: Encodable {
    let card: Card
    var includesCardId = true

    func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: Card.CodingKeys.self)
        if includesCardId { try container.encodeIfPresent(card.storedCardId, forKey: .storedCardId) }
        try container.encode(card.title, forKey: .title)
        try container.encode(card.contentToSend, forKey: .content)
        try container.encode(card.metadataToSend, forKey: .metadata)
    }
}

struct CardEnvelope: Decodable {
    let card: Card
}

// MARK: - Editing

extension Card {
    /// Appends a track played from a URL (radio, live stream, podcast episode). Returns its chapter ID.
    @discardableResult
    public mutating func appendStream(title: String, url: URL, format: String) -> Chapter.ID {
        let track = Track(
            key: "01",
            title: title,
            trackURL: url.absoluteString,
            type: "stream",
            format: format,
            recordedDuration: 0,
            recordedFileSize: 0,
            display: Display()
        )
        let chapter = Chapter(title: title, display: Display(), tracks: [track])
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
            let range = shuffleRange
            content.updateConfig { $0.shuffle = [range] }
        }
    }
}

extension Card {
    /// An empty card, e.g. a placeholder until the real one is loaded.
    public static let empty = Card()
}
