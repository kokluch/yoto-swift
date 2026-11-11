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
        return last.fields.value(at: ["events", "onEnd", "cmd"])?.stringValue.flatMap(TrackEndCommand.init(rawValue:))
    }

    /// Sets (or with nil, removes) what happens after these chapters, leaving other events untouched.
    public mutating func setEndCommand(_ command: TrackEndCommand?, forChapters ids: Set<Chapter.ID>) {
        for index in chapters.indices where ids.contains(chapters[index].id) && !chapters[index].tracks.isEmpty {
            let last = chapters[index].tracks.count - 1
            var events = chapters[index].tracks[last].fields["events"]?.objectValue ?? [:]
            if let command {
                events["onEnd"] = .object(["cmd": .string(command.rawValue)])
            } else {
                events["onEnd"] = nil
            }
            chapters[index].tracks[last].fields["events"] = events.isEmpty ? nil : .object(events)
        }
    }
}
