import Foundation

/// Local copies of cards taken before each publish, so a change can always be undone.
public struct CardArchive: Sendable {
    private let directory: URL

    public init(directory: URL) {
        self.directory = directory
    }

    @discardableResult
    public func save(_ card: Card, date: Date = .now) throws -> URL {
        let folder = directory.appending(path: card.cardId, directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let fileName = date.ISO8601Format().replacingOccurrences(of: ":", with: "-") + ".json"
        let file = folder.appending(path: fileName)

        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try encoder.encode(card).write(to: file, options: .atomic)
        return file
    }

    /// Reads a saved version (or an exported `playlist.json`).
    public static func card(at file: URL) throws -> Card {
        do {
            return try JSONDecoder().decode(Card.self, from: Data(contentsOf: file))
        } catch is DecodingError {
            throw YotoAPIError.invalidResponse
        }
    }

    /// Date a version was saved, from its file name.
    public static func date(of version: URL) -> Date? {
        let stamp = version.deletingPathExtension().lastPathComponent
        // "2026-11-09T22-15-03Z" → put the time colons back.
        guard let tIndex = stamp.firstIndex(of: "T") else { return nil }
        let time = stamp[stamp.index(after: tIndex)...].replacingOccurrences(of: "-", with: ":")
        return try? Date(String(stamp[..<tIndex]) + "T" + time, strategy: .iso8601)
    }

    /// Saved versions of a card, oldest first.
    public func versions(of cardId: String) throws -> [URL] {
        let folder = directory.appending(path: cardId, directoryHint: .isDirectory)
        guard FileManager.default.fileExists(atPath: folder.path()) else { return [] }
        return try FileManager.default
            .contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)
            .filter { $0.pathExtension == "json" }
            .sorted { $0.lastPathComponent < $1.lastPathComponent }
    }
}
