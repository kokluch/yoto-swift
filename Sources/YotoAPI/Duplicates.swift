import Foundation

extension Card {
    /// Identity of each chapter's audio: its tracks' URLs (`yoto:#<sha256>` for uploads), joined.
    /// Chapters without tracks are left out.
    public var chapterFingerprints: [String] {
        chapters.compactMap(\.fingerprint)
    }

    /// Chapters whose audio already appears earlier in the playlist.
    public var duplicateChapterIDs: [Chapter.ID] {
        var seen: Set<String> = []
        return chapters.compactMap { chapter in
            guard let fingerprint = chapter.fingerprint else { return nil }
            return seen.insert(fingerprint).inserted ? nil : chapter.id
        }
    }

    /// Removes repeated chapters, keeping the first of each. Returns how many went.
    @discardableResult
    public mutating func removeDuplicateChapters() -> Int {
        let duplicates = Set(duplicateChapterIDs)
        removeChapters(ids: duplicates)
        return duplicates.count
    }
}

extension Chapter {
    var fingerprint: String? {
        let urls = tracks.compactMap(\.trackURL)
        return urls.isEmpty ? nil : urls.joined(separator: "+")
    }
}

/// Finds playlists that are probably the same: mostly the same audio, or the same title
/// once "Copy of" and numbering are ignored.
public enum DuplicateFinder {
    /// Share of the smaller playlist's audio found in the other one.
    public static let audioOverlapThreshold = 0.8

    /// Groups of card IDs (each with at least two), largest first, then by first card ID.
    public static func clusters(titles: [String: String], fingerprints: [String: [String]]) -> [[String]] {
        let ids = Set(titles.keys).union(fingerprints.keys).sorted()
        var parent = Dictionary(uniqueKeysWithValues: ids.map { ($0, $0) })
        func root(_ id: String) -> String {
            var id = id
            while let next = parent[id], next != id { id = next }
            return id
        }
        func join(_ a: String, _ b: String) {
            let (rootA, rootB) = (root(a), root(b))
            if rootA != rootB { parent[max(rootA, rootB)] = min(rootA, rootB) }
        }

        var byTitle: [String: String] = [:]
        for id in ids {
            guard let title = titles[id].map(normalizedTitle), !title.isEmpty else { continue }
            if let other = byTitle[title] { join(id, other) } else { byTitle[title] = id }
        }

        let audio = ids.compactMap { id in fingerprints[id].map { (id, Set($0)) } }.filter { !$0.1.isEmpty }
        for (index, (id, set)) in audio.enumerated() {
            for (other, otherSet) in audio[(index + 1)...] {
                let shared = set.intersection(otherSet).count
                if Double(shared) / Double(min(set.count, otherSet.count)) >= audioOverlapThreshold {
                    join(id, other)
                }
            }
        }

        let groups = Dictionary(grouping: ids, by: root).values.filter { $0.count > 1 }.map { $0.sorted() }
        return groups.sorted { ($0.count, $1[0]) > ($1.count, $0[0]) }
    }

    /// "Copy of Bluey (2)" → "bluey".
    static func normalizedTitle(_ title: String) -> String {
        var text = title.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
        text = text.replacing(/^(copy of|copie de)\s+/, with: "")
        text = text.replacing(/\s*(\(\d+\)|\bcopy\b|\bcopie\b)\s*$/, with: "")
        return text.trimmingCharacters(in: .whitespacesAndNewlines.union(.punctuationCharacters))
    }
}
