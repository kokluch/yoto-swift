import Foundation

/// A command for a Yoto player, sent over MQTT.
public enum PlayerCommand: Sendable, Equatable {
    case requestStatus
    case requestEvents
    case setVolume(Int)
    /// Plays a card, optionally from a given chapter and track key.
    case play(cardId: String, chapterKey: String? = nil, trackKey: String? = nil)
    case pause
    case resume
    case stop
    case setNightLight(red: UInt8, green: UInt8, blue: UInt8)
    case setSleepTimer(seconds: Int)

    var topicSuffix: String {
        switch self {
        case .requestStatus: "status/request"
        case .requestEvents: "events/request"
        case .setVolume: "volume/set"
        case .play: "card/start"
        case .pause: "card/pause"
        case .resume: "card/resume"
        case .stop: "card/stop"
        case .setNightLight: "ambients/set"
        case .setSleepTimer: "sleep-timer/set"
        }
    }

    var payload: [String: Any] {
        switch self {
        case .requestStatus, .requestEvents, .pause, .resume, .stop:
            return [:]
        case .setVolume(let volume):
            return ["volume": volume]
        case .play(let cardId, let chapterKey, let trackKey):
            var payload: [String: Any] = [
                "uri": "https://yoto.io/\(cardId)", "secondsIn": 0, "cutOff": 0, "anyButtonStop": false,
            ]
            if let chapterKey { payload["chapterKey"] = chapterKey }
            if let trackKey { payload["trackKey"] = trackKey }
            return payload
        case .setNightLight(let red, let green, let blue):
            return ["r": red, "g": green, "b": blue]
        case .setSleepTimer(let seconds):
            return ["seconds": seconds]
        }
    }
}

/// Latest known state of a player, merged from its "events" and "status" messages.
public struct PlayerState: Sendable, Equatable {
    public var volume: Int?
    public var maxVolume: Int?
    public var batteryLevel: Int?
    public var isCharging: Bool?
    public var cardId: String?
    public var playbackStatus: String?
    public var chapterTitle: String?
    public var trackTitle: String?
    public var position: Double?
    public var trackLength: Double?

    public init() {}

    public var isPlaying: Bool { playbackStatus == "playing" }

    /// Reads one MQTT message; unknown fields are ignored.
    mutating func merge(topic: String, payload: Data) {
        guard let json = try? JSONSerialization.jsonObject(with: payload) as? [String: Any] else { return }
        let values = topic.hasSuffix("/data/status") ? (json["status"] as? [String: Any] ?? json) : json
        if let value = Self.int(values["volume"] ?? values["userVolume"]) { volume = value }
        if let value = Self.int(values["volumeMax"] ?? values["maxVolume"]) { maxVolume = value }
        if let value = Self.int(values["batteryLevel"] ?? values["batteryLevelPercentage"]) { batteryLevel = value }
        if let value = values["isCharging"] as? Bool ?? Self.int(values["charging"]).map({ $0 != 0 }) { isCharging = value }
        if let value = values["cardId"] as? String ?? values["activeCard"] as? String { cardId = value == "none" ? nil : value }
        if let value = values["playbackStatus"] as? String { playbackStatus = value }
        if let value = values["chapterTitle"] as? String { chapterTitle = value }
        if let value = values["trackTitle"] as? String { trackTitle = value }
        if let value = Self.double(values["position"]) { position = value }
        if let value = Self.double(values["trackLength"]) { trackLength = value }
    }

    private static func int(_ value: Any?) -> Int? {
        switch value {
        case let value as Int: value
        case let value as Double: Int(value)
        case let value as String: Int(value)
        default: nil
        }
    }

    private static func double(_ value: Any?) -> Double? {
        switch value {
        case let value as Double: value
        case let value as Int: Double(value)
        case let value as String: Double(value)
        default: nil
        }
    }
}

public enum PlayerConnectionError: Error, Equatable {
    case refused(returnCode: UInt8)
    case notConnected
}

/// Live connection to one player through Yoto's MQTT broker (WebSocket, JWT custom authorizer).
public actor PlayerConnection {
    public static let brokerURL = URL(string: "wss://aqrphjqbp3u2z-ats.iot.eu-west-2.amazonaws.com/mqtt")!
    /// Yoto asks clients to request events at least every 4 min 55 s to keep receiving them.
    private static let keepAliveInterval: Duration = .seconds(240)

    public nonisolated let states: AsyncStream<PlayerState>
    private let stateContinuation: AsyncStream<PlayerState>.Continuation

    private let deviceId: String
    private let accessToken: @Sendable () async throws -> String
    private var socket: URLSessionWebSocketTask?
    private var buffer = Data()
    private var state = PlayerState()
    private var nextPacketID: UInt16 = 1
    private var loops: [Task<Void, Never>] = []

    public init(deviceId: String, accessToken: @escaping @Sendable () async throws -> String) {
        self.deviceId = deviceId
        self.accessToken = accessToken
        (states, stateContinuation) = AsyncStream.makeStream(bufferingPolicy: .bufferingNewest(1))
    }

    public func connect() async throws {
        disconnect()
        let socket = URLSession.shared.webSocketTask(with: Self.brokerURL, protocols: ["mqtt"])
        self.socket = socket
        socket.resume()

        try await write(.connect(
            clientID: "DASH\(deviceId)",
            username: "\(deviceId)?x-amz-customauthorizer-name=PublicJWTAuthorizer",
            password: try await accessToken(),
            keepAlive: 300
        ))
        try await waitForConnectAck()

        let base = "device/\(deviceId)"
        try await write(.subscribe(packetID: makePacketID(), topics: ["\(base)/data/events", "\(base)/data/status", "\(base)/response"]))
        loops.append(Task { await self.receiveLoop() })
        loops.append(Task { await self.keepAliveLoop() })
        try await send(.requestEvents)
        try await send(.requestStatus)
    }

    public func send(_ command: PlayerCommand) async throws {
        guard socket != nil else { throw PlayerConnectionError.notConnected }
        let payload = try JSONSerialization.data(withJSONObject: command.payload)
        try await write(.publish(topic: "device/\(deviceId)/command/\(command.topicSuffix)", payload: payload, packetID: nil))
    }

    public func disconnect() {
        loops.forEach { $0.cancel() }
        loops.removeAll()
        if let socket {
            socket.send(.data(MQTTCodec.encode(.disconnect))) { _ in }
            socket.cancel(with: .normalClosure, reason: nil)
        }
        socket = nil
        buffer.removeAll()
    }

    // MARK: - Private

    private func waitForConnectAck() async throws {
        while true {
            for packet in try await readPackets() {
                if case .connectAck(let returnCode) = packet {
                    guard returnCode == 0 else { throw PlayerConnectionError.refused(returnCode: returnCode) }
                    return
                }
            }
        }
    }

    private func receiveLoop() async {
        while !Task.isCancelled {
            guard let packets = try? await readPackets() else {
                stateContinuation.yield(state)
                return
            }
            for packet in packets {
                switch packet {
                case .publish(let topic, let payload, let packetID):
                    state.merge(topic: topic, payload: payload)
                    stateContinuation.yield(state)
                    if let packetID { try? await write(.publishAck(packetID: packetID)) }
                default:
                    break
                }
            }
        }
    }

    private func keepAliveLoop() async {
        while !Task.isCancelled {
            try? await Task.sleep(for: Self.keepAliveInterval)
            guard !Task.isCancelled else { return }
            try? await write(.pingRequest)
            try? await send(.requestEvents)
        }
    }

    private func readPackets() async throws -> [MQTTPacket] {
        guard let socket else { throw PlayerConnectionError.notConnected }
        switch try await socket.receive() {
        case .data(let data): buffer += data
        case .string(let text): buffer += Data(text.utf8)
        @unknown default: break
        }
        return try MQTTCodec.decode(&buffer)
    }

    private func write(_ packet: MQTTPacket) async throws {
        guard let socket else { throw PlayerConnectionError.notConnected }
        try await socket.send(.data(MQTTCodec.encode(packet)))
    }

    private func makePacketID() -> UInt16 {
        defer { nextPacketID = nextPacketID == .max ? 1 : nextPacketID + 1 }
        return nextPacketID
    }
}
