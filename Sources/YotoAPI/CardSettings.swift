import Foundation

/// What the player does when a track ends (`content.config.autoadvance`).
public enum EndOfTrackBehavior: String, Sendable, CaseIterable {
    case next
    case `repeat`
    case none
}

/// `metadata.category` values accepted by Yoto.
public enum CardCategory: String, Sendable, CaseIterable {
    case none, stories, music, radio, podcast, sfx, activities, alarms
}

extension Card {
    /// Yoto's default resume window (30 days) when "always play from start" is off.
    static let defaultResumeTimeout: Double = 2_592_000

    // MARK: Playback

    /// Restart from the first track every time (`resumeTimeout` 0).
    public var playsFromStart: Bool {
        get { content.config?.resumeTimeout == 0 || content.config?.resumeTime == 0 }
        set {
            content.updateConfig {
                $0.resumeTimeout = newValue ? 0 : Self.defaultResumeTimeout
                $0.resumeTime = nil
            }
        }
    }

    /// Random track order on each play (Yoto players only, not the app).
    public var isShuffled: Bool {
        get { !(content.config?.shuffle ?? []).isEmpty }
        set {
            let range = shuffleRange
            content.updateConfig { $0.shuffle = newValue ? [range] : nil }
        }
    }

    /// No number shown over the icon on the player.
    public var hidesTrackNumbers: Bool {
        get { content.editSettings?.autoOverlayLabels == "disabled" }
        set {
            content.updateEditSettings { $0.autoOverlayLabels = newValue ? "disabled" : nil }
            renumberChapters()
        }
    }

    public var endOfTrack: EndOfTrackBehavior {
        get { content.config?.autoadvance.flatMap(EndOfTrackBehavior.init(rawValue:)) ?? .next }
        set { content.updateConfig { $0.autoadvance = newValue == .next ? nil : newValue.rawValue } }
    }

    /// Plays only with an internet connection (`content.config.onlineOnly`), e.g. for streams.
    public var isOnlineOnly: Bool {
        get { content.config?.onlineOnly == true }
        set { content.updateConfig { $0.onlineOnly = newValue } }
    }

    // MARK: Details

    public var category: CardCategory {
        get { metadata.category.flatMap(CardCategory.init(rawValue:)) ?? .none }
        set { metadata.category = newValue == .none ? nil : newValue.rawValue }
    }

    public var minAge: Int? {
        get { metadata.minAge.map(Int.init) }
        set { metadata.minAge = newValue.map(Double.init) }
    }

    public var maxAge: Int? {
        get { metadata.maxAge.map(Int.init) }
        set { metadata.maxAge = newValue.map(Double.init) }
    }

    /// BCP 47 codes, e.g. `["fr"]`.
    public var languages: [String] {
        get { metadata.languages ?? [] }
        set { metadata.languages = newValue.isEmpty ? nil : newValue }
    }

    public var author: String {
        get { metadata.author ?? "" }
        set { metadata.author = newValue.isEmpty ? nil : newValue }
    }

    /// Narrator (`metadata.readBy`).
    public var readBy: String {
        get { metadata.readBy ?? "" }
        set { metadata.readBy = newValue.isEmpty ? nil : newValue }
    }

    /// Genres (`metadata.genres`, a list of free-form names).
    public var genres: [String] {
        get { metadata.genres ?? [] }
        set {
            let cleaned = newValue.map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
            metadata.genres = cleaned.isEmpty ? nil : cleaned
        }
    }

    public var copyright: String {
        get { metadata.copyright ?? "" }
        set { metadata.copyright = newValue.isEmpty ? nil : newValue }
    }

    // MARK: Helpers

    /// Shuffle every chapter, keeping them all.
    var shuffleRange: ShuffleRange {
        let count = Double(chapters.count)
        return ShuffleRange(start: 0, end: max(0, count - 1), limit: count)
    }
}
