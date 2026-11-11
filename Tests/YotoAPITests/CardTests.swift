import Foundation
import Testing
@testable import YotoAPI

enum CardFixtures {
    /// Shape copied from a real GET /content/{cardId} response, trimmed to three chapters.
    static let editableJSON = #"""
    {
      "card": {
        "cardId": "9QP9d",
        "title": "Pierre et le loup",
        "userId": "auth0|someone",
        "createdAt": "2026-09-05T07:09:13.700Z",
        "slug": "1yoQtw2B2r3kbdSzb9TU1B",
        "content": {
          "activity": "yoto_Player",
          "restricted": true,
          "playbackType": "linear",
          "config": { "resumeTimeout": 2592000, "onlineOnly": false },
          "chapters": [
            { "key": "00", "overlayLabel": "1", "title": "Introduction", "duration": 171, "fileSize": 1000,
              "availableFrom": null, "ambient": null, "display": { "icon16x16": "yoto:#iconA" },
              "tracks": [ { "key": "01", "overlayLabel": "1", "title": "Introduction", "duration": 171, "fileSize": 1000,
                            "format": "opus", "type": "audio", "channels": "stereo", "ambient": null,
                            "trackUrl": "yoto:#shaA", "display": { "icon16x16": "yoto:#iconA" } } ] },
            { "key": "01", "overlayLabel": "2", "title": "Pierre", "duration": 125, "fileSize": 2000,
              "display": { "icon16x16": "yoto:#iconB" },
              "tracks": [ { "key": "01", "overlayLabel": "2", "title": "Pierre", "duration": 125, "fileSize": 2000,
                            "format": "opus", "type": "audio", "trackUrl": "yoto:#shaB",
                            "display": { "icon16x16": "yoto:#iconB" } } ] },
            { "key": "02", "overlayLabel": "★", "title": "Bonus", "duration": 60, "fileSize": 500,
              "display": { "icon16x16": "yoto:#iconC" },
              "tracks": [ { "key": "01", "overlayLabel": "★", "title": "Bonus", "duration": 60, "fileSize": 500,
                            "format": "opus", "type": "audio", "trackUrl": "yoto:#shaC",
                            "display": { "icon16x16": "yoto:#iconC" } } ] }
          ]
        },
        "metadata": {
          "description": "Un conte musical",
          "cover": { "imageL": "https://cdn.example.com/cover.png" },
          "media": { "duration": 356, "fileSize": 3500 },
          "authors": []
        }
      }
    }
    """#

    static func card() throws -> Card {
        try JSONDecoder().decode(CardEnvelope.self, from: Data(editableJSON.utf8)).card
    }

    static func rawCard() throws -> [String: JSONValue] {
        try JSONDecoder().decode([String: [String: JSONValue]].self, from: Data(editableJSON.utf8))["card"] ?? [:]
    }
}

struct JSONValueTests {
    @Test func wholeNumbersStayIntegers() throws {
        let data = try JSONEncoder().encode(JSONValue.object(["duration": .number(171), "ratio": .number(0.5)]))
        let text = String(decoding: data, as: UTF8.self)
        #expect(text.contains(#""duration":171"#))
        #expect(text.contains(#""ratio":0.5"#))
    }

    @Test func distinguishesBooleansFromNumbers() throws {
        let value = try JSONDecoder().decode(JSONValue.self, from: Data(#"{"a":true,"b":1}"#.utf8))
        #expect(value.objectValue?["a"] == .bool(true))
        #expect(value.objectValue?["b"] == .number(1))
    }
}

struct CardTests {
    @Test func untouchedCardRoundTripsUnknownFields() throws {
        let card = try CardFixtures.card()
        #expect(card.json == (try CardFixtures.rawCard()))
    }

    @Test func exposesTypedFields() throws {
        let card = try CardFixtures.card()
        #expect(card.title == "Pierre et le loup")
        #expect(card.summary == "Un conte musical")
        #expect(card.coverURL == URL(string: "https://cdn.example.com/cover.png"))
        #expect(card.chapters.map(\.title) == ["Introduction", "Pierre", "Bonus"])
        #expect(card.totalDuration == 356)
    }

    @Test func movingRenumbersKeysAndNumericLabels() throws {
        var card = try CardFixtures.card()
        card.moveChapters(fromOffsets: [1], toOffset: 0)

        #expect(card.chapters.map(\.title) == ["Pierre", "Introduction", "Bonus"])
        #expect(card.chapters.map { $0.fields["key"] } == [.string("00"), .string("01"), .string("02")])
        #expect(card.chapters.map { $0.fields["overlayLabel"] } == [.string("1"), .string("2"), .string("★")])
        #expect(card.chapters[0].tracks[0].fields["overlayLabel"] == .string("1"))
    }

    @Test func removingUpdatesMediaTotals() throws {
        var card = try CardFixtures.card()
        card.removeChapters(atOffsets: [0])

        #expect(card.chapters.map(\.title) == ["Pierre", "Bonus"])
        #expect(card.json.value(at: ["metadata", "media", "duration"]) == .number(185))
        #expect(card.json.value(at: ["metadata", "media", "fileSize"]) == .number(2500))
        #expect(card.chapters[0].fields["key"] == .string("00"))
    }

    @Test func renamingASingleTrackChapterRenamesTheTrack() throws {
        var card = try CardFixtures.card()
        card.renameChapter(card.chapters[1].id, to: "Pierre (narration)")

        #expect(card.chapters[1].title == "Pierre (narration)")
        #expect(card.chapters[1].tracks[0].title == "Pierre (narration)")
    }

    @Test func clearingTheSummaryRemovesTheField() throws {
        var card = try CardFixtures.card()
        card.summary = ""
        #expect(card.json.value(at: ["metadata", "description"]) == nil)
    }

    @Test func updatePayloadOmitsServerManagedFields() throws {
        let payload = try CardFixtures.card().updatePayload
        #expect(Set(payload.keys) == ["cardId", "title", "content", "metadata"])
        #expect(payload.value(at: ["content", "restricted"]) == .bool(true))
    }

    @Test func attachesPlayableMedia() throws {
        var raw = try CardFixtures.rawCard()
        var chapters = raw.value(at: ["content", "chapters"])!.arrayValue!
        var first = chapters[0].objectValue!
        first.setValue(.string("https://icons.example.com/a.png"), at: ["display", "icon16x16"])
        var track = first["tracks"]!.arrayValue![0].objectValue!
        track["trackUrl"] = .string("https://audio.example.com/a.ogg?sig=1")
        first["tracks"] = .array([.object(track)])
        chapters[0] = .object(first)
        raw.setValue(.array(chapters), at: ["content", "chapters"])

        var card = try CardFixtures.card()
        card.attachMedia(from: Card(json: raw))

        #expect(card.chapters[0].displayIconURL == URL(string: "https://icons.example.com/a.png"))
        #expect(card.chapters[0].previewURL == URL(string: "https://audio.example.com/a.ogg?sig=1"))
        #expect(card.chapters[1].previewURL == nil)
        // Local media URLs never leak into what gets published.
        #expect(card.json == (try CardFixtures.rawCard()))
    }
}

struct CardArchiveTests {
    @Test func savesReadableVersions() throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let archive = CardArchive(directory: directory)
        let card = try CardFixtures.card()

        let file = try archive.save(card, date: Date(timeIntervalSince1970: 0))

        // Compare names: directory listings resolve /var to /private/var.
        #expect(try archive.versions(of: "9QP9d").map(\.lastPathComponent) == [file.lastPathComponent])
        let saved = try JSONDecoder().decode(JSONValue.self, from: Data(contentsOf: file))
        #expect(saved.objectValue?["title"] == .string("Pierre et le loup"))
    }
}

struct YotoClientCardTests {
    private func client(_ transport: StubTransport) -> YotoClient {
        let store = TokenStore(
            oauth: OAuthClient(configuration: Fixtures.configuration, transport: transport),
            persistence: InMemoryTokenPersistence(TokenSet(accessToken: "A1", refreshToken: "R1", expiresAt: .distantFuture))
        )
        return YotoClient(configuration: Fixtures.configuration, tokens: store, transport: transport)
    }

    @Test func loadsCardWithPlayableMedia() async throws {
        let playable = CardFixtures.editableJSON
            .replacingOccurrences(of: "yoto:#shaA", with: "https://audio.example.com/a.ogg")
        let transport = StubTransport([
            "/content/9QP9d": [(200, CardFixtures.editableJSON)],
            "/content/9QP9d?playable=true&signingType=s3": [(200, playable)],
        ])

        let card = try await client(transport).card(id: "9QP9d")

        #expect(card.chapters.count == 3)
        #expect(card.chapters[0].previewURL == URL(string: "https://audio.example.com/a.ogg"))
        #expect(card.chapters[0].tracks[0].trackURL == "yoto:#shaA")
    }

    @Test func updatePostsTheWritableCard() async throws {
        let transport = StubTransport(["/content": [(200, "{}")]])
        var card = try CardFixtures.card()
        card.title = "Pierre et le loup (v2)"

        try await client(transport).update(card)

        let sent = try #require(await transport.requests.first)
        #expect(sent.httpMethod == "POST")
        let body = try JSONDecoder().decode(JSONValue.self, from: try #require(sent.httpBody)).objectValue
        #expect(body?["title"] == .string("Pierre et le loup (v2)"))
        #expect(body?["cardId"] == .string("9QP9d"))
        #expect(body?["userId"] == nil)
    }

    @Test func copyDropsTheCardID() async throws {
        let transport = StubTransport(["/content": [(200, #"{"card":{"cardId":"NEW01"}}"#)]])

        let newID = try await client(transport).createCopy(of: try CardFixtures.card(), title: "Copie")

        #expect(newID == "NEW01")
        let sent = try #require(await transport.requests.first)
        let body = try JSONDecoder().decode(JSONValue.self, from: try #require(sent.httpBody)).objectValue
        #expect(body?["cardId"] == nil)
        #expect(body?["title"] == .string("Copie"))
    }
}

struct CardArchiveReadingTests {
    @Test func readsBackVersionsWithTheirDate() throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let archive = CardArchive(directory: directory)
        let saved = Date(timeIntervalSince1970: 1_800_000_000)

        let file = try archive.save(try CardFixtures.card(), date: saved)
        let card = try CardArchive.card(at: file)

        #expect(card.title == "Pierre et le loup")
        #expect(card.chapters.count == 3)
        #expect(CardArchive.date(of: file) == saved)
    }
}

struct CardMediaReuseTests {
    @Test func restoredVersionReusesCurrentMedia() throws {
        var current = try CardFixtures.card()
        current.chapters[0].iconURL = URL(string: "https://icons.example.com/a.png")
        current.chapters[0].tracks[0].streamURL = URL(string: "https://audio.example.com/a.ogg")

        var restored = try CardFixtures.card()
        restored.moveChapters(fromOffsets: [0], toOffset: 3)
        restored.copyMedia(from: current)

        let moved = try #require(restored.chapters.last)
        #expect(moved.iconURL == URL(string: "https://icons.example.com/a.png"))
        #expect(moved.previewURL == URL(string: "https://audio.example.com/a.ogg"))
    }

    @Test func importDropsTheCardID() throws {
        let imported = try CardFixtures.card().asNewPlaylist()
        #expect(imported.isNew)
        #expect(imported.chapters.count == 3)
    }
}
