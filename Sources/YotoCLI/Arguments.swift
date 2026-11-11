import Foundation

/// Parsed command line: a command, its positional arguments, `--flags` and `--option value`s.
struct Arguments: Equatable {
    var command: String
    var positional: [String]
    var flags: Set<String>
    var options: [String: String]

    /// Options that take a value; every other `--name` is a flag.
    static let valueOptions: Set<String> = ["client-id", "port"]

    init(_ arguments: [String]) {
        command = ""
        positional = []
        flags = []
        options = [:]
        var iterator = arguments.makeIterator()
        while let argument = iterator.next() {
            if argument.hasPrefix("--") {
                let name = String(argument.dropFirst(2))
                if let equals = name.firstIndex(of: "=") {
                    options[String(name[..<equals])] = String(name[name.index(after: equals)...])
                } else if Self.valueOptions.contains(name), let value = iterator.next() {
                    options[name] = value
                } else {
                    flags.insert(name)
                }
            } else if argument == "-h" {
                flags.insert("help")
            } else if command.isEmpty {
                command = argument
            } else {
                positional.append(argument)
            }
        }
    }

    func positional(_ index: Int, _ name: String) throws -> String {
        guard positional.indices.contains(index) else { throw CLIError.usage("missing <\(name)>") }
        return positional[index]
    }
}

enum CLIError: Error, CustomStringConvertible {
    case usage(String)
    case failed(String)

    var description: String {
        switch self {
        case .usage(let message): "\(message)\nRun `yoto help` for usage."
        case .failed(let message): message
        }
    }
}

enum Format {
    /// 125 → "2:05", 3725 → "1:02:05".
    static func duration(_ seconds: TimeInterval) -> String {
        let total = Int(seconds.rounded())
        let hours = total / 3600, minutes = total % 3600 / 60, rest = total % 60
        return hours > 0
            ? String(format: "%d:%02d:%02d", hours, minutes, rest)
            : String(format: "%d:%02d", minutes, rest)
    }

    /// Left-aligned columns separated by two spaces.
    static func table(_ rows: [[String]]) -> String {
        guard let width = rows.map(\.count).max() else { return "" }
        let widths = (0..<width).map { column in rows.map { column < $0.count ? $0[column].count : 0 }.max() ?? 0 }
        return rows.map { row in
            row.enumerated().map { index, cell in
                index == row.count - 1 ? cell : cell.padding(toLength: widths[index], withPad: " ", startingAt: 0)
            }.joined(separator: "  ")
        }.joined(separator: "\n")
    }
}
