import CoreGraphics
import Foundation
import ImageIO
import Testing
@testable import YotoAPI

/// Round trip against the real API, on a throwaway card. Skipped unless run through
/// `yoto-dev live-check` (tools/yoto-dev), which provides a fresh token and the card ID.
@Suite(.enabled(if: ProcessInfo.processInfo.environment["YOTO_ACCESS_TOKEN"] != nil), .serialized)
struct LiveCardTests {
    private let cardId = ProcessInfo.processInfo.environment["YOTO_LIVE_CARD_ID"] ?? ""

    private func liveClient() -> YotoClient {
        let configuration = YotoConfiguration(
            clientID: "live-check",
            redirectURI: URL(string: "myapp://oauth/callback")!
        )
        let session = TokenSet(
            accessToken: ProcessInfo.processInfo.environment["YOTO_ACCESS_TOKEN"] ?? "",
            refreshToken: nil,
            expiresAt: .now.addingTimeInterval(3600),
            requestedScopes: configuration.scopes
        )
        let tokens = TokenStore(
            oauth: OAuthClient(configuration: configuration),
            persistence: InMemoryTokenPersistence(session)
        )
        return YotoClient(configuration: configuration, tokens: tokens)
    }

    @Test func editPublishAndRestore() async throws {
        try #require(!cardId.isEmpty, "YOTO_LIVE_CARD_ID is missing")
        let client = liveClient()

        let original = try await client.card(id: cardId)
        try #require(original.chapters.count >= 3, "Need a card with at least 3 tracks")
        print("Loaded '\(original.title)': \(original.chapters.count) tracks")
        #expect(original.chapters.allSatisfy { $0.previewURL != nil }, "Every track should be playable")
        #expect(original.chapters.allSatisfy { $0.displayIconURL != nil }, "Every track should have an icon URL")

        // Edit: title, summary, rename, move last to first, delete the (new) second track.
        var edited = original
        edited.title = original.title + " [yoto-swift test]"
        edited.summary = "yoto-swift live check"
        edited.renameChapter(edited.chapters[0].id, to: "Renamed by yoto-swift")
        let renamedTitle = "Renamed by yoto-swift"
        let movedTitle = original.chapters.last!.title
        edited.moveChapters(fromOffsets: [edited.chapters.count - 1], toOffset: 0)
        let deletedTitle = edited.chapters[1].title
        edited.removeChapters(atOffsets: [1])
        let expectedTitles = edited.chapters.map(\.title)

        try await client.update(edited)
        let published = try await client.card(id: cardId)
        print("Published edits: \(published.chapters.count) tracks")

        #expect(published.title == edited.title)
        #expect(published.summary == "yoto-swift live check")
        #expect(published.chapters.map(\.title) == expectedTitles)
        #expect(published.chapters.first?.title == movedTitle)
        #expect(!published.chapters.map(\.title).contains(deletedTitle) || original.chapters.filter { $0.title == deletedTitle }.count > 1)
        #expect(published.chapters.contains { $0.title == renamedTitle } || deletedTitle == renamedTitle)
        #expect(published.chapters.indices.allSatisfy {
            published.chapters[$0].fields["key"] == .string(String(format: "%02d", $0))
        })
        // Fields the library does not model must survive the round trip.
        #expect(published.json.value(at: ["content", "config"]) == original.json.value(at: ["content", "config"]))
        #expect(published.json.value(at: ["content", "playbackType"]) == original.json.value(at: ["content", "playbackType"]))
        #expect(published.json.value(at: ["metadata", "cover"]) == original.json.value(at: ["metadata", "cover"]))
        #expect(published.chapters.allSatisfy { $0.previewURL != nil }, "Edited tracks should stay playable")

        // Restore the original card and check it came back.
        try await client.update(original)
        let restored = try await client.card(id: cardId)
        print("Restored: \(restored.chapters.count) tracks")

        #expect(restored.title == original.title)
        #expect(restored.summary == original.summary)
        #expect(restored.chapters.map(\.title) == original.chapters.map(\.title))
        #expect(restored.chapters.map(\.tracks.first?.trackURL) == original.chapters.map(\.tracks.first?.trackURL))
        #expect(restored.updatePayload == original.updatePayload, "Restored card should match the original exactly")
    }

    @Test func uploadAppendAndRestore() async throws {
        try #require(!cardId.isEmpty, "YOTO_LIVE_CARD_ID is missing")
        let client = liveClient()
        let original = try await client.card(id: cardId)

        let audio = try await client.uploadAudio(
            Self.sineWave(seconds: 2),
            fileName: "yoto-swift-live-check.wav",
            contentType: "audio/wav"
        )
        print("Transcoded: sha \(audio.sha256.prefix(8))…, \(audio.duration) s, \(audio.format ?? "?")")
        #expect(audio.duration > 1 && audio.duration < 4)

        var edited = original
        edited.appendTracks([(audio, "yoto-swift live check tone")])
        try await client.update(edited)
        let published = try await client.card(id: cardId)

        let added = try #require(published.chapters.last)
        #expect(published.chapters.count == original.chapters.count + 1)
        #expect(added.title == "yoto-swift live check tone")
        #expect(added.tracks.first?.trackURL == audio.trackURL)
        #expect(added.previewURL != nil, "The uploaded track should be playable")
        print("Appended track is playable: \(added.previewURL != nil)")

        try await client.update(original)
        let restored = try await client.card(id: cardId)
        #expect(restored.updatePayload == original.updatePayload, "Restored card should match the original exactly")
    }

    @Test func uploadCoverAndRestore() async throws {
        try #require(!cardId.isEmpty, "YOTO_LIVE_CARD_ID is missing")
        let client = liveClient()
        let original = try await client.card(id: cardId)

        let coverURL = try await client.uploadCover(try Self.solidPNG(width: 160, height: 254), contentType: "image/png")
        print("Uploaded cover: \(coverURL.host() ?? "?")")

        var edited = original
        edited.coverURL = coverURL
        try await client.update(edited)
        let published = try await client.card(id: cardId)
        #expect(published.coverURL == coverURL)

        try await client.update(original)
        let restored = try await client.card(id: cardId)
        #expect(restored.coverURL == original.coverURL)
        #expect(restored.updatePayload == original.updatePayload, "Restored card should match the original exactly")
    }

    /// Plain teal PNG.
    private static func solidPNG(width: Int, height: Int) throws -> Data {
        let context = try #require(CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ))
        context.setFillColor(CGColor(red: 0.1, green: 0.6, blue: 0.6, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        let image = try #require(context.makeImage())
        let data = NSMutableData()
        let destination = try #require(CGImageDestinationCreateWithData(data, "public.png" as CFString, 1, nil))
        CGImageDestinationAddImage(destination, image, nil)
        try #require(CGImageDestinationFinalize(destination))
        return data as Data
    }

    /// 16-bit mono PCM WAV with a 440 Hz tone.
    private static func sineWave(seconds: Double, sampleRate: Int = 16_000) -> Data {
        let sampleCount = Int(seconds * Double(sampleRate))
        var samples = Data(capacity: sampleCount * 2)
        for index in 0..<sampleCount {
            let value = Int16(sin(2 * .pi * 440 * Double(index) / Double(sampleRate)) * 8_000)
            withUnsafeBytes(of: value.littleEndian) { samples.append(contentsOf: $0) }
        }
        func le32(_ value: Int) -> Data { withUnsafeBytes(of: UInt32(value).littleEndian) { Data($0) } }
        func le16(_ value: Int) -> Data { withUnsafeBytes(of: UInt16(value).littleEndian) { Data($0) } }
        var wav = Data("RIFF".utf8) + le32(36 + samples.count) + Data("WAVE".utf8)
        wav += Data("fmt ".utf8) + le32(16) + le16(1) + le16(1) + le32(sampleRate) + le32(sampleRate * 2) + le16(2) + le16(16)
        wav += Data("data".utf8) + le32(samples.count) + samples
        return wav
    }
}
