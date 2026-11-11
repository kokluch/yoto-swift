import Foundation

/// Turns messy audio file names (and messy track titles) into readable titles.
public enum TitleCleaner {
    /// Bare leading numbers: "01 - ", "1. ", "03 "…
    /// A number followed by just a space ("101 Dalmatiens") is kept unless zero-padded.
    nonisolated(unsafe) private static let leadingNumber =
        /^\s*(?:0\d{1,2}\s*[-._)\]:]?|\d{1,3}\s*[-._)\]:])\s*/
    /// Same, also with a word before the number: "Track 03 ", "Piste 2) ". File names only:
    /// in an existing title, "Chapitre 1. La fin" is deliberate.
    nonisolated(unsafe) private static let leadingNamedNumber =
        /^\s*(?:(?:track|piste|chapter|chapitre)\s*)?(?:0\d{1,2}\s*[-._)\]:]?|\d{1,3}\s*[-._)\]:])\s*/
            .ignoresCase()

    /// True when cleaning would change this track title.
    public static func needsCleanup(_ title: String) -> Bool {
        !title.isEmpty && cleaned(title) != title
    }

    /// Cleans an existing track title, conservatively.
    public static func cleaned(_ title: String) -> String {
        clean(title, numbering: leadingNumber)
    }

    public static func title(fromFileName fileName: String) -> String {
        clean(fileName, numbering: leadingNamedNumber)
    }

    private static func clean(_ text: String, numbering: Regex<Substring>) -> String {
        var title = removingExtension(text)
        title = title.replacingOccurrences(of: "_", with: " ")
        if !title.contains(" ") {
            title = splittingCamelCase(title)
        }
        if let match = title.firstMatch(of: numbering), match.range.upperBound < title.endIndex {
            title = String(title[match.range.upperBound...])
        }
        title = title
            .split(whereSeparator: \.isWhitespace)
            .joined(separator: " ")
            .trimmingCharacters(in: CharacterSet(charactersIn: " -–—_.:"))
        title = fixingShoutingCase(title)
        return title.isEmpty ? text : title
    }

    /// Removes a known audio file extension only, so "Chapitre 1. Fin" stays intact.
    private static func removingExtension(_ name: String) -> String {
        guard let dot = name.lastIndex(of: "."), dot != name.startIndex,
              AudioFiles.supportedExtensions.contains(name[name.index(after: dot)...].lowercased()) else { return name }
        return String(name[..<dot])
    }

    /// "LeLoupEtLAgneau" → "Le Loup Et LAgneau".
    private static func splittingCamelCase(_ text: String) -> String {
        var result = ""
        var previous: Character?
        for character in text {
            if let previous, previous.isLowercase, character.isUppercase {
                result.append(" ")
            }
            result.append(character)
            previous = character
        }
        return result
    }

    /// "PIERRE ET LE LOUP" or "pierre et le loup" → "Pierre et le loup". Mixed case is kept.
    private static func fixingShoutingCase(_ text: String) -> String {
        let letters = text.filter(\.isLetter)
        guard !letters.isEmpty,
              letters.allSatisfy(\.isUppercase) || letters.allSatisfy(\.isLowercase) else { return text }
        let lowercased = text.lowercased()
        return lowercased.prefix(1).uppercased() + lowercased.dropFirst()
    }
}
