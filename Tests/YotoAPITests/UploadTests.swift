import Foundation
import Testing
@testable import YotoAPI

struct TitleCleanerTests {
    @Test(arguments: [
        ("01 - Introduction.mp3", "Introduction"),
        ("1. Le loup.m4a", "Le loup"),
        ("Track 03_Pierre.mp3", "Pierre"),
        ("piste 2) Le chat.ogg", "Le chat"),
        ("101 Dalmatiens.mp3", "101 Dalmatiens"),
        ("PIERRE_ET_LE_LOUP.mp3", "Pierre et le loup"),
        ("LeLoupEtLAgneau.mp3", "Le Loup Et LAgneau"),
        ("  Une   histoire  .wav", "Une histoire"),
        ("Bluey - The Beach.mp3", "Bluey - The Beach"),
        ("07.mp3", "07"),
    ])
    func cleansFileNames(fileName: String, expected: String) {
        #expect(TitleCleaner.title(fromFileName: fileName) == expected)
    }
}

struct AudioFilesTests {
    @Test func expandsFoldersAndSortsNaturally() throws {
        let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let album = root.appending(path: "Album")
        try FileManager.default.createDirectory(at: album, withIntermediateDirectories: true)
        for name in ["10 - Fin.mp3", "2 - Milieu.m4a", "1 - Début.MP3", "cover.jpg", ".hidden.mp3"] {
            try Data().write(to: album.appending(path: name))
        }
        let loose = root.appending(path: "bonus.ogg")
        try Data().write(to: loose)

        let files = AudioFiles.collect(from: [album, loose, root.appending(path: "notes.txt")])

        #expect(files.map(\.lastPathComponent) == ["1 - Début.MP3", "2 - Milieu.m4a", "10 - Fin.mp3", "bonus.ogg"])
    }

    @Test func mapsContentTypes() {
        #expect(AudioFiles.contentType(for: URL(fileURLWithPath: "/a.mp3")) == "audio/mpeg")
        #expect(AudioFiles.contentType(for: URL(fileURLWithPath: "/a.unknownext")) == "application/octet-stream")
    }
}

struct TranscodedAudioTests {
    @Test func readsTranscodeInfo() throws {
        let json = try JSONDecoder().decode(JSONValue.self, from: Data(#"""
        {"transcode":{"transcodedSha256":"abc123","transcodedInfo":{"duration":171,"fileSize":2132091,
         "channels":"stereo","format":"opus","metadata":{"title":"Introduction"}}}}
        """#.utf8)).objectValue!

        let audio = try #require(TranscodedAudio(transcodedResponse: json))

        #expect(audio == TranscodedAudio(sha256: "abc123", duration: 171, fileSize: 2132091,
                                         channels: "stereo", format: "opus", metadataTitle: "Introduction"))
        #expect(audio.trackURL == "yoto:#abc123")
    }

    @Test func isNilWhileTranscoding() throws {
        let json = try JSONDecoder().decode(JSONValue.self, from: Data(#"{"transcode":{}}"#.utf8)).objectValue!
        #expect(TranscodedAudio(transcodedResponse: json) == nil)
    }
}

struct CardAppendTests {
    private let audio = TranscodedAudio(sha256: "new", duration: 90, fileSize: 800, channels: "mono", format: "opus")

    @Test func appendsNumberedSingleTrackChapters() throws {
        var card = try CardFixtures.card()
        let ids = card.appendTracks([(audio, "Nouvelle histoire")])

        #expect(card.chapters.count == 4)
        let added = try #require(card.chapters.last)
        #expect(ids == [added.id])
        #expect(added.title == "Nouvelle histoire")
        #expect(added.fields["key"] == .string("03"))
        #expect(added.fields["overlayLabel"] == .string("4"))
        #expect(added.tracks.first?.trackURL == "yoto:#new")
        #expect(added.tracks.first?.fields["channels"] == .string("mono"))
        #expect(card.json.value(at: ["metadata", "media", "duration"]) == .number(446))
    }

    @Test func newPlaylistStartsEmptyAndUnsaved() {
        var card = Card.newPlaylist(title: "Histoires du soir")
        #expect(card.isNew)
        #expect(card.chapters.isEmpty)

        card.appendTracks([(audio, "Une")])
        #expect(card.updatePayload["cardId"] == nil)
        #expect(card.updatePayload.value(at: ["content", "chapters"])?.arrayValue?.count == 1)
    }
}

struct UploadClientTests {
    private func client(_ transport: StubTransport) -> YotoClient {
        let store = TokenStore(
            oauth: OAuthClient(configuration: Fixtures.configuration, transport: transport),
            persistence: InMemoryTokenPersistence(TokenSet(accessToken: "A1", refreshToken: "R1", expiresAt: .distantFuture))
        )
        return YotoClient(configuration: Fixtures.configuration, tokens: store, transport: transport)
    }

    @Test func uploadsThenWaitsForTranscoding() async throws {
        let file = Data("fake audio".utf8)
        let transcoded = #"{"transcode":{"transcodedSha256":"sha-1","transcodedInfo":{"duration":12,"fileSize":34,"format":"opus"}}}"#
        let transport = StubTransport([
            "/media/transcode/audio/uploadUrl?sha256=\(file.sha256Hex)&filename=a.mp3":
                [(200, #"{"upload":{"uploadUrl":"https://upload.example.com/put-here","uploadId":"U1"}}"#)],
            "/put-here": [(200, "")],
            "/media/upload/U1/transcoded?loudnorm=false": [(404, "{}"), (200, #"{"transcode":{}}"#), (200, transcoded)],
        ])

        let audio = try await client(transport).uploadAudio(
            file, fileName: "a.mp3", contentType: "audio/mpeg", pollInterval: .milliseconds(1)
        )

        #expect(audio.sha256 == "sha-1")
        #expect(audio.duration == 12)
        let put = try #require(await transport.requests(to: "/put-here").first)
        #expect(put.httpMethod == "PUT")
        #expect(put.httpBody == file)
        #expect(put.value(forHTTPHeaderField: "Content-Type") == "audio/mpeg")
        #expect(put.value(forHTTPHeaderField: "Authorization") == nil)
        #expect(await transport.requests(to: "/media/upload/U1/transcoded").count == 3)
    }

    @Test func skipsThePutWhenYotoAlreadyHasTheFile() async throws {
        let file = Data("same audio".utf8)
        let transport = StubTransport([
            "/media/transcode/audio/uploadUrl?sha256=\(file.sha256Hex)&filename=b.mp3":
                [(200, #"{"upload":{"uploadUrl":null,"uploadId":"U2"}}"#)],
            "/media/upload/U2/transcoded?loudnorm=false":
                [(200, #"{"transcode":{"transcodedSha256":"sha-2","transcodedInfo":{"duration":5}}}"#)],
        ])

        let audio = try await client(transport).uploadAudio(file, fileName: "b.mp3", contentType: "audio/mpeg")

        #expect(audio.sha256 == "sha-2")
        #expect(await transport.requests.count == 2)
    }

    @Test func createReturnsTheNewCardID() async throws {
        let transport = StubTransport(["/content": [(200, #"{"card":{"cardId":"NEW42","title":"x"}}"#), (200, "{}")]])
        let card = Card.newPlaylist(title: "x")

        #expect(try await client(transport).create(card) == "NEW42")
        await #expect(throws: YotoAPIError.missingCardID) { try await client(transport).create(card) }
    }
}

struct StreamTrackTests {
    @Test func appendsAStreamChapter() throws {
        var card = try CardFixtures.card()
        let url = try #require(URL(string: "https://radio.example.com/live.mp3"))
        let id = card.appendStream(title: "Radio enfants", url: url, format: "mp3")

        let chapter = try #require(card.chapters.last)
        #expect(chapter.id == id)
        #expect(chapter.isStream)
        #expect(chapter.previewURL == url)
        #expect(chapter.tracks.first?.fields["type"] == .string("stream"))
        #expect(chapter.tracks.first?.fields["format"] == .string("mp3"))
        #expect(chapter.fields["key"] == .string("03"))
        #expect(!card.chapters[0].isStream)
    }
}

struct InsertTracksTests {
    @Test func insertsAfterTheAnchorAndRenumbers() throws {
        var card = try CardFixtures.card()
        let anchor = card.chapters[0].id
        let audio = TranscodedAudio(sha256: "part", duration: 30, fileSize: 100)
        card.insertTracks([(audio, "Partie 1"), (audio, "Partie 2")], after: anchor)

        #expect(card.chapters.map(\.title) == ["Introduction", "Partie 1", "Partie 2", "Pierre", "Bonus"])
        #expect(card.chapters.map { $0.fields["key"] } == ["00", "01", "02", "03", "04"].map(JSONValue.string))
    }
}

struct LoudnessUploadTests {
    @Test func asksYotoToNormalizeWhenRequested() async throws {
        let transport = StubTransport([
            "/media/transcode/audio/uploadUrl?sha256=\(Data("x".utf8).sha256Hex)&filename=a.mp3":
                [(200, #"{"upload":{"uploadId":"U9","uploadUrl":null}}"#)],
            "/media/upload/U9/transcoded?loudnorm=true":
                [(200, #"{"transcode":{"transcodedSha256":"abc","transcodedInfo":{"duration":3,"fileSize":10,"format":"opus","channels":"mono"}}}"#)],
        ])
        let store = TokenStore(
            oauth: OAuthClient(configuration: Fixtures.configuration, transport: transport),
            persistence: InMemoryTokenPersistence(TokenSet(accessToken: "A1", refreshToken: "R1", expiresAt: .distantFuture))
        )
        let client = YotoClient(configuration: Fixtures.configuration, tokens: store, transport: transport)
        let audio = try await client.uploadAudio(Data("x".utf8), fileName: "a.mp3", contentType: "audio/mpeg", normalizesLoudness: true)
        #expect(audio.sha256 == "abc")
    }
}
