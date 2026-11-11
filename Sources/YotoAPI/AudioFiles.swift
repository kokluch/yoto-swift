import Foundation
import UniformTypeIdentifiers

/// Finds the audio files among dropped or picked items.
public enum AudioFiles {
    /// Formats Yoto accepts for MYO uploads.
    public static let supportedExtensions: Set<String> = [
        "mp3", "m4a", "m4b", "aac", "wav", "aif", "aiff", "flac", "ogg", "opus", "caf",
    ]

    /// Expands folders (recursively), keeps supported audio files, and sorts them in
    /// natural order ("2 - …" before "10 - …"), folder by folder.
    public static func collect(from urls: [URL]) -> [URL] {
        var files: [URL] = []
        for url in urls {
            if isDirectory(url) {
                let enumerator = FileManager.default.enumerator(
                    at: url,
                    includingPropertiesForKeys: [.isRegularFileKey],
                    options: [.skipsHiddenFiles, .skipsPackageDescendants]
                )
                let found = (enumerator?.allObjects as? [URL] ?? []).filter(isSupportedAudio)
                files += found.sorted {
                    $0.path(percentEncoded: false).localizedStandardCompare($1.path(percentEncoded: false)) == .orderedAscending
                }
            } else if isSupportedAudio(url) {
                files.append(url)
            }
        }
        return files
    }

    public static func isSupportedAudio(_ url: URL) -> Bool {
        supportedExtensions.contains(url.pathExtension.lowercased())
    }

    public static func contentType(for url: URL) -> String {
        UTType(filenameExtension: url.pathExtension)?.preferredMIMEType ?? "application/octet-stream"
    }

    private static func isDirectory(_ url: URL) -> Bool {
        (try? url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true
    }
}
