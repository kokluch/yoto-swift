import Foundation
import Testing
@testable import YotoRealtime

struct MQTTCodecTests {
    @Test func encodesConnectWithCredentials() {
        let data = MQTTCodec.encode(.connect(clientID: "DASHabc", username: "u", password: "p", keepAlive: 300))
        let bytes = [UInt8](data)

        #expect(bytes[0] == 0x10)
        #expect(Int(bytes[1]) == bytes.count - 2)
        #expect(Array(bytes[2...7]) == [0, 4] + Array("MQTT".utf8))
        #expect(bytes[8] == 4)
        #expect(bytes[9] == 0b1100_0010)
        #expect(Array(bytes[10...11]) == [0x01, 0x2C])
        #expect(String(decoding: bytes.suffix(1), as: UTF8.self) == "p")
    }

    @Test func roundTripsPublishWithAndWithoutPacketID() throws {
        for packetID in [nil, UInt16(7)] {
            var buffer = MQTTCodec.encode(.publish(topic: "device/x/command/volume/set", payload: Data(#"{"volume":3}"#.utf8), packetID: packetID))
            let packets = try MQTTCodec.decode(&buffer)
            #expect(packets == [.publish(topic: "device/x/command/volume/set", payload: Data(#"{"volume":3}"#.utf8), packetID: packetID)])
            #expect(buffer.isEmpty)
        }
    }

    @Test func encodesLongRemainingLengths() throws {
        let payload = Data(repeating: 0x41, count: 300)
        var buffer = MQTTCodec.encode(.publish(topic: "t", payload: payload, packetID: nil))
        #expect([UInt8](buffer)[1] & 0x80 != 0)
        #expect(try MQTTCodec.decode(&buffer) == [.publish(topic: "t", payload: payload, packetID: nil)])
    }

    @Test func keepsPartialPacketsForTheNextMessage() throws {
        let full = MQTTCodec.encode(.connectAck(returnCode: 0)) + MQTTCodec.encode(.pingResponse)
        var buffer = full.prefix(3)
        #expect(try MQTTCodec.decode(&buffer) == [])
        buffer += full.dropFirst(3)
        #expect(try MQTTCodec.decode(&buffer) == [.connectAck(returnCode: 0), .pingResponse])
    }

    @Test func decodesSubscribeAck() throws {
        var buffer = Data([0x90, 0x03, 0x00, 0x01, 0x01])
        #expect(try MQTTCodec.decode(&buffer) == [.subscribeAck(packetID: 1)])
    }
}

struct PlayerStateTests {
    @Test func mergesEventsAndStatus() {
        var state = PlayerState()
        state.merge(topic: "device/x/data/events", payload: Data(#"{"volume":5,"volumeMax":12,"cardId":"9QP9d","playbackStatus":"playing","trackTitle":"Le Loup","position":42,"trackLength":268}"#.utf8))
        state.merge(topic: "device/x/data/status", payload: Data(#"{"status":{"batteryLevelPercentage":81,"isCharging":false}}"#.utf8))

        #expect(state.volume == 5)
        #expect(state.maxVolume == 12)
        #expect(state.cardId == "9QP9d")
        #expect(state.isPlaying)
        #expect(state.trackTitle == "Le Loup")
        #expect(state.trackLength == 268)
        #expect(state.batteryLevel == 81)
        #expect(state.isCharging == false)
    }

    @Test func buildsCommandTopicsAndPayloads() throws {
        #expect(PlayerCommand.setVolume(4).topicSuffix == "volume/set")
        let play = PlayerCommand.play(cardId: "9QP9d", chapterKey: "02", trackKey: "01")
        #expect(play.topicSuffix == "card/start")
        #expect(play.payload["uri"] as? String == "https://yoto.io/9QP9d")
        #expect(play.payload["chapterKey"] as? String == "02")
        #expect(PlayerCommand.setNightLight(red: 255, green: 0, blue: 10).payload["r"] as? UInt8 == 255)
    }
}
