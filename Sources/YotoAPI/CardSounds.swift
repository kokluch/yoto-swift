import Foundation

extension Card {
    /// Inserts one chapter per uploaded file at `index` (0 for an intro). Returns the new chapter IDs.
    @discardableResult
    public mutating func insertTracks(_ items: [(audio: TranscodedAudio, title: String)], at index: Int) -> [Chapter.ID] {
        let added = items.map { Chapter(uploaded: $0.audio, title: $0.title) }
        chapters.insert(contentsOf: added, at: min(max(index, 0), chapters.endIndex))
        renumberChapters()
        return added.map(\.id)
    }

    /// Plays `audio` at the start of every audio chapter (a transition sound), as the chapter's
    /// first track, so the chapter list stays the same. Chapters that already start with it are skipped.
    /// Returns how many chapters changed.
    @discardableResult
    public mutating func prependTrack(_ audio: TranscodedAudio, title: String) -> Int {
        var changed = 0
        for index in chapters.indices where !chapters[index].isStream && !chapters[index].tracks.isEmpty {
            guard chapters[index].tracks.first?.trackURL != audio.trackURL else { continue }
            chapters[index].prepend(Chapter.track(uploaded: audio, title: title))
            changed += 1
        }
        return changed
    }

    /// Short first tracks repeated at the start of several chapters: transition sounds.
    public var transitionTrackURLs: Set<String> {
        let leading = chapters.compactMap { chapter -> String? in
            guard chapter.tracks.count > 1, let first = chapter.tracks.first, first.duration < Chapter.transitionMaxDuration
            else { return nil }
            return first.trackURL
        }
        return Set(Dictionary(grouping: leading, by: { $0 }).filter { $0.value.count >= 2 }.keys)
    }

    /// Removes the transition sounds found by `transitionTrackURLs`. Returns how many went.
    @discardableResult
    public mutating func removeTransitionTracks() -> Int {
        let urls = transitionTrackURLs
        var removed = 0
        for index in chapters.indices {
            guard chapters[index].tracks.count > 1, let first = chapters[index].tracks.first?.trackURL, urls.contains(first)
            else { continue }
            chapters[index].removeFirstTrack()
            removed += 1
        }
        return removed
    }
}

extension Chapter {
    static let transitionMaxDuration: TimeInterval = 6

    static func track(uploaded audio: TranscodedAudio, title: String) -> Track {
        var fields: [String: JSONValue] = [
            "key": .string("01"),
            "title": .string(title),
            "trackUrl": .string(audio.trackURL),
            "type": .string("audio"),
            "format": .string(audio.format ?? ""),
            "duration": .number(audio.duration),
            "fileSize": .number(audio.fileSize),
            "display": .object([:]),
        ]
        if let channels = audio.channels { fields["channels"] = .string(channels) }
        return Track(json: fields)
    }

    /// Adds a track before the others, with the chapter's icon and label, and updates the totals.
    mutating func prepend(_ track: Track) {
        var track = track
        if let icon = iconReference { track.fields.setValue(.string(icon), at: ["display", "icon16x16"]) }
        track.iconURL = iconURL ?? tracks.first?.iconURL
        if let label = tracks.first?.fields["overlayLabel"] { track.fields["overlayLabel"] = label }
        tracks.insert(track, at: 0)
        refreshTrackKeysAndTotals()
    }

    mutating func removeFirstTrack() {
        guard tracks.count > 1 else { return }
        tracks.removeFirst()
        refreshTrackKeysAndTotals()
    }

    private mutating func refreshTrackKeysAndTotals() {
        for index in tracks.indices {
            tracks[index].fields["key"] = .string(String(format: "%02d", index + 1))
        }
        fields["duration"] = .number(tracks.reduce(0) { $0 + $1.duration })
        fields["fileSize"] = .number(tracks.reduce(0) { $0 + $1.fileSize })
    }
}
