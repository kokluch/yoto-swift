import Foundation

/// A family library group ("folder") shown in the Yoto app.
public struct LibraryGroup: Decodable, Sendable, Identifiable, Hashable {
    public let id: String
    public var name: String
    public let imageId: String?
    public let imageURL: URL?
    /// Card IDs in the group, in order.
    public var cardIds: [String]

    /// Group picture used when none is chosen.
    public static let defaultImageID = "fp-cards"

    private enum CodingKeys: String, CodingKey {
        case id, name, imageId, items
        case imageURL = "imageUrl"
    }

    private struct Item: Decodable {
        let contentId: String
    }

    public init(id: String, name: String, imageId: String? = nil, imageURL: URL? = nil, cardIds: [String] = []) {
        self.id = id
        self.name = name
        self.imageId = imageId
        self.imageURL = imageURL
        self.cardIds = cardIds
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(String.self, forKey: .id)
        name = try container.decodeIfPresent(String.self, forKey: .name) ?? ""
        imageId = try container.decodeIfPresent(String.self, forKey: .imageId)
        imageURL = (try? container.decodeIfPresent(String.self, forKey: .imageURL)).flatMap { $0.flatMap(URL.init(string:)) }
        cardIds = (try container.decodeIfPresent([Item].self, forKey: .items) ?? []).map(\.contentId)
    }

    /// Body for creating or updating the group.
    var body: Body {
        Body(name: name, imageId: imageId ?? Self.defaultImageID, items: cardIds.map(Body.Item.init(contentId:)))
    }

    struct Body: Encodable {
        struct Item: Encodable { let contentId: String }
        let name: String
        let imageId: String
        let items: [Item]
    }
}

/// A card in the family library: bought, free, shared with the family, or MYO.
public struct FamilyCard: Sendable, Identifiable, Hashable {
    public enum Source: String, Sendable, CaseIterable {
        case physical = "physical-add"
        case shared = "sharetoken-add"
        case free = "free-content-add"
        case myo = "myo-content-add"
        case added = "user-add"
        case other
    }

    public let cardId: String
    public let title: String
    public let coverURL: URL?
    public let source: Source

    public var id: String { cardId }

    public init(cardId: String, title: String, coverURL: URL? = nil, source: Source = .other) {
        self.cardId = cardId
        self.title = title
        self.coverURL = coverURL
        self.source = source
    }

}

extension FamilyCard: Decodable {
    private enum CodingKeys: String, CodingKey { case cardId, reason, card }

    /// The card inside a library entry; only what is shown is read (display data, tolerant).
    private struct Summary: Decodable {
        private enum CodingKeys: String, CodingKey { case title, metadata, content }
        private struct Holder: Decodable { let cover: Cover? }
        private struct Cover: Decodable { let imageL: String? }

        let title: String?
        let coverURL: URL?

        init(from decoder: any Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            title = try? container.decodeIfPresent(String.self, forKey: .title)
            let cover = (try? container.decodeIfPresent(Holder.self, forKey: .metadata))?.cover?.imageL
                ?? (try? container.decodeIfPresent(Holder.self, forKey: .content))?.cover?.imageL
            coverURL = cover.flatMap(URL.init(string:))
        }
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        cardId = try container.decode(String.self, forKey: .cardId)
        let card = try? container.decodeIfPresent(Summary.self, forKey: .card)
        title = card?.title ?? ""
        coverURL = card?.coverURL
        source = (try? container.decodeIfPresent(String.self, forKey: .reason)).flatMap { $0.flatMap(Source.init(rawValue:)) } ?? .other
    }
}

/// Decodes list entries one by one: an entry that doesn't fit is skipped, not the whole list.
struct Lossy<Value: Decodable>: Decodable {
    let value: Value?

    init(from decoder: any Decoder) throws {
        value = try? Value(from: decoder)
    }
}

/// What could be improved in a playlist, as shown in the library's "Improve" filters.
public struct CardHealth: Sendable, Equatable {
    public let missingIcons: Int
    public let messyTitles: Int
    public let hasCover: Bool
    /// Audio identity of each chapter, to find duplicate playlists.
    public let fingerprints: [String]
    /// Chapters repeating audio found earlier in the same playlist.
    public let duplicateChapters: Int

    public init(missingIcons: Int, messyTitles: Int, hasCover: Bool, fingerprints: [String] = [], duplicateChapters: Int = 0) {
        self.missingIcons = missingIcons
        self.messyTitles = messyTitles
        self.hasCover = hasCover
        self.fingerprints = fingerprints
        self.duplicateChapters = duplicateChapters
    }

    public init(card: Card) {
        missingIcons = card.chapters.filter { ($0.iconReference ?? "").isEmpty }.count
        messyTitles = card.chapters.filter { TitleCleaner.needsCleanup($0.title) }.count
        hasCover = card.coverURL != nil
        fingerprints = card.chapterFingerprints
        duplicateChapters = card.duplicateChapterIDs.count
    }

    public var needsIcons: Bool { missingIcons > 0 }
    public var needsTitleCleanup: Bool { messyTitles > 0 }
}

extension Card {
    /// Cleans every messy chapter title (separators, numbering, extensions, shouting).
    /// Returns how many changed.
    @discardableResult
    public mutating func cleanUpTitles() -> Int {
        var changed = 0
        for chapter in chapters where TitleCleaner.needsCleanup(chapter.title) {
            renameChapter(chapter.id, to: TitleCleaner.cleaned(chapter.title))
            changed += 1
        }
        return changed
    }

    /// Sets chapter titles in order; extra or blank lines are ignored. Returns how many changed.
    @discardableResult
    public mutating func setTitles(_ titles: [String]) -> Int {
        var changed = 0
        for (chapter, title) in zip(chapters, titles) {
            let trimmed = title.trimmingCharacters(in: .whitespaces)
            guard !trimmed.isEmpty, trimmed != chapter.title else { continue }
            renameChapter(chapter.id, to: trimmed)
            changed += 1
        }
        return changed
    }
}
