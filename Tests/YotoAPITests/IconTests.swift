import Foundation
import Testing
@testable import YotoAPI

enum IconFixtures {
    static let wolf = DisplayIcon(mediaId: "wolf", title: "Wolf", tags: ["animal", "wolf"], url: URL(string: "https://i.example.com/wolf.png"))
    static let bird = DisplayIcon(mediaId: "bird", title: "Blue bird", tags: ["animal", "bird", "blue"])
    static let duck = DisplayIcon(mediaId: "duck", title: "Duck", tags: ["animal", "duck"])
    static let one = DisplayIcon(mediaId: "n1", title: "Number - 1", tags: ["1", "numbers"])
    static let two = DisplayIcon(mediaId: "n2", title: "Numbers - 2", tags: ["numbers", "2"])
    static let mine = DisplayIcon(mediaId: "mine", url: URL(string: "https://i.example.com/mine.png"), isPublic: false)

    static let catalog = IconCatalog(publicIcons: [wolf, bird, duck, one, two], userIcons: [mine])

    /// Simple deterministic generator for shuffles.
    struct SeededGenerator: RandomNumberGenerator {
        var state: UInt64
        mutating func next() -> UInt64 {
            state = state &* 6364136223846793005 &+ 1442695040888963407
            return state
        }
    }
}

struct DisplayIconDecodingTests {
    @Test func decodesPublicAndUserIcons() throws {
        let json = #"""
        {"displayIcons":[
          {"mediaId":"abc","title":"Music notes","url":"https://media.example.com/icons/abc","public":true,"publicTags":["music","notes"],"userId":"yoto"},
          {"mediaId":"def","url":"https://media.example.com/icons/def","public":false,"userId":"auth0|x"}
        ]}
        """#
        let icons = try JSONDecoder().decode(DisplayIconsResponse.self, from: Data(json.utf8)).displayIcons

        #expect(icons[0].title == "Music notes")
        #expect(icons[0].tags == ["music", "notes"])
        #expect(icons[0].isPublic)
        #expect(icons[0].reference == "yoto:#abc")
        #expect(icons[1].title == nil)
        #expect(icons[1].tags.isEmpty)
        #expect(!icons[1].isPublic)
    }
}

struct IconCatalogTests {
    @Test func searchRequiresEveryTermAndRanksExactMatches() {
        #expect(IconFixtures.catalog.search("animal blue").map(\.mediaId) == ["bird"])
        #expect(IconFixtures.catalog.search("du").map(\.mediaId) == ["duck"])
        #expect(IconFixtures.catalog.search("").count == 5)
    }

    @Test func suggestsFromTitleWords() {
        let suggestions = IconFixtures.catalog.suggestions(forTitle: "Le Loup and the Wolf - Chapter 3")
        #expect(suggestions.first?.mediaId == "wolf")
        #expect(IconFixtures.catalog.suggestions(forTitle: "Chapitre 1").isEmpty)
    }

    @Test func findsNumberIcons() {
        #expect(IconFixtures.catalog.numberIcon(1)?.mediaId == "n1")
        #expect(IconFixtures.catalog.numberIcon(2)?.mediaId == "n2")
        #expect(IconFixtures.catalog.numberIcon(3) == nil)
    }

    @Test func resolvesReferences() {
        #expect(IconFixtures.catalog.icon(reference: "yoto:#mine")?.isPublic == false)
        #expect(IconFixtures.catalog.icon(reference: "https://x") == nil)
    }
}

struct CardIconEditingTests {
    @Test func setIconUpdatesChapterAndTracks() throws {
        var card = try CardFixtures.card()
        card.setIcon(IconFixtures.wolf, forChapters: [card.chapters[1].id])

        #expect(card.chapters[1].iconReference == "yoto:#wolf")
        #expect(card.chapters[1].tracks[0].iconReference == "yoto:#wolf")
        #expect(card.chapters[1].displayIconURL == IconFixtures.wolf.url)
        #expect(card.chapters[0].iconReference == "yoto:#iconA")
        // The display URL stays local; only the reference is published.
        #expect(card.json.value(at: ["content", "chapters"])?.arrayValue?[1].objectValue?
            .value(at: ["display", "icon16x16"]) == .string("yoto:#wolf"))
    }

    @Test func numberIconsFollowPositions() throws {
        var card = try CardFixtures.card()
        let applied = card.applyNumberIcons(from: IconFixtures.catalog)

        #expect(applied == 2)
        #expect(card.chapters.map(\.iconReference) == ["yoto:#n1", "yoto:#n2", "yoto:#iconC"])
    }

    @Test func matchingIconsOnlyTouchMatchedChapters() throws {
        var card = try CardFixtures.card()
        card.renameChapter(card.chapters[0].id, to: "The duck")
        let applied = card.applyMatchingIcons(from: IconFixtures.catalog, toChapters: Set(card.chapters.map(\.id)))

        #expect(applied == 1)
        #expect(card.chapters[0].iconReference == "yoto:#duck")
        #expect(card.chapters[1].iconReference == "yoto:#iconB")
    }

    @Test func dealingAvoidsRepeatsUntilTheDeckIsEmpty() throws {
        var card = try CardFixtures.card()
        var generator = IconFixtures.SeededGenerator(state: 42)
        card.dealIcons([IconFixtures.wolf, IconFixtures.bird, IconFixtures.duck], toChapters: Set(card.chapters.map(\.id)), using: &generator)

        let dealt = card.chapters.compactMap(\.iconReference)
        #expect(Set(dealt) == ["yoto:#wolf", "yoto:#bird", "yoto:#duck"])
    }
}

struct KeywordMatchingTests {
    @Test func matchesFromKeywordsAndReportsUnmatched() throws {
        var card = try CardFixtures.card()
        let ids = card.chapters.map(\.id)
        let result = card.applyMatchingIcons(from: IconFixtures.catalog, keywords: [
            ids[0]: ["wolf", "Le loup"],
            ids[1]: ["spaceship"],
        ])

        #expect(result.applied == 1)
        #expect(result.unmatched == [ids[1]])
        #expect(card.chapters[0].iconReference == "yoto:#wolf")
        #expect(card.chapters[2].iconReference == "yoto:#iconC")
    }
}
