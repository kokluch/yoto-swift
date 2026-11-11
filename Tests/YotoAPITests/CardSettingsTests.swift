import Foundation
import Testing
@testable import YotoAPI

struct CardSettingsTests {
    @Test func playFromStartUsesResumeTimeout() throws {
        var card = try CardFixtures.card()
        #expect(!card.playsFromStart)

        card.playsFromStart = true
        #expect(card.json.value(at: ["content", "config", "resumeTimeout"]) == .number(0))
        #expect(card.playsFromStart)

        card.playsFromStart = false
        #expect(card.json.value(at: ["content", "config", "resumeTimeout"]) == .number(2_592_000))
    }

    @Test func shuffleCoversEveryChapterAndFollowsEdits() throws {
        var card = try CardFixtures.card()
        card.isShuffled = true
        #expect(card.json.value(at: ["content", "config", "shuffle"]) == .array([.object([
            "start": .number(0), "end": .number(2), "limit": .number(3),
        ])]))

        card.removeChapters(atOffsets: [0])
        #expect(card.json.value(at: ["content", "config", "shuffle"])?.arrayValue?.first?.objectValue?["limit"] == .number(2))

        card.isShuffled = false
        #expect(card.json.value(at: ["content", "config", "shuffle"]) == nil)
        // Other config fields are untouched.
        #expect(card.json.value(at: ["content", "config", "onlineOnly"]) == .bool(false))
    }

    @Test func hidingNumbersClearsAutomaticLabelsOnly() throws {
        var card = try CardFixtures.card()
        card.hidesTrackNumbers = true

        #expect(card.json.value(at: ["content", "editSettings", "autoOverlayLabels"]) == .string("disabled"))
        #expect(card.chapters.map { $0.fields["overlayLabel"] } == [.string(""), .string(""), .string("★")])

        card.hidesTrackNumbers = false
        #expect(card.json.value(at: ["content", "editSettings", "autoOverlayLabels"]) == nil)
        #expect(card.chapters.map { $0.fields["overlayLabel"] } == [.string("1"), .string("2"), .string("★")])
    }

    @Test func endOfTrackDefaultsToNext() throws {
        var card = try CardFixtures.card()
        #expect(card.endOfTrack == .next)

        card.endOfTrack = .repeat
        #expect(card.json.value(at: ["content", "config", "autoadvance"]) == .string("repeat"))

        card.endOfTrack = .next
        #expect(card.json.value(at: ["content", "config", "autoadvance"]) == nil)
    }

    @Test func detailsWriteMetadata() throws {
        var card = try CardFixtures.card()
        card.category = .stories
        card.minAge = 3
        card.maxAge = 7
        card.languages = ["fr"]
        card.author = "Sergueï Prokofiev"
        card.readBy = "Michel Galabru"

        let metadata = try #require(card.json["metadata"]?.objectValue)
        #expect(metadata["category"] == .string("stories"))
        #expect(metadata["minAge"] == .number(3))
        #expect(metadata["maxAge"] == .number(7))
        #expect(metadata["languages"] == .array([.string("fr")]))
        #expect(metadata["author"] == .string("Sergueï Prokofiev"))
        #expect(metadata["readBy"] == .string("Michel Galabru"))

        card.category = .none
        card.minAge = nil
        card.author = ""
        #expect(card.json.value(at: ["metadata", "category"]) == nil)
        #expect(card.json.value(at: ["metadata", "minAge"]) == nil)
        #expect(card.json.value(at: ["metadata", "author"]) == nil)
        #expect(card.json.value(at: ["metadata", "cover"]) != nil)
    }
}

struct CardDetailsTests {
    @Test func editsGenresCopyrightAndOnlineOnly() throws {
        var card = try CardFixtures.card()
        #expect(card.genres.isEmpty)
        #expect(!card.isOnlineOnly)

        card.genres = ["Conte", " ", " Musique "]
        card.copyright = "© Les Éditions"
        card.isOnlineOnly = true

        #expect(card.genres == ["Conte", "Musique"])
        #expect(card.json.value(at: ["metadata", "genres"]) == .array([.string("Conte"), .string("Musique")]))
        #expect(card.copyright == "© Les Éditions")
        #expect(card.json.value(at: ["content", "config", "onlineOnly"]) == .bool(true))

        card.genres = []
        card.copyright = ""
        #expect(card.json.value(at: ["metadata", "genres"]) == nil)
        #expect(card.json.value(at: ["metadata", "copyright"]) == nil)
    }
}
