import Foundation

/// Just enough MQTT 3.1.1 to talk to Yoto players: connect, subscribe, publish, keep alive.
enum MQTTPacket: Equatable {
    case connect(clientID: String, username: String, password: String, keepAlive: UInt16)
    case connectAck(returnCode: UInt8)
    case subscribe(packetID: UInt16, topics: [String])
    case subscribeAck(packetID: UInt16)
    case publish(topic: String, payload: Data, packetID: UInt16?)
    case publishAck(packetID: UInt16)
    case pingRequest
    case pingResponse
    case disconnect
}

enum MQTTCodecError: Error, Equatable {
    case malformed
}

enum MQTTCodec {
    static func encode(_ packet: MQTTPacket) -> Data {
        switch packet {
        case .connect(let clientID, let username, let password, let keepAlive):
            var body = string("MQTT")
            body.append(4)  // Protocol level 3.1.1.
            body.append(0b1100_0010)  // Username, password, clean session.
            body += uint16(keepAlive)
            body += string(clientID) + string(username) + string(password)
            return frame(0x10, body)
        case .connectAck(let returnCode):
            return frame(0x20, Data([0, returnCode]))
        case .subscribe(let packetID, let topics):
            var body = uint16(packetID)
            for topic in topics {
                body += string(topic)
                body.append(1)  // QoS 1.
            }
            return frame(0x82, body)
        case .subscribeAck(let packetID):
            return frame(0x90, uint16(packetID) + Data([1]))
        case .publish(let topic, let payload, let packetID):
            var body = string(topic)
            if let packetID { body += uint16(packetID) }
            body += payload
            return frame(packetID == nil ? 0x30 : 0x32, body)
        case .publishAck(let packetID):
            return frame(0x40, uint16(packetID))
        case .pingRequest:
            return Data([0xC0, 0])
        case .pingResponse:
            return Data([0xD0, 0])
        case .disconnect:
            return Data([0xE0, 0])
        }
    }

    /// Decodes every complete packet at the start of `buffer`, removing them from it.
    /// Bytes of an incomplete packet stay in the buffer for the next WebSocket message.
    static func decode(_ buffer: inout Data) throws -> [MQTTPacket] {
        var packets: [MQTTPacket] = []
        while let (header, body, length) = try nextFrame(in: buffer) {
            buffer.removeFirst(length)
            packets.append(try packet(header: header, body: body))
        }
        return packets
    }

    private static func nextFrame(in buffer: Data) throws -> (header: UInt8, body: Data, length: Int)? {
        let bytes = [UInt8](buffer)
        guard bytes.count >= 2 else { return nil }
        var multiplier = 1
        var remaining = 0
        var index = 1
        while true {
            guard index < bytes.count else { return nil }
            let byte = bytes[index]
            remaining += Int(byte & 0x7F) * multiplier
            index += 1
            if byte & 0x80 == 0 { break }
            multiplier *= 128
            guard multiplier <= 128 * 128 * 128 else { throw MQTTCodecError.malformed }
        }
        guard bytes.count >= index + remaining else { return nil }
        return (bytes[0], Data(bytes[index..<index + remaining]), index + remaining)
    }

    private static func packet(header: UInt8, body: Data) throws -> MQTTPacket {
        let bytes = [UInt8](body)
        switch header >> 4 {
        case 2:
            guard bytes.count >= 2 else { throw MQTTCodecError.malformed }
            return .connectAck(returnCode: bytes[1])
        case 3:
            let qos = (header >> 1) & 0b11
            guard bytes.count >= 2 else { throw MQTTCodecError.malformed }
            let topicLength = Int(bytes[0]) << 8 | Int(bytes[1])
            var index = 2 + topicLength
            guard bytes.count >= index else { throw MQTTCodecError.malformed }
            let topic = String(decoding: bytes[2..<index], as: UTF8.self)
            var packetID: UInt16?
            if qos > 0 {
                guard bytes.count >= index + 2 else { throw MQTTCodecError.malformed }
                packetID = UInt16(bytes[index]) << 8 | UInt16(bytes[index + 1])
                index += 2
            }
            return .publish(topic: topic, payload: Data(bytes[index...]), packetID: packetID)
        case 4:
            guard bytes.count >= 2 else { throw MQTTCodecError.malformed }
            return .publishAck(packetID: UInt16(bytes[0]) << 8 | UInt16(bytes[1]))
        case 9:
            guard bytes.count >= 2 else { throw MQTTCodecError.malformed }
            return .subscribeAck(packetID: UInt16(bytes[0]) << 8 | UInt16(bytes[1]))
        case 12:
            return .pingRequest
        case 13:
            return .pingResponse
        case 14:
            return .disconnect
        default:
            throw MQTTCodecError.malformed
        }
    }

    private static func frame(_ header: UInt8, _ body: Data) -> Data {
        var data = Data([header])
        var length = body.count
        repeat {
            var byte = UInt8(length % 128)
            length /= 128
            if length > 0 { byte |= 0x80 }
            data.append(byte)
        } while length > 0
        return data + body
    }

    private static func string(_ value: String) -> Data {
        let utf8 = Data(value.utf8)
        return uint16(UInt16(utf8.count)) + utf8
    }

    private static func uint16(_ value: UInt16) -> Data {
        Data([UInt8(value >> 8), UInt8(value & 0xFF)])
    }
}
