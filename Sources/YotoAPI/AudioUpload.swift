import CryptoKit
import Foundation

/// Audio stored and transcoded by Yoto, ready to be referenced by a track.
public struct TranscodedAudio: Sendable, Equatable {
    public let sha256: String
    public let duration: TimeInterval
    public let fileSize: Double
    public let channels: String?
    public let format: String?
    /// Title found in the file's own metadata, if any.
    public let metadataTitle: String?

    public init(
        sha256: String,
        duration: TimeInterval,
        fileSize: Double,
        channels: String? = nil,
        format: String? = nil,
        metadataTitle: String? = nil
    ) {
        self.sha256 = sha256
        self.duration = duration
        self.fileSize = fileSize
        self.channels = channels
        self.format = format
        self.metadataTitle = metadataTitle
    }

    /// Value for a track's `trackUrl`.
    public var trackURL: String { "yoto:#\(sha256)" }

    /// Reads `{ "transcode": { "transcodedSha256", "transcodedInfo": {…} } }`; nil while still transcoding.
    init?(transcodedResponse json: [String: JSONValue]) {
        guard let transcode = json["transcode"]?.objectValue,
              let sha = transcode["transcodedSha256"]?.stringValue, !sha.isEmpty else { return nil }
        let info = transcode["transcodedInfo"]?.objectValue ?? [:]
        let channels: String? = switch info["channels"] {
        case .string(let value): value
        case .number(let value): value >= 2 ? "stereo" : "mono"
        default: nil
        }
        self.init(
            sha256: sha,
            duration: info["duration"]?.numberValue ?? 0,
            fileSize: info["fileSize"]?.numberValue ?? 0,
            channels: channels,
            format: info["format"]?.stringValue,
            metadataTitle: info.value(at: ["metadata", "title"])?.stringValue.flatMap { $0.isEmpty ? nil : $0 }
        )
    }
}

public enum AudioUploadPhase: Sendable {
    case uploading
    case transcoding
}

extension Data {
    var sha256Hex: String {
        SHA256.hash(data: self).map { String(format: "%02x", $0) }.joined()
    }
}
