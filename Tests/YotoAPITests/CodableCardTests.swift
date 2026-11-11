import Foundation
import Testing
@testable import YotoAPI

/// The typed card model must write back everything it read: Yoto replaces the whole card.
struct CodableCardTests {
    /// Fields the library doesn't model, at every level (some are real undocumented Yoto fields).
    static let cardWithUnknownFields = #"""
    {
      "cardId": "c1",
      "title": "Contes",
      "userId": "owner",
      "createdAt": "2026-01-01T00:00:00.000Z",
      "shareLinkUrl": null,
      "content": {
        "playbackType": "linear",
        "version": "1",
        "config": {
          "resumeTimeout": 0,
          "systemActivity": false,
          "shuffle": [{ "start": 0, "end": 1, "limit": 2, "weight": 3 }]
        },
        "editSettings": { "autoOverlayLabels": "disabled", "editKeys": true },
        "chapters": [
          {
            "key": "00",
            "title": "Le loup",
            "overlayLabel": "",
            "duration": 60,
            "fileSize": 1000,
            "availableFrom": null,
            "ambient": { "defaultTrackAmbient": "#ff0000" },
            "display": { "icon16x16": "yoto:#wolf", "iconAnimation": "blink" },
            "tracks": [
              {
                "key": "01",
                "title": "Le loup",
                "trackUrl": "yoto:#sha-1",
                "type": "audio",
                "format": "aac",
                "duration": 60,
                "fileSize": 1000,
                "channels": "mono",
                "uid": "u-1",
                "display": { "icon16x16": "yoto:#wolf" },
                "events": {
                  "onEnd": { "cmd": "goto", "params": { "chapterKey": "00" } },
                  "onLhb": { "cmd": "stop" }
                }
              }
            ]
          }
        ]
      },
      "metadata": {
        "description": "Histoires",
        "category": "stories",
        "minAge": 3,
        "languages": ["fr"],
        "tags": ["bedtime"],
        "status": { "name": "complete" },
        "cover": { "imageL": "https://cdn.example.com/c.png", "imageS": "https://cdn.example.com/s.png" },
        "media": { "duration": 60, "fileSize": 1000, "hasStreams": false }
      }
    }
    """#

    private func object(_ json: String) throws -> [String: RawJSON] {
        try JSONDecoder().decode([String: RawJSON].self, from: Data(json.utf8))
    }

    private func card(_ json: String) throws -> Card {
        try JSONDecoder().decode(Card.self, from: Data(json.utf8))
    }

    @Test func writesBackEverythingItRead() throws {
        let card = try card(Self.cardWithUnknownFields)
        #expect(encodedJSON(card) == (try object(Self.cardWithUnknownFields)))
    }

    @Test func editsKeepTheFieldsAroundThem() throws {
        var card = try card(Self.cardWithUnknownFields)
        card.title = "Contes du soir"
        card.chapters[0].title = "Le grand loup"
        card.setEndCommand(.stop, forChapters: [card.chapters[0].id])
        let json = encodedJSON(card)

        #expect(json["title"] == .string("Contes du soir"))
        #expect(json["userId"] == .string("owner"))
        #expect(json.value(at: ["content", "version"]) == .string("1"))
        let chapter = try #require(json.value(at: ["content", "chapters"])?.arrayValue?.first?.objectValue)
        #expect(chapter["title"] == .string("Le grand loup"))
        #expect(chapter.value(at: ["ambient", "defaultTrackAmbient"]) == .string("#ff0000"))
        #expect(chapter.value(at: ["display", "iconAnimation"]) == .string("blink"))
        let track = try #require(chapter["tracks"]?.arrayValue?.first?.objectValue)
        #expect(track["uid"] == .string("u-1"))
        #expect(track.value(at: ["events", "onEnd"]) == .object(["cmd": .string("stop")]))
        #expect(track.value(at: ["events", "onLhb", "cmd"]) == .string("stop"))
    }

    @Test func keepsKnownFieldsWithUnexpectedValuesUntilTheyAreSet() throws {
        let odd = #"""
        { "cardId": "c2", "title": "Odd",
          "content": { "chapters": [ { "title": "A", "display": "oops", "overlayLabel": null, "tracks": [] } ] },
          "metadata": { "minAge": "three", "languages": "fr", "readBy": null } }
        """#
        var card = try card(odd)
        #expect(card.minAge == nil)
        #expect(card.languages.isEmpty)
        #expect(card.chapters[0].iconReference == nil)
        #expect(encodedJSON(card) == (try object(odd)))

        card.minAge = 5
        card.chapters[0].setIcon(DisplayIcon(mediaId: "wolf"))
        let json = encodedJSON(card)
        #expect(json.value(at: ["metadata", "minAge"]) == .number(5))
        #expect(json.value(at: ["metadata", "languages"]) == .string("fr"))
        let chapter = json.value(at: ["content", "chapters"])?.arrayValue?.first?.objectValue
        #expect(chapter?["display"] == .object(["icon16x16": .string("yoto:#wolf")]))
    }

    @Test func refusesACardWhoseStructureDoesNotFit() {
        #expect(throws: DecodingError.self) {
            try JSONDecoder().decode(Card.self, from: Data(#"{"cardId":"c3","content":{"chapters":"none"}}"#.utf8))
        }
    }

    @Test func equalityIgnoresLocalValues() throws {
        let original = try card(Self.cardWithUnknownFields)
        var shown = try card(Self.cardWithUnknownFields)
        shown.chapters[0].iconURL = URL(string: "https://icons.example.com/wolf.png")
        shown.chapters[0].tracks[0].streamURL = URL(string: "https://media.example.com/1.aac")

        // Read twice: new list identities, same card.
        #expect(shown.chapters[0].id != original.chapters[0].id)
        #expect(shown == original)

        shown.chapters[0].title = "Autre"
        #expect(shown != original)
    }

    @Test func mediaTotalsFollowTheTracks() throws {
        var card = try card(Self.cardWithUnknownFields)
        card.appendStream(title: "Radio", url: URL(string: "https://radio.example.com/live")!, format: "mp3")
        card.chapters[0].tracks[0].recordedDuration = 90
        let json = encodedJSON(card)
        #expect(json.value(at: ["metadata", "media", "duration"]) == .number(90))
        #expect(json.value(at: ["metadata", "media", "hasStreams"]) == .bool(false))
    }

    @Test func updateSendsOnlyWhatTheAPIAccepts() throws {
        let card = try card(Self.cardWithUnknownFields)
        #expect(Set(encodedJSON(CardUpdate(card: card)).keys) == ["cardId", "title", "content", "metadata"])
        #expect(Set(encodedJSON(CardUpdate(card: card, includesCardId: false)).keys) == ["title", "content", "metadata"])
    }
}

struct IconSnapshotTests {
    @Test func restoringAnIconLeavesNoChange() throws {
        let original = try JSONDecoder().decode(Card.self, from: Data(CodableCardTests.cardWithUnknownFields.utf8))
        var card = original
        let id = card.chapters[0].id
        let snapshot = card.chapters[0].iconSnapshot

        card.setIcon(DisplayIcon(mediaId: "fox", url: URL(string: "https://icons.example.com/fox.png")), forChapters: [id])
        #expect(card != original)
        card.restoreIcon(snapshot, ofChapter: id)

        #expect(card == original)
        #expect(card.chapters[0].iconReference == "yoto:#wolf")
    }
}

struct MissingIconTests {
    @Test func yotosDefaultIconCountsAsMissing() throws {
        let json = #"""
        {"cardId": "c1", "title": "T", "content": {"chapters": [
          {"title": "Own", "display": {"icon16x16": "yoto:#wolf"}, "tracks": [{"title": "Own", "display": {"icon16x16": "yoto:#wolf"}}]},
          {"title": "Default", "display": {"icon16x16": "yoto:#aUm9i3ex3qqAMYBv-i-O-pYMKuMJGICtR3Vhf289u2Q"},
           "tracks": [{"title": "Default", "display": {"icon16x16": "yoto:#aUm9i3ex3qqAMYBv-i-O-pYMKuMJGICtR3Vhf289u2Q"}}]},
          {"title": "Track only default", "display": {"icon16x16": "yoto:#fox"},
           "tracks": [{"title": "Track", "display": {"icon16x16": "yoto:#aUm9i3ex3qqAMYBv-i-O-pYMKuMJGICtR3Vhf289u2Q"}}]},
          {"title": "None", "tracks": [{"title": "None"}]}
        ]}}
        """#
        let card = try JSONDecoder().decode(Card.self, from: Data(json.utf8))
        #expect(card.chapters.map(\.hasIcon) == [true, false, false, false])
        #expect(CardHealth(card: card).missingIcons == 3)
    }
}
