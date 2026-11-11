import Foundation
import Testing
@testable import YotoAPI

struct MediaUploadTests {
    private func client(_ transport: StubTransport) -> YotoClient {
        let store = TokenStore(
            oauth: OAuthClient(configuration: Fixtures.configuration, transport: transport),
            persistence: InMemoryTokenPersistence(TokenSet(accessToken: "A1", refreshToken: "R1", expiresAt: .distantFuture))
        )
        return YotoClient(configuration: Fixtures.configuration, tokens: store, transport: transport)
    }

    @Test func deletesACard() async throws {
        let transport = StubTransport(["/content/9QP9d": [(200, #"{"status":"ok"}"#)]])
        try await client(transport).deleteCard(id: "9QP9d")
        #expect(await transport.requests.first?.httpMethod == "DELETE")
    }

    @Test func uploadsCoverAsRawImage() async throws {
        let image = Data([0x89, 0x50, 0x4E, 0x47])
        let transport = StubTransport([
            "/media/coverImage/user/me/upload?autoconvert=true&coverType=default":
                [(200, #"{"coverImage":{"mediaId":"m1","mediaUrl":"https://cdn.example.com/covers/m1"}}"#)],
        ])

        let url = try await client(transport).uploadCover(image, contentType: "image/png")

        #expect(url == URL(string: "https://cdn.example.com/covers/m1"))
        let sent = try #require(await transport.requests.first)
        #expect(sent.httpBody == image)
        #expect(sent.value(forHTTPHeaderField: "Content-Type") == "image/png")
    }

    @Test func uploadsIconAsRawImage() async throws {
        let transport = StubTransport([
            "/media/displayIcons/user/me/upload?autoConvert=true&filename=wolf": [
                (200, #"{"displayIcon":{"mediaId":"icon1","url":"https://media.example.com/icons/icon1","new":true}}"#),
                (200, #"{"displayIcon":{"_id":"x","mediaId":"icon1","url":{}}}"#),
            ],
        ])
        let yoto = client(transport)

        let icon = try await yoto.uploadIcon(Data("PNG".utf8), fileName: "wolf.png", contentType: "image/png")
        #expect(icon.mediaId == "icon1")
        #expect(icon.url == URL(string: "https://media.example.com/icons/icon1"))
        #expect(!icon.isPublic)

        let sent = try #require(await transport.requests.first)
        #expect(sent.value(forHTTPHeaderField: "Content-Type") == "image/png")
        #expect(sent.httpBody == Data("PNG".utf8))

        let again = try await yoto.uploadIcon(Data("PNG".utf8), fileName: "wolf.png", contentType: "image/png")
        #expect(again.mediaId == "icon1")
        #expect(again.url == nil)
    }

    @Test func fallsBackToAMultipartFormWhenYotoRefusesTheRawImage() async throws {
        let transport = StubTransport([
            "/media/displayIcons/user/me/upload?autoConvert=true&filename=wolf": [
                (400, #"{"message":"No file"}"#),
                (200, #"{"displayIcon":{"mediaId":"icon1","url":"https://media.example.com/icons/icon1","new":true}}"#),
            ],
        ])

        let icon = try await client(transport).uploadIcon(Data("PNG".utf8), fileName: "wolf.png", contentType: "image/png")

        #expect(icon.mediaId == "icon1")
        let requests = await transport.requests
        #expect(requests.count == 2)
        let contentType = try #require(requests.last?.value(forHTTPHeaderField: "Content-Type"))
        #expect(contentType.hasPrefix("multipart/form-data; boundary="))
        let body = String(decoding: try #require(requests.last?.httpBody), as: UTF8.self)
        #expect(body.contains(#"name="file"; filename="wolf.png""#))
    }

    @Test func coverAndIconSetEditTheCard() throws {
        var card = try CardFixtures.card()
        card.coverURL = URL(string: "https://cdn.example.com/new.png")
        #expect(card.json.value(at: ["metadata", "cover", "imageL"]) == .string("https://cdn.example.com/new.png"))

        let applied = card.applyIconsInOrder([IconFixtures.wolf, IconFixtures.duck], toChapters: Set(card.chapters.map(\.id)))
        #expect(applied == 2)
        #expect(card.chapters.map(\.iconReference) == ["yoto:#wolf", "yoto:#duck", "yoto:#iconC"])
    }
}
