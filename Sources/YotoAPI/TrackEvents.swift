import Foundation

/// What a chapter does once it has finished, overriding the playlist's `autoadvance`
/// (a track's `events.onEnd.cmd`, see yoto.dev's card content schema).
///
/// `goto` also exists, but its `params` are not documented, so it is not offered here.
public enum TrackEndCommand: String, Sendable, CaseIterable {
    case stop
    case `repeat`
}

extension Card {
    /// The end command of a chapter: the one on its last track, since that's where it ends.
    public func endCommand(of chapterID: Chapter.ID) -> TrackEndCommand? {
        guard let chapter = chapters.first(where: { $0.id == chapterID }), let last = chapter.tracks.last else { return nil }
        return last.events?.onEnd?.cmd.flatMap(TrackEndCommand.init(rawValue:))
    }

    /// Sets (or with nil, removes) what happens after these chapters, leaving other events untouched.
    public mutating func setEndCommand(_ command: TrackEndCommand?, forChapters ids: Set<Chapter.ID>) {
        for index in chapters.indices where ids.contains(chapters[index].id) && !chapters[index].tracks.isEmpty {
            let last = chapters[index].tracks.count - 1
            var events = chapters[index].tracks[last].events ?? TrackEvents()
            events.onEnd = command.map { EventCommand(cmd: $0.rawValue) }
            chapters[index].tracks[last].events = events.isEmpty ? nil : events
        }
    }
}
