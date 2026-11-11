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

}

/// `{ "transcode": { "transcodedSha256", "transcodedInfo": {…} } }`; no audio while still transcoding.
struct TranscodeResponse: Decodable {
    struct Transcode: Decodable {
        let transcodedSha256: String?
        let transcodedInfo: Info?
    }

    /// Read field by field: an unexpected value leaves that detail out, not the whole answer.
    struct Info: Decodable {
        private enum CodingKeys: String, CodingKey { case duration, fileSize, channels, format, metadata }
        private struct Metadata: Decodable { let title: String? }

        let duration: Double?
        let fileSize: Double?
        let channels: String?
        let format: String?
        let title: String?

        init(from decoder: any Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            duration = try? container.decodeIfPresent(Double.self, forKey: .duration)
            fileSize = try? container.decodeIfPresent(Double.self, forKey: .fileSize)
            // "stereo" / "mono", or a channel count.
            channels = (try? container.decodeIfPresent(String.self, forKey: .channels))
                ?? (try? container.decodeIfPresent(Double.self, forKey: .channels)).flatMap { $0.map { $0 >= 2 ? "stereo" : "mono" } }
            format = try? container.decodeIfPresent(String.self, forKey: .format)
            title = (try? container.decodeIfPresent(Metadata.self, forKey: .metadata))?.title
        }
    }

    let transcode: Transcode?

    var audio: TranscodedAudio? {
        guard let sha = transcode?.transcodedSha256, !sha.isEmpty else { return nil }
        let info = transcode?.transcodedInfo
        return TranscodedAudio(
            sha256: sha,
            duration: info?.duration ?? 0,
            fileSize: info?.fileSize ?? 0,
            channels: info?.channels,
            format: info?.format,
            metadataTitle: info?.title.flatMap { $0.isEmpty ? nil : $0 }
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
