import Foundation
import Testing
@testable import YotoAPI

struct CardCombiningTests {
    private func card(_ shas: [String]) -> Card {
        var card = Card.newPlaylist(title: "Test")
        card.appendTracks(shas.map { (audio: TranscodedAudio(sha256: $0, duration: 60, fileSize: 100), title: $0) })
        return card
    }

    @Test func combinesChaptersIntoOneWithSeveralTracks() throws {
        var card = card(["a", "b", "c", "d"])
        let ids: Set = [card.chapters[1].id, card.chapters[3].id]

        let combined = card.combineChapters(ids)
        let merged = try #require(combined)

        #expect(card.chapters.map(\.title) == ["a", "b", "c"])
        let chapter = try #require(card.chapters.first { $0.id == merged })
        #expect(chapter.tracks.compactMap(\.trackURL) == ["yoto:#b", "yoto:#d"])
        #expect(chapter.duration == 120)
        #expect(chapter.tracks.compactMap { $0.fields["key"]?.stringValue } == ["01", "02"])
        let single = card.combineChapters([card.chapters[0].id])
        #expect(single == nil)
    }

    @Test func separatesTracksBackIntoChapters() throws {
        var card = card(["a", "b", "c"])
        let combined = card.combineChapters(Set(card.chapters.map(\.id)))
        let merged = try #require(combined)

        let parts = card.separateTracks(of: merged)

        #expect(parts.count == 3)
        #expect(card.chapters.map(\.title) == ["a", "b", "c"])
        #expect(card.chapters.map { $0.tracks.count } == [1, 1, 1])
        #expect(card.chapters.compactMap { $0.fields["key"]?.stringValue } == ["00", "01", "02"])
    }

    @Test func copiesChaptersFromAnotherPlaylistWithoutUploading() {
        let source = card(["x", "y"])
        var target = card(["a"])

        let added = target.appendCopies(of: source.chapters)

        #expect(added.count == 2)
        #expect(Set(added).isDisjoint(with: Set(source.chapters.map(\.id))))
        #expect(target.chapterFingerprints == ["yoto:#a", "yoto:#x", "yoto:#y"])
        #expect(target.chapters.map(\.title) == ["a", "x", "y"])
    }
}

struct TrackEventTests {
    @Test func setsWhatHappensAfterAChapterOnItsLastTrack() throws {
        var card = Card.newPlaylist(title: "Test")
        card.appendTracks(["a", "b", "c"].map { (audio: TranscodedAudio(sha256: $0, duration: 60, fileSize: 1), title: $0) })
        let combined = card.combineChapters([card.chapters[0].id, card.chapters[1].id])
        let merged = try #require(combined)

        card.setEndCommand(.stop, forChapters: [merged])

        #expect(card.endCommand(of: merged) == .stop)
        #expect(card.chapters[0].tracks[1].fields.value(at: ["events", "onEnd"]) == .object(["cmd": .string("stop")]))
        #expect(card.chapters[0].tracks[0].fields["events"] == nil)
        #expect(card.endCommand(of: card.chapters[1].id) == nil)

        card.chapters[0].tracks[1].fields.setValue(.object(["cmd": .string("goto")]), at: ["events", "onLhb"])
        card.setEndCommand(nil, forChapters: [merged])
        #expect(card.endCommand(of: merged) == nil)
        // Other events stay.
        #expect(card.chapters[0].tracks[1].fields.value(at: ["events", "onLhb", "cmd"]) == .string("goto"))
    }
}
