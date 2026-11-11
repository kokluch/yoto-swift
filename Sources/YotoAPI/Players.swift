import Foundation

/// A Yoto player of the family (GET /device-v2/devices/mine).
public struct Player: Sendable, Identifiable, Hashable {
    public let deviceId: String
    public let name: String
    public let isOnline: Bool
    /// "mini", "v3"…
    public let family: String?
    public let generation: String?

    public var id: String { deviceId }

    public init(deviceId: String, name: String, isOnline: Bool = false, family: String? = nil, generation: String? = nil) {
        self.deviceId = deviceId
        self.name = name
        self.isOnline = isOnline
        self.family = family
        self.generation = generation
    }

    init?(json: [String: JSONValue]) {
        guard let deviceId = json["deviceId"]?.stringValue else { return nil }
        self.deviceId = deviceId
        name = json["name"]?.stringValue ?? ""
        isOnline = json["online"] == .bool(true)
        family = json["deviceFamily"]?.stringValue ?? json["formFactor"]?.stringValue
        generation = json["generation"]?.stringValue
    }
}

/// A player's configuration, edited without losing the fields this library does not model.
/// Yoto sends and expects most values as strings ("16", "07:30", "#ff0000").
public struct PlayerSettings: Sendable, Equatable {
    public let deviceId: String
    public var name: String
    var config: [String: JSONValue]

    init(deviceId: String, name: String, config: [String: JSONValue]) {
        self.deviceId = deviceId
        self.name = name
        self.config = config
    }

    /// Maximum volume during the day, 0 to 16.
    public var maxVolume: Int {
        get { int("maxVolumeLimit") ?? 16 }
        set { config["maxVolumeLimit"] = .string(String(min(16, max(0, newValue)))) }
    }

    /// Maximum volume at night, 0 to 16.
    public var nightMaxVolume: Int {
        get { int("nightMaxVolumeLimit") ?? 16 }
        set { config["nightMaxVolumeLimit"] = .string(String(min(16, max(0, newValue)))) }
    }

    /// "HH:mm" when day mode starts.
    public var dayStart: String {
        get { config["dayTime"]?.stringValue ?? "07:00" }
        set { config["dayTime"] = .string(newValue) }
    }

    /// "HH:mm" when night mode starts.
    public var nightStart: String {
        get { config["nightTime"]?.stringValue ?? "19:00" }
        set { config["nightTime"] = .string(newValue) }
    }

    /// Night light color during the day, "#rrggbb".
    public var dayLightColor: String {
        get { config["ambientColour"]?.stringValue ?? "#40bfd9" }
        set { config["ambientColour"] = .string(newValue) }
    }

    /// Night light color at night, "#rrggbb".
    public var nightLightColor: String {
        get { config["nightAmbientColour"]?.stringValue ?? "#ff8500" }
        set { config["nightAmbientColour"] = .string(newValue) }
    }

    /// Stored as the string "true" / "false", like every other value.
    public var repeatsAll: Bool {
        get { [.bool(true), .string("true"), .string("1")].contains(config["repeatAll"]) }
        set { config["repeatAll"] = .string(newValue ? "true" : "false") }
    }

    /// Body for `PUT /device-v2/{deviceId}/config`: the whole config, so nothing is reset.
    var updateBody: [String: JSONValue] {
        ["name": .string(name), "config": .object(config)]
    }

    private func int(_ key: String) -> Int? {
        switch config[key] {
        case .string(let value): Int(value)
        case .number(let value): Int(value)
        default: nil
        }
    }

    init?(response json: [String: JSONValue], deviceId: String, fallbackName: String) {
        let device = json["device"]?.objectValue ?? json
        guard let config = device["config"]?.objectValue else { return nil }
        self.init(deviceId: deviceId, name: device["name"]?.stringValue ?? fallbackName, config: config)
    }
}

extension YotoClient {
    /// The family's players.
    public func players() async throws -> [Player] {
        let json = try await getJSON("device-v2/devices/mine")
        return (json["devices"]?.arrayValue ?? []).compactMap { $0.objectValue.flatMap(Player.init(json:)) }
    }

    public func settings(of player: Player) async throws -> PlayerSettings {
        let json = try await getJSON("device-v2/\(player.deviceId)/config")
        guard let settings = PlayerSettings(response: json, deviceId: player.deviceId, fallbackName: player.name) else {
            throw YotoAPIError.invalidResponse
        }
        return settings
    }

    public func update(_ settings: PlayerSettings) async throws {
        try await putJSON("device-v2/\(settings.deviceId)/config", body: settings.updateBody)
    }
}
