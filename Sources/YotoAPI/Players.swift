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
}

extension Player: Decodable {
    private enum CodingKeys: String, CodingKey {
        case deviceId, name, online, deviceFamily, formFactor, generation
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        deviceId = try container.decode(String.self, forKey: .deviceId)
        // Display data: tolerate unexpected shapes.
        name = (try? container.decodeIfPresent(String.self, forKey: .name)) ?? ""
        isOnline = (try? container.decodeIfPresent(Bool.self, forKey: .online)) == true
        family = (try? container.decodeIfPresent(String.self, forKey: .deviceFamily))
            ?? (try? container.decodeIfPresent(String.self, forKey: .formFactor))
        generation = try? container.decodeIfPresent(String.self, forKey: .generation)
    }
}

/// A player's configuration, edited without losing the fields this library does not model.
/// Yoto sends and expects most values as strings ("16", "07:30", "#ff0000").
public struct PlayerSettings: Sendable, Equatable {
    public let deviceId: String
    public var name: String
    var config: PlayerConfig

    /// Maximum volume during the day, 0 to 16.
    public var maxVolume: Int {
        get { config.maxVolumeLimit.flatMap(Int.init) ?? 16 }
        set { config.maxVolumeLimit = String(min(16, max(0, newValue))) }
    }

    /// Maximum volume at night, 0 to 16.
    public var nightMaxVolume: Int {
        get { config.nightMaxVolumeLimit.flatMap(Int.init) ?? 16 }
        set { config.nightMaxVolumeLimit = String(min(16, max(0, newValue))) }
    }

    /// "HH:mm" when day mode starts.
    public var dayStart: String {
        get { config.dayTime ?? "07:00" }
        set { config.dayTime = newValue }
    }

    /// "HH:mm" when night mode starts.
    public var nightStart: String {
        get { config.nightTime ?? "19:00" }
        set { config.nightTime = newValue }
    }

    /// Night light color during the day, "#rrggbb".
    public var dayLightColor: String {
        get { config.ambientColour ?? "#40bfd9" }
        set { config.ambientColour = newValue }
    }

    /// Night light color at night, "#rrggbb".
    public var nightLightColor: String {
        get { config.nightAmbientColour ?? "#ff8500" }
        set { config.nightAmbientColour = newValue }
    }

    /// Stored as the string "true" / "false", like every other value.
    public var repeatsAll: Bool {
        get { ["true", "1"].contains(config.repeatAll) }
        set { config.repeatAll = newValue ? "true" : "false" }
    }

    /// Body for `PUT /device-v2/{deviceId}/config`: the whole config, so nothing is reset.
    var updateBody: UpdateBody { UpdateBody(name: name, config: config) }

    struct UpdateBody: Encodable {
        let name: String
        let config: PlayerConfig
    }
}

/// `config` of a player; values are read as text, as Yoto writes them.
struct PlayerConfig: Sendable, Hashable {
    var maxVolumeLimit: String?
    var nightMaxVolumeLimit: String?
    var dayTime: String?
    var nightTime: String?
    var ambientColour: String?
    var nightAmbientColour: String?
    var repeatAll: String?
    var unknown = UnknownFields()

    enum CodingKeys: String, CodingKey, CaseIterable {
        case maxVolumeLimit, nightMaxVolumeLimit, dayTime, nightTime, ambientColour, nightAmbientColour, repeatAll
    }
}

extension PlayerConfig: Codable {
    init(from decoder: any Decoder) throws {
        var fields = try FieldReader(decoder, keyedBy: CodingKeys.self)
        maxVolumeLimit = fields.string(.maxVolumeLimit)
        nightMaxVolumeLimit = fields.string(.nightMaxVolumeLimit)
        dayTime = fields.string(.dayTime)
        nightTime = fields.string(.nightTime)
        ambientColour = fields.string(.ambientColour)
        nightAmbientColour = fields.string(.nightAmbientColour)
        repeatAll = fields.string(.repeatAll)
        unknown = fields.unknown
    }

    func encode(to encoder: any Encoder) throws {
        var fields = FieldWriter(encoder, keyedBy: CodingKeys.self)
        try fields.write(maxVolumeLimit, .maxVolumeLimit)
        try fields.write(nightMaxVolumeLimit, .nightMaxVolumeLimit)
        try fields.write(dayTime, .dayTime)
        try fields.write(nightTime, .nightTime)
        try fields.write(ambientColour, .ambientColour)
        try fields.write(nightAmbientColour, .nightAmbientColour)
        try fields.write(repeatAll, .repeatAll)
        try fields.finish(with: unknown)
    }
}

/// `GET /device-v2/{deviceId}/config`: `{ "device": { "name", "config" } }` (or the device itself).
private struct PlayerConfigResponse: Decodable {
    struct Device: Decodable {
        let name: String?
        let config: PlayerConfig?
    }

    let device: Device?
    let name: String?
    let config: PlayerConfig?
}

private struct DevicesResponse: Decodable {
    let devices: [Lossy<Player>]?
}

extension YotoClient {
    /// The family's players.
    public func players() async throws -> [Player] {
        try await get("device-v2/devices/mine", as: DevicesResponse.self).devices?.compactMap(\.value) ?? []
    }

    public func settings(of player: Player) async throws -> PlayerSettings {
        let response = try await get("device-v2/\(player.deviceId)/config", as: PlayerConfigResponse.self)
        guard let config = response.device?.config ?? response.config else { throw YotoAPIError.invalidResponse }
        return PlayerSettings(
            deviceId: player.deviceId,
            name: response.device?.name ?? response.name ?? player.name,
            config: config
        )
    }

    public func update(_ settings: PlayerSettings) async throws {
        try await put("device-v2/\(settings.deviceId)/config", body: settings.updateBody)
    }
}
