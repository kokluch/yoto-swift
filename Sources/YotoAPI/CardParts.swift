import Foundation

// The levels of a card below the top (see yoto.dev's card content schema). Each keeps the
// fields it doesn't model (see FieldCoding.swift). Initializers are in extensions so the
// memberwise ones stay available.

/// `content`: the chapters and how they play.
struct CardContent: Sendable, Hashable {
    var chapters: [Chapter] = []
    var playbackType: String?
    var config: CardConfig?
    var editSettings: EditSettings?
    var unknown = UnknownFields()

    enum CodingKeys: String, CodingKey, CaseIterable {
        case chapters, playbackType, config, editSettings
    }

    mutating func updateConfig(_ change: (inout CardConfig) -> Void) {
        var config = config ?? CardConfig()
        change(&config)
        self.config = config
    }

    mutating func updateEditSettings(_ change: (inout EditSettings) -> Void) {
        var settings = editSettings ?? EditSettings()
        change(&settings)
        editSettings = settings
    }
}

extension CardContent: Codable {
    init(from decoder: any Decoder) throws {
        var fields = try FieldReader(decoder, keyedBy: CodingKeys.self)
        chapters = try fields.require([Chapter].self, .chapters) ?? []
        playbackType = fields.string(.playbackType)
        config = fields.decode(CardConfig.self, .config)
        editSettings = fields.decode(EditSettings.self, .editSettings)
        unknown = fields.unknown
    }

    func encode(to encoder: any Encoder) throws {
        var fields = FieldWriter(encoder, keyedBy: CodingKeys.self)
        try fields.write(chapters, .chapters)
        try fields.write(playbackType, .playbackType)
        try fields.write(config, .config)
        try fields.write(editSettings, .editSettings)
        try fields.finish(with: unknown)
    }
}

/// `content.config`: playback options.
struct CardConfig: Sendable, Hashable {
    var resumeTimeout: Double?
    /// Older name of `resumeTimeout`, still found on some cards.
    var resumeTime: Double?
    var shuffle: [ShuffleRange]?
    var autoadvance: String?
    var onlineOnly: Bool?
    var unknown = UnknownFields()

    enum CodingKeys: String, CodingKey, CaseIterable {
        case resumeTimeout, resumeTime, shuffle, autoadvance, onlineOnly
    }
}

extension CardConfig: Codable {
    init(from decoder: any Decoder) throws {
        var fields = try FieldReader(decoder, keyedBy: CodingKeys.self)
        resumeTimeout = fields.number(.resumeTimeout)
        resumeTime = fields.number(.resumeTime)
        shuffle = fields.decode([ShuffleRange].self, .shuffle)
        autoadvance = fields.string(.autoadvance)
        onlineOnly = fields.bool(.onlineOnly)
        unknown = fields.unknown
    }

    func encode(to encoder: any Encoder) throws {
        var fields = FieldWriter(encoder, keyedBy: CodingKeys.self)
        try fields.write(resumeTimeout, .resumeTimeout)
        try fields.write(resumeTime, .resumeTime)
        try fields.write(shuffle, .shuffle)
        try fields.write(autoadvance, .autoadvance)
        try fields.write(onlineOnly, .onlineOnly)
        try fields.finish(with: unknown)
    }
}

/// One entry of `content.config.shuffle`: chapters `start…end` play in random order.
struct ShuffleRange: Sendable, Hashable {
    var start: Double?
    var end: Double?
    var limit: Double?
    var unknown = UnknownFields()

    enum CodingKeys: String, CodingKey, CaseIterable {
        case start, end, limit
    }
}

extension ShuffleRange: Codable {
    init(from decoder: any Decoder) throws {
        var fields = try FieldReader(decoder, keyedBy: CodingKeys.self)
        start = fields.number(.start)
        end = fields.number(.end)
        limit = fields.number(.limit)
        unknown = fields.unknown
    }

    func encode(to encoder: any Encoder) throws {
        var fields = FieldWriter(encoder, keyedBy: CodingKeys.self)
        try fields.write(start, .start)
        try fields.write(end, .end)
        try fields.write(limit, .limit)
        try fields.finish(with: unknown)
    }
}

/// `content.editSettings` (undocumented): how the Yoto app edits the card.
struct EditSettings: Sendable, Hashable {
    /// "disabled" hides track numbers on the player.
    var autoOverlayLabels: String?
    var unknown = UnknownFields()

    enum CodingKeys: String, CodingKey, CaseIterable {
        case autoOverlayLabels
    }
}

extension EditSettings: Codable {
    init(from decoder: any Decoder) throws {
        var fields = try FieldReader(decoder, keyedBy: CodingKeys.self)
        autoOverlayLabels = fields.string(.autoOverlayLabels)
        unknown = fields.unknown
    }

    func encode(to encoder: any Encoder) throws {
        var fields = FieldWriter(encoder, keyedBy: CodingKeys.self)
        try fields.write(autoOverlayLabels, .autoOverlayLabels)
        try fields.finish(with: unknown)
    }
}

/// `metadata`: details shown in the Yoto app.
struct CardMetadata: Sendable, Hashable {
    var description: String?
    var cover: CardCover?
    var media: CardMedia?
    var category: String?
    var minAge: Double?
    var maxAge: Double?
    var languages: [String]?
    var author: String?
    var readBy: String?
    var genres: [String]?
    var copyright: String?
    var unknown = UnknownFields()

    enum CodingKeys: String, CodingKey, CaseIterable {
        case description, cover, media, category, minAge, maxAge, languages, author, readBy, genres, copyright
    }
}

extension CardMetadata: Codable {
    init(from decoder: any Decoder) throws {
        var fields = try FieldReader(decoder, keyedBy: CodingKeys.self)
        description = fields.string(.description)
        cover = fields.decode(CardCover.self, .cover)
        media = fields.decode(CardMedia.self, .media)
        category = fields.string(.category)
        minAge = fields.number(.minAge)
        maxAge = fields.number(.maxAge)
        languages = fields.strings(.languages)
        author = fields.string(.author)
        readBy = fields.string(.readBy)
        genres = fields.strings(.genres)
        copyright = fields.string(.copyright)
        unknown = fields.unknown
    }

    func encode(to encoder: any Encoder) throws {
        var fields = FieldWriter(encoder, keyedBy: CodingKeys.self)
        try fields.write(description, .description)
        try fields.write(cover, .cover)
        try fields.write(media, .media)
        try fields.write(category, .category)
        try fields.write(minAge, .minAge)
        try fields.write(maxAge, .maxAge)
        try fields.write(languages, .languages)
        try fields.write(author, .author)
        try fields.write(readBy, .readBy)
        try fields.write(genres, .genres)
        try fields.write(copyright, .copyright)
        try fields.finish(with: unknown)
    }
}

/// `metadata.cover`.
struct CardCover: Sendable, Hashable {
    var imageL: String?
    var unknown = UnknownFields()

    enum CodingKeys: String, CodingKey, CaseIterable {
        case imageL
    }
}

extension CardCover: Codable {
    init(from decoder: any Decoder) throws {
        var fields = try FieldReader(decoder, keyedBy: CodingKeys.self)
        imageL = fields.string(.imageL)
        unknown = fields.unknown
    }

    func encode(to encoder: any Encoder) throws {
        var fields = FieldWriter(encoder, keyedBy: CodingKeys.self)
        try fields.write(imageL, .imageL)
        try fields.finish(with: unknown)
    }
}

/// `metadata.media`: totals of the tracks, written from them (what Yoto sent isn't compared).
struct CardMedia: Sendable, Hashable {
    @LocalOnly var duration: Double = 0
    @LocalOnly var fileSize: Double = 0
    var unknown = UnknownFields()

    enum CodingKeys: String, CodingKey, CaseIterable {
        case duration, fileSize
    }
}

extension CardMedia: Codable {
    init(from decoder: any Decoder) throws {
        var fields = try FieldReader(decoder, keyedBy: CodingKeys.self)
        duration = fields.number(.duration) ?? 0
        fileSize = fields.number(.fileSize) ?? 0
        unknown = fields.unknown
    }

    func encode(to encoder: any Encoder) throws {
        var fields = FieldWriter(encoder, keyedBy: CodingKeys.self)
        try fields.write(duration, .duration)
        try fields.write(fileSize, .fileSize)
        try fields.finish(with: unknown)
    }
}
