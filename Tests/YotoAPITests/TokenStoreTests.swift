import Foundation
import Testing
@testable import YotoAPI

struct TokenStoreTests {
    private let expired = TokenSet(
        accessToken: "OLD",
        refreshToken: "R0",
        expiresAt: .distantPast,
        requestedScopes: Fixtures.configuration.scopes
    )

    @Test func discardsSessionCreatedWithOtherScopes() async throws {
        let outdated = TokenSet(
            accessToken: "A1",
            refreshToken: "R1",
            expiresAt: .distantFuture,
            requestedScopes: ["offline_access"]
        )
        let persistence = InMemoryTokenPersistence(outdated)
        let store = TokenStore(
            oauth: OAuthClient(configuration: Fixtures.configuration, transport: StubTransport([:])),
            persistence: persistence
        )

        #expect(await store.hasSession(requesting: Fixtures.configuration.scopes) == false)
        #expect(try persistence.load() == nil)
    }

    @Test func refreshKeepsRequestedScopes() async throws {
        let transport = StubTransport(["/oauth/token": [(200, Fixtures.tokenResponse(access: "NEW", refresh: "R1"))]])
        let persistence = InMemoryTokenPersistence(expired)
        let store = TokenStore(
            oauth: OAuthClient(configuration: Fixtures.configuration, transport: transport),
            persistence: persistence
        )

        _ = try await store.validAccessToken()

        #expect(try persistence.load()?.requestedScopes == Fixtures.configuration.scopes)
        #expect(await store.hasSession(requesting: Fixtures.configuration.scopes))
    }

    @Test func returnsCurrentTokenWhileValid() async throws {
        let valid = TokenSet(accessToken: "A1", refreshToken: "R1", expiresAt: .distantFuture)
        let store = TokenStore(
            oauth: OAuthClient(configuration: Fixtures.configuration, transport: StubTransport([:])),
            persistence: InMemoryTokenPersistence(valid)
        )
        #expect(try await store.validAccessToken() == "A1")
    }

    @Test func concurrentCallersShareOneRefresh() async throws {
        let transport = StubTransport(["/oauth/token": [(200, Fixtures.tokenResponse(access: "NEW", refresh: "R1"))]])
        let persistence = InMemoryTokenPersistence(expired)
        let store = TokenStore(
            oauth: OAuthClient(configuration: Fixtures.configuration, transport: transport),
            persistence: persistence
        )

        async let first = store.validAccessToken()
        async let second = store.validAccessToken()
        let results = try await [first, second]

        #expect(results == ["NEW", "NEW"])
        #expect(await transport.requests(to: "/oauth/token").count == 1)
        #expect(try persistence.load()?.refreshToken == "R1")
    }

    @Test func rejectedRefreshEndsTheSession() async throws {
        let transport = StubTransport(["/oauth/token": [(403, #"{"error":"invalid_grant"}"#)]])
        let persistence = InMemoryTokenPersistence(expired)
        let store = TokenStore(
            oauth: OAuthClient(configuration: Fixtures.configuration, transport: transport),
            persistence: persistence
        )

        await #expect(throws: YotoAPIError.sessionExpired) {
            try await store.validAccessToken()
        }
        #expect(await store.hasSession == false)
        #expect(try persistence.load() == nil)
    }
}

struct YotoClientTests {
    @Test func listsMyContent() async throws {
        let body = #"""
        {"cards":[
          {"cardId":"9QP9d","title":"Pierre et le loup","metadata":{"cover":{"imageL":"https://cdn.example.com/cover.png"}}},
          {"cardId":"2pGh1","title":"Berceuses du soir"}
        ]}
        """#
        let transport = StubTransport(["/content/mine": [(200, body)]])
        let store = TokenStore(
            oauth: OAuthClient(configuration: Fixtures.configuration, transport: transport),
            persistence: InMemoryTokenPersistence(TokenSet(accessToken: "A1", refreshToken: "R1", expiresAt: .distantFuture))
        )
        let client = YotoClient(configuration: Fixtures.configuration, tokens: store, transport: transport)

        let cards = try await client.myContent()

        #expect(cards.map(\.cardId) == ["9QP9d", "2pGh1"])
        #expect(cards[0].coverURL == URL(string: "https://cdn.example.com/cover.png"))
        #expect(cards[1].coverURL == nil)
        let sent = try #require(await transport.requests.first)
        #expect(sent.value(forHTTPHeaderField: "Authorization") == "Bearer A1")
    }

    @Test func refreshesOnceAfter401() async throws {
        let transport = StubTransport([
            "/content/mine": [(401, "{}"), (200, #"{"cards":[]}"#)],
            "/oauth/token": [(200, Fixtures.tokenResponse(access: "A2", refresh: "R2"))],
        ])
        let store = TokenStore(
            oauth: OAuthClient(configuration: Fixtures.configuration, transport: transport),
            persistence: InMemoryTokenPersistence(TokenSet(accessToken: "A1", refreshToken: "R1", expiresAt: .distantFuture))
        )
        let client = YotoClient(configuration: Fixtures.configuration, tokens: store, transport: transport)

        let cards = try await client.myContent()

        #expect(cards.isEmpty)
        let contentRequests = await transport.requests(to: "/content/mine")
        #expect(contentRequests.map { $0.value(forHTTPHeaderField: "Authorization") } == ["Bearer A1", "Bearer A2"])
    }
}
