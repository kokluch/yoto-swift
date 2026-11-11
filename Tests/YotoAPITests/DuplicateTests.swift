import Foundation
import Testing
@testable import YotoAPI

struct DuplicateTests {
    private func card(_ shas: [String]) -> Card {
        var card = Card.newPlaylist(title: "Test")
        _ = card.appendTracks(shas.map { (audio: TranscodedAudio(sha256: $0, duration: 10, fileSize: 1), title: $0) })
        return card
    }

    @Test func findsAndRemovesRepeatedChapters() {
        var card = card(["a", "b", "a", "c", "b"])
        #expect(card.duplicateChapterIDs.count == 2)

        #expect(card.removeDuplicateChapters() == 2)
        #expect(card.chapters.map(\.title) == ["a", "b", "c"])
        #expect(card.chapterFingerprints == ["yoto:#a", "yoto:#b", "yoto:#c"])
    }

    @Test func clustersPlaylistsWithMostlyTheSameAudio() {
        let clusters = DuplicateFinder.clusters(
            titles: ["1": "Contes", "2": "Contes du soir", "3": "Musique", "4": "Autre"],
            fingerprints: [
                "1": ["a", "b", "c", "d", "e"],
                "2": ["a", "b", "c", "d"],   // all of its audio is in 1
                "3": ["a", "x", "y", "z"],   // one shared track is not enough
                "4": [],
            ]
        )
        #expect(clusters == [["1", "2"]])
    }

    @Test func clustersCopiesByTitle() {
        let clusters = DuplicateFinder.clusters(
            titles: ["1": "Bluey", "2": "Copy of Bluey", "3": "Bluey (2)", "4": "Histoires 1", "5": "Histoires 2"],
            fingerprints: [:]
        )
        #expect(clusters == [["1", "2", "3"]])
    }

    @Test func readsTheUpdateDateOfListedPlaylists() throws {
        let json = #"{"cards":[{"cardId":"a","title":"A","updatedAt":"2026-09-05T07:09:13.700Z"},{"cardId":"b","title":"B","createdAt":"2026-01-02T03:04:05Z"},{"cardId":"c","title":"C"}]}"#
        let cards = try JSONDecoder().decode(MyContentResponse.self, from: Data(json.utf8)).cards
        #expect(cards[0].updatedAt == Date(timeIntervalSince1970: 1_788_592_153.7))
        #expect(cards[1].updatedAt != nil)
        #expect(cards[2].updatedAt == nil)
    }
}

struct CardSoundTests {
    private func card(_ shas: [String]) -> Card {
        var card = Card.newPlaylist(title: "Test")
        card.appendTracks(shas.map { (audio: TranscodedAudio(sha256: $0, duration: 120, fileSize: 1000), title: $0) })
        return card
    }

    @Test func addsIntroAndOutroChapters() {
        var card = card(["a", "b"])
        card.insertTracks([(audio: TranscodedAudio(sha256: "intro", duration: 2, fileSize: 10), title: "Intro")], at: 0)
        card.appendTracks([(audio: TranscodedAudio(sha256: "outro", duration: 2, fileSize: 10), title: "Outro")])
        #expect(card.chapters.map(\.title) == ["Intro", "a", "b", "Outro"])
    }

    @Test func prependsATransitionToEveryChapterOnce() {
        var card = card(["a", "b", "c"])
        let chime = TranscodedAudio(sha256: "chime", duration: 2, fileSize: 10)

        #expect(card.prependTrack(chime, title: "Chime") == 3)
        #expect(card.prependTrack(chime, title: "Chime") == 0)
        #expect(card.chapters.count == 3)
        #expect(card.chapters[0].tracks.map(\.trackURL) == ["yoto:#chime", "yoto:#a"])
        #expect(card.chapters[0].duration == 122)
        let keys = card.chapters[0].tracks.compactMap { $0.fields["key"]?.stringValue }
        #expect(keys == ["01", "02"])
        #expect(card.chapterFingerprints.first == "yoto:#chime+yoto:#a")

        #expect(card.transitionTrackURLs == ["yoto:#chime"])
        #expect(card.removeTransitionTracks() == 3)
        #expect(card.chapters[0].tracks.map(\.trackURL) == ["yoto:#a"])
        #expect(card.chapters[0].duration == 120)
    }
}
