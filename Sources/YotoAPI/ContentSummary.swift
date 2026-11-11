import Foundation

/// One MYO playlist as listed by `GET /content/mine`.
public struct ContentSummary: Decodable, Sendable, Identifiable, Hashable {
    public let cardId: String
    public let title: String
    public let coverURL: URL?
    /// Last change on Yoto (creation date when the API gives no update date).
    public let updatedAt: Date?

    public var id: String { cardId }

    public init(cardId: String, title: String, coverURL: URL? = nil, updatedAt: Date? = nil) {
        self.cardId = cardId
        self.title = title
        self.coverURL = coverURL
        self.updatedAt = updatedAt
    }

    private enum CodingKeys: String, CodingKey {
        case cardId, title, metadata, updatedAt, createdAt
    }

    private struct Metadata: Decodable {
        struct Cover: Decodable { let imageL: String? }
        let cover: Cover?
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        cardId = try container.decode(String.self, forKey: .cardId)
        title = try container.decodeIfPresent(String.self, forKey: .title) ?? ""
        // Display-only data: tolerate unexpected shapes instead of failing the whole list.
        let metadata = try? container.decodeIfPresent(Metadata.self, forKey: .metadata)
        coverURL = metadata?.cover?.imageL.flatMap(URL.init(string:))
        let date = (try? container.decodeIfPresent(String.self, forKey: .updatedAt))
            ?? (try? container.decodeIfPresent(String.self, forKey: .createdAt))
        updatedAt = date.flatMap(Self.parseDate)
    }
}

extension ContentSummary {
    static func parseDate(_ text: String) -> Date? {
        (try? Date(text, strategy: .iso8601.year().month().day().time(includingFractionalSeconds: true)))
            ?? (try? Date(text, strategy: .iso8601))
    }
}

struct MyContentResponse: Decodable {
    let cards: [ContentSummary]
}
