import Foundation

extension Card {
    /// Merges chapters into the first of them (in playlist order): one chapter that plays several
    /// tracks in a row. Returns the merged chapter, or nil with fewer than two chapters.
    @discardableResult
    public mutating func combineChapters(_ ids: Set<Chapter.ID>) -> Chapter.ID? {
        let indices = chapters.indices.filter { ids.contains(chapters[$0].id) }
        guard indices.count >= 2, let first = indices.first else { return nil }
        for index in indices.dropFirst() {
            chapters[first].tracks += chapters[index].tracks
        }
        chapters[first].refreshTrackKeysAndTotals()
        let merged = chapters[first].id
        let absorbed = Set(indices.dropFirst().map { chapters[$0].id })
        chapters.removeAll { absorbed.contains($0.id) }
        renumberChapters()
        return merged
    }

    /// Splits a chapter with several tracks into one chapter per track, in its place.
    @discardableResult
    public mutating func separateTracks(of id: Chapter.ID) -> [Chapter.ID] {
        guard let index = chapters.firstIndex(where: { $0.id == id }), chapters[index].tracks.count > 1 else { return [] }
        let original = chapters[index]
        let parts = original.tracks.map { track -> Chapter in
            // The chapter's other fields (display, label…) are kept on each part.
            var chapter = original.copy()
            chapter.title = track.title.isEmpty ? original.title : track.title
            if let icon = track.iconReference { chapter.display.setIcon(icon) }
            chapter.iconURL = track.iconURL ?? original.iconURL
            var part = track
            part.id = UUID()
            chapter.tracks = [part]
            chapter.refreshTrackKeysAndTotals()
            return chapter
        }
        chapters.replaceSubrange(index...index, with: parts)
        renumberChapters()
        return parts.map(\.id)
    }

    /// Adds copies of chapters from another playlist. Their audio is already on Yoto
    /// (`yoto:#<sha256>`), so nothing is uploaded again.
    @discardableResult
    public mutating func appendCopies(of others: [Chapter]) -> [Chapter.ID] {
        let copies = others.map { $0.copy() }
        chapters += copies
        renumberChapters()
        return copies.map(\.id)
    }
}
