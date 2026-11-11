import Foundation
import Testing
@testable import YotoAPI

struct PlayerTests {
    private func client(_ transport: StubTransport) -> YotoClient {
        let store = TokenStore(
            oauth: OAuthClient(configuration: Fixtures.configuration, transport: transport),
            persistence: InMemoryTokenPersistence(TokenSet(accessToken: "A1", refreshToken: "R1", expiresAt: .distantFuture))
        )
        return YotoClient(configuration: Fixtures.configuration, tokens: store, transport: transport)
    }

    private let configJSON = #"""
    {"device":{"deviceId":"P1","online":true,"config":{"maxVolumeLimit":"12","nightMaxVolumeLimit":"6",
      "dayTime":"07:30","nightTime":"19:30","ambientColour":"#ff0000","nightAmbientColour":"#0000ff",
      "repeatAll":"true","alarms":"[]","clockFace":"digital"}}}
    """#

    @Test func listsPlayersAndReadsSettings() async throws {
        let transport = StubTransport([
            "/device-v2/devices/mine": [(200, #"{"devices":[{"deviceId":"P1","name":"Chambre","online":true,"deviceFamily":"mini","generation":"gen3"}]}"#)],
            "/device-v2/P1/config": [(200, configJSON)],
        ])
        let yoto = client(transport)

        let players = try await yoto.players()
        let player = try #require(players.first)
        #expect(player.name == "Chambre")
        #expect(player.isOnline)
        #expect(player.family == "mini")

        let settings = try await yoto.settings(of: player)
        #expect(settings.name == "Chambre")
        #expect(settings.maxVolume == 12)
        #expect(settings.nightMaxVolume == 6)
        #expect(settings.dayStart == "07:30")
        #expect(settings.nightLightColor == "#0000ff")
        #expect(settings.repeatsAll)
    }

    @Test func updateSendsTheWholeConfigWithChanges() async throws {
        let transport = StubTransport([
            "/device-v2/P1/config": [(200, configJSON), (200, #"{"status":"ok"}"#)],
        ])
        let yoto = client(transport)
        let player = Player(json: ["deviceId": .string("P1"), "name": .string("Chambre")])!
        var settings = try await yoto.settings(of: player)
        settings.maxVolume = 20
        settings.nightStart = "20:00"

        try await yoto.update(settings)

        let put = try #require(await transport.requests.last)
        #expect(put.httpMethod == "PUT")
        let body = try JSONDecoder().decode(JSONValue.self, from: try #require(put.httpBody)).objectValue
        #expect(body?.value(at: ["config", "maxVolumeLimit"]) == .string("16"))
        #expect(body?.value(at: ["config", "nightTime"]) == .string("20:00"))
        #expect(body?.value(at: ["config", "clockFace"]) == .string("digital"))
        #expect(body?["name"] == .string("Chambre"))
    }
}
