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
            var fields = original.fields
            fields["title"] = .string(track.title.isEmpty ? original.title : track.title)
            fields["duration"] = .number(track.duration)
            fields["fileSize"] = .number(track.fileSize)
            if let icon = track.iconReference { fields.setValue(.string(icon), at: ["display", "icon16x16"]) }
            fields["tracks"] = .array([.object(track.json)])
            var chapter = Chapter(json: fields)
            chapter.iconURL = track.iconURL ?? original.iconURL
            chapter.tracks[0].iconURL = track.iconURL
            chapter.tracks[0].streamURL = track.streamURL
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
        let copies = others.map { other -> Chapter in
            var copy = Chapter(json: other.json)
            copy.iconURL = other.iconURL
            for (index, track) in other.tracks.enumerated() where copy.tracks.indices.contains(index) {
                copy.tracks[index].iconURL = track.iconURL
                copy.tracks[index].streamURL = track.streamURL
            }
            return copy
        }
        chapters += copies
        renumberChapters()
        return copies.map(\.id)
    }
}
