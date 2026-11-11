import Foundation
import Testing
@testable import YotoAPI

struct LibraryModelTests {
    @Test func decodesGroupsAndBuildsRequestBody() throws {
        let json = #"""
        [{"id":"G1","name":"Favoris","imageId":"fp-cards","imageUrl":"https://cdn.example.com/g.png",
          "items":[{"contentId":"37KwQ","addedAt":"2026-01-01"},{"contentId":"feNkK"}],"cards":[]}]
        """#
        let group = try #require(try JSONDecoder().decode([LibraryGroup].self, from: Data(json.utf8)).first)

        #expect(group.name == "Favoris")
        #expect(group.cardIds == ["37KwQ", "feNkK"])
        #expect(group.body["items"] == .array([.object(["contentId": .string("37KwQ")]), .object(["contentId": .string("feNkK")])]))
        #expect(group.body["imageId"] == .string("fp-cards"))
    }

    @Test func readsFamilyLibraryCards() throws {
        let json = try JSONDecoder().decode(JSONValue.self, from: Data(#"""
        {"cardId":"hNhRv","reason":"physical-add",
         "card":{"title":"Bluey","metadata":{"cover":{"imageL":"https://cdn.example.com/b.png"}}}}
        """#.utf8)).objectValue!

        let card = try #require(FamilyCard(json: json))
        #expect(card.title == "Bluey")
        #expect(card.source == .physical)
        #expect(card.coverURL == URL(string: "https://cdn.example.com/b.png"))
    }

    @Test func measuresCardHealth() throws {
        var card = try CardFixtures.card()
        #expect(CardHealth(card: card) == CardHealth(
            missingIcons: 0, messyTitles: 0, hasCover: true, fingerprints: ["yoto:#shaA", "yoto:#shaB", "yoto:#shaC"]
        ))

        card.renameChapter(card.chapters[0].id, to: "01_INTRODUCTION.mp3")
        var raw = card.json
        raw.setValue(nil, at: ["metadata", "cover"])
        var chapters = raw.value(at: ["content", "chapters"])!.arrayValue!
        var second = chapters[1].objectValue!
        second["display"] = .object([:])
        chapters[1] = .object(second)
        raw.setValue(.array(chapters), at: ["content", "chapters"])

        let health = CardHealth(card: Card(json: raw))
        #expect(health.missingIcons == 1)
        #expect(health.messyTitles == 1)
        #expect(!health.hasCover)
    }

    @Test func cleansAndBulkEditsTitles() throws {
        var card = try CardFixtures.card()
        card.renameChapter(card.chapters[0].id, to: "01 - INTRODUCTION")
        #expect(card.cleanUpTitles() == 1)
        #expect(card.chapters[0].title == "Introduction")
        #expect(card.chapters[0].tracks[0].title == "Introduction")

        #expect(card.setTitles(["Intro", "", "Bonus", "Extra line"]) == 1)
        #expect(card.chapters.map(\.title) == ["Intro", "Pierre", "Bonus"])
    }

    @Test func keepsDotsThatAreNotExtensions() {
        #expect(!TitleCleaner.needsCleanup("Chapitre 1. Fin"))
        #expect(TitleCleaner.needsCleanup("histoire.mp3"))
    }
}

struct GroupClientTests {
    private func client(_ transport: StubTransport) -> YotoClient {
        let store = TokenStore(
            oauth: OAuthClient(configuration: Fixtures.configuration, transport: transport),
            persistence: InMemoryTokenPersistence(TokenSet(accessToken: "A1", refreshToken: "R1", expiresAt: .distantFuture))
        )
        return YotoClient(configuration: Fixtures.configuration, tokens: store, transport: transport)
    }

    @Test func createsUpdatesAndDeletesGroups() async throws {
        let transport = StubTransport([
            "/card/family/library/groups": [(201, #"{"id":"G9","name":"Soir","imageId":"fp-cards","items":[]}"#)],
            "/card/family/library/groups/G9": [
                (200, #"{"id":"G9","name":"Soir","imageId":"fp-cards","items":[{"contentId":"9QP9d"}]}"#),
                (200, #"{"id":"G9"}"#),
            ],
        ])
        let yoto = client(transport)

        var group = try await yoto.createGroup(named: "Soir")
        #expect(group.id == "G9")

        group.cardIds.append("9QP9d")
        let saved = try await yoto.updateGroup(group)
        #expect(saved.cardIds == ["9QP9d"])

        try await yoto.deleteGroup(id: "G9")
        let methods = await transport.requests.map(\.httpMethod)
        #expect(methods == ["POST", "PUT", "DELETE"])
    }
}
