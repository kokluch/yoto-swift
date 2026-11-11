import Foundation

/// A 16×16 icon from Yoto's public library or the user's own uploads.
public struct DisplayIcon: Decodable, Sendable, Identifiable, Hashable {
    public let mediaId: String
    public let title: String?
    public let tags: [String]
    public let url: URL?
    public let isPublic: Bool

    public var id: String { mediaId }

    /// Value stored in `display.icon16x16`.
    public var reference: String { "yoto:#\(mediaId)" }

    /// "MYO Default Icon", which Yoto puts on tracks uploaded without one: not a real icon.
    public static let myoDefaultMediaID = "aUm9i3ex3qqAMYBv-i-O-pYMKuMJGICtR3Vhf289u2Q"

    /// True for an empty reference or Yoto's default icon.
    public static func isPlaceholder(_ reference: String?) -> Bool {
        guard let reference, !reference.isEmpty else { return true }
        return reference == "yoto:#\(myoDefaultMediaID)"
    }

    public init(mediaId: String, title: String? = nil, tags: [String] = [], url: URL? = nil, isPublic: Bool = true) {
        self.mediaId = mediaId
        self.title = title
        self.tags = tags
        self.url = url
        self.isPublic = isPublic
    }

    private enum CodingKeys: String, CodingKey {
        case mediaId, title, publicTags, url
        case isPublic = "public"
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        mediaId = try container.decode(String.self, forKey: .mediaId)
        title = try container.decodeIfPresent(String.self, forKey: .title)
        tags = try container.decodeIfPresent([String].self, forKey: .publicTags) ?? []
        // A re-uploaded icon comes back with `"url": {}`.
        url = (try? container.decodeIfPresent(String.self, forKey: .url)).flatMap { $0.flatMap(URL.init(string:)) }
        isPublic = try container.decodeIfPresent(Bool.self, forKey: .isPublic) ?? false
    }
}

struct DisplayIconsResponse: Decodable {
    let displayIcons: [DisplayIcon]
}

struct UploadedIconResponse: Decodable {
    let displayIcon: DisplayIcon
}

extension IconCatalog {
    /// Same catalog with extra user icons (newest first), e.g. right after an upload.
    public func adding(userIcons newIcons: [DisplayIcon]) -> IconCatalog {
        let newIDs = Set(newIcons.map(\.mediaId))
        return IconCatalog(publicIcons: publicIcons, userIcons: newIcons + userIcons.filter { !newIDs.contains($0.mediaId) })
    }
}

/// Searchable set of icons (user icons first, then Yoto's public ones).
public struct IconCatalog: Sendable {
    public let publicIcons: [DisplayIcon]
    public let userIcons: [DisplayIcon]
    private let byID: [String: DisplayIcon]

    private static let stopWords: Set<String> = [
        "the", "and", "of", "with", "for", "to", "in", "on", "an", "a",
        "chapter", "track", "part", "icon", "px", "yoto", "numbers", "number",
    ]

    public init(publicIcons: [DisplayIcon], userIcons: [DisplayIcon]) {
        self.publicIcons = publicIcons
        self.userIcons = userIcons
        byID = Dictionary((userIcons + publicIcons).map { ($0.mediaId, $0) }, uniquingKeysWith: { first, _ in first })
    }

    public func icon(id: String) -> DisplayIcon? {
        byID[id]
    }

    /// Icon whose `display.icon16x16` reference is `yoto:#<mediaId>`.
    public func icon(reference: String?) -> DisplayIcon? {
        guard let reference, reference.hasPrefix("yoto:#") else { return nil }
        return byID[String(reference.dropFirst("yoto:#".count))]
    }

    /// Icons matching every term of `query` (title words or tags), best matches first.
    public func search(_ query: String) -> [DisplayIcon] {
        let terms = Self.tokens(query)
        guard !terms.isEmpty else { return publicIcons }
        return publicIcons
            .compactMap { icon -> (DisplayIcon, Int)? in
                let keywords = Self.keywords(of: icon)
                var score = 0
                for term in terms {
                    if keywords.contains(term) {
                        score += 3
                    } else if keywords.contains(where: { $0.hasPrefix(term) }) {
                        score += 1
                    } else {
                        return nil
                    }
                }
                return (icon, score)
            }
            .sorted { $0.1 > $1.1 }
            .map(\.0)
    }

    /// Icons whose keywords appear in `title`, best first. Matching is on English keywords.
    public func suggestions(forTitle title: String, limit: Int = 12) -> [DisplayIcon] {
        let words = Set(Self.tokens(title).filter { !Self.stopWords.contains($0) && !$0.allSatisfy(\.isNumber) })
        guard !words.isEmpty else { return [] }
        return publicIcons
            .compactMap { icon -> (DisplayIcon, Int)? in
                let matches = Self.keywords(of: icon).intersection(words)
                guard !matches.isEmpty else { return nil }
                return (icon, matches.reduce(0) { $0 + $1.count })
            }
            .sorted { $0.1 > $1.1 }
            .prefix(limit)
            .map(\.0)
    }

    /// Public icon showing `number` (Yoto ships 1 to 30, tagged "numbers").
    public func numberIcon(_ number: Int) -> DisplayIcon? {
        publicIcons.first { $0.tags.contains("numbers") && $0.tags.contains(String(number)) }
    }

    static func keywords(of icon: DisplayIcon) -> Set<String> {
        Set(tokens(icon.title ?? "") + icon.tags.flatMap(tokens))
    }

    /// Lowercased, accent-folded words of at least two letters (or any number).
    static func tokens(_ text: String) -> [String] {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
            .split { !$0.isLetter && !$0.isNumber }
            .map(String.init)
            .filter { $0.count >= 2 || $0.allSatisfy(\.isNumber) }
    }
}
