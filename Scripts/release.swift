#!/usr/bin/xcrun swift
// Releases yoto-swift in one go: checks the repository, runs the tests, turns the changelog's
// Unreleased section into the new version, points the README's install snippet at it, then
// commits, tags, pushes and publishes the GitHub release with that section as its notes.
//
//   Scripts/release.swift 0.2.0             # release
//   Scripts/release.swift 0.2.0 --dry-run   # show what would happen, change nothing
//
// Needs git and the GitHub CLI, signed in (`gh auth login`).

import Foundation

// MARK: - Shell

struct Failure: Error, CustomStringConvertible {
    let description: String
}

/// Runs a command and returns its standard output (standard error goes to the terminal).
@discardableResult
func capture(_ arguments: String...) throws -> String {
    try execute(arguments, capturing: true)
}

/// Runs a command with its output in the terminal.
func stream(_ arguments: String...) throws {
    try execute(arguments, capturing: false)
}

@discardableResult
func execute(_ arguments: [String], capturing: Bool) throws -> String {
    let process = Process()
    process.executableURL = URL(filePath: "/usr/bin/env")
    process.arguments = arguments
    let output = Pipe()
    if capturing { process.standardOutput = output }
    try process.run()
    let data = capturing ? output.fileHandleForReading.readDataToEndOfFile() : Data()
    process.waitUntilExit()
    guard process.terminationStatus == 0 else {
        throw Failure(description: "`\(arguments.joined(separator: " "))` failed (exit \(process.terminationStatus))")
    }
    return String(decoding: data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
}

func succeeds(_ arguments: String...) -> Bool {
    (try? execute(arguments, capturing: true)) != nil
}

// MARK: - Versions

struct Version: Comparable, CustomStringConvertible {
    let major: Int, minor: Int, patch: Int
    /// "beta.1" in 1.0.0-beta.1.
    let prerelease: String?

    init?(_ text: String) {
        let (core, prerelease) = text.firstIndex(of: "-").map {
            (String(text[..<$0]), String(text[text.index(after: $0)...]))
        } ?? (text, nil)
        let numbers = core.split(separator: ".", omittingEmptySubsequences: false).map { Int($0) }
        guard numbers.count == 3, let major = numbers[0], let minor = numbers[1], let patch = numbers[2],
              prerelease.map({ !$0.isEmpty && $0.allSatisfy { $0.isLetter || $0.isNumber || $0 == "." || $0 == "-" } }) ?? true
        else { return nil }
        (self.major, self.minor, self.patch, self.prerelease) = (major, minor, patch, prerelease)
    }

    var description: String { "\(major).\(minor).\(patch)" + (prerelease.map { "-\($0)" } ?? "") }

    /// Pre-releases come before their version; two pre-releases compare by their text.
    static func < (a: Version, b: Version) -> Bool {
        if (a.major, a.minor, a.patch) != (b.major, b.minor, b.patch) {
            return (a.major, a.minor, a.patch) < (b.major, b.minor, b.patch)
        }
        switch (a.prerelease, b.prerelease) {
        case let (a?, b?): return a.compare(b, options: .numeric) == .orderedAscending
        case (.some, nil): return true
        default: return false
        }
    }
}

// MARK: - Changelog

struct Changelog {
    var lines: [String]

    /// The Unreleased section's text, without its heading and surrounding blank lines.
    var unreleasedNotes: String {
        get throws {
            let (start, end) = try unreleasedRange()
            return lines[(start + 1)..<end].joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
        }
    }

    /// Moves the Unreleased section under a heading for `version`, leaves an empty Unreleased
    /// section above it, and updates the comparison links at the bottom.
    mutating func release(_ version: Version, previous: Version?, date: String, repository: String) throws {
        let notes = try unreleasedNotes
        let (start, end) = try unreleasedRange()
        lines.replaceSubrange(start..<end, with: ["## [Unreleased]", "", "## [\(version)] - \(date)", "", notes, ""])

        lines.removeAll { $0.hasPrefix("[Unreleased]: ") }
        let links = [
            "[Unreleased]: \(repository)/compare/\(version)...HEAD",
            "[\(version)]: " + (previous.map { "\(repository)/compare/\($0)...\(version)" } ?? "\(repository)/releases/tag/\(version)"),
        ]
        // Link definitions go at the end of the file, newest first, after a blank line.
        while lines.last?.isEmpty == true { lines.removeLast() }
        if let firstLink = lines.firstIndex(where: { $0.hasPrefix("[") && $0.contains("]: ") }) {
            lines.insert(contentsOf: links, at: firstLink)
        } else {
            lines += [""] + links
        }
        lines.append("")
    }

    private func unreleasedRange() throws -> (start: Int, end: Int) {
        guard let start = lines.firstIndex(where: { $0.trimmingCharacters(in: .whitespaces).lowercased() == "## [unreleased]" }) else {
            throw Failure(description: "CHANGELOG.md has no \"## [Unreleased]\" section")
        }
        let end = lines[(start + 1)...].firstIndex { $0.hasPrefix("## ") || ($0.hasPrefix("[") && $0.contains("]: ")) }
            ?? lines.endIndex
        return (start, end)
    }
}

// MARK: - Release

let arguments = Array(CommandLine.arguments.dropFirst())
let isDryRun = arguments.contains("--dry-run")
guard let versionArgument = arguments.first(where: { !$0.hasPrefix("--") }), let version = Version(versionArgument) else {
    print("Usage: Scripts/release.swift <version> [--dry-run]   e.g. 0.2.0 or 1.0.0-beta.1")
    exit(2)
}

do {
    let root = URL(filePath: try capture("git", "rev-parse", "--show-toplevel"), directoryHint: .isDirectory)
    FileManager.default.changeCurrentDirectoryPath(root.path(percentEncoded: false))

    // Checks: anything wrong stops a release; a dry run lists them all.
    var problems: [String] = []
    let branch = try capture("git", "rev-parse", "--abbrev-ref", "HEAD")
    if branch != "main" { problems.append("on branch \(branch), not main") }
    if !(try capture("git", "status", "--porcelain")).isEmpty { problems.append("uncommitted changes (git status)") }
    try capture("git", "fetch", "--quiet", "--tags", "origin")
    let behind = Int(try capture("git", "rev-list", "--count", "HEAD..origin/main")) ?? 0
    if behind > 0 { problems.append("\(behind) commit(s) behind origin/main (git pull)") }
    if succeeds("git", "rev-parse", "--quiet", "--verify", "refs/tags/\(version)") { problems.append("tag \(version) already exists") }
    let previous = try capture("git", "tag", "--list")
        .split(separator: "\n").compactMap { Version(String($0)) }.max()
    if let previous, version <= previous { problems.append("\(version) isn't after the latest tag, \(previous)") }
    if !succeeds("gh", "auth", "status") { problems.append("GitHub CLI not signed in (gh auth login)") }

    let changelogURL = root.appending(path: "CHANGELOG.md")
    var changelog = Changelog(lines: try String(contentsOf: changelogURL, encoding: .utf8).components(separatedBy: "\n"))
    let notes = try changelog.unreleasedNotes
    if notes.isEmpty { problems.append("nothing under ## [Unreleased] in CHANGELOG.md") }

    let repository = try capture("gh", "repo", "view", "--json", "url", "--jq", ".url")
    let date = Date.now.formatted(.iso8601.year().month().day())
    try changelog.release(version, previous: previous, date: date, repository: repository)

    // Install snippets follow stable releases only.
    let readmeURL = root.appending(path: "README.md")
    let readme = try String(contentsOf: readmeURL, encoding: .utf8)
    let install = try Regex(#"(\.package\(url: "[^"]*yoto-swift\.git", from: ")[^"]+(")"#)
    let newReadme = version.prerelease == nil ? readme.replacing(install) { "\($0.output[1].substring ?? "")\(version)\($0.output[2].substring ?? "")" } : readme

    print("yoto-swift \(version)" + (previous.map { " (after \($0))" } ?? " (first release)") + ", \(date)\n")
    print(notes.isEmpty ? "(no notes)" : notes, "\n")

    if isDryRun {
        print(problems.isEmpty ? "Ready to release." : "A release would stop here:\n" + problems.map { "  • \($0)" }.joined(separator: "\n"))
        print("Dry run: nothing changed.")
        exit(problems.isEmpty ? 0 : 1)
    }
    guard problems.isEmpty else {
        throw Failure(description: "can't release yet:\n" + problems.map { "  • \($0)" }.joined(separator: "\n"))
    }

    print("Building and testing…")
    try stream("xcrun", "swift", "build")
    try stream("xcrun", "swift", "test")

    try changelog.lines.joined(separator: "\n").write(to: changelogURL, atomically: true, encoding: .utf8)
    try newReadme.write(to: readmeURL, atomically: true, encoding: .utf8)
    try stream("git", "add", "CHANGELOG.md", "README.md")
    try stream("git", "commit", "--quiet", "-m", "Release \(version)")
    try stream("git", "tag", "--annotate", "\(version)", "-m", "yoto-swift \(version)")
    do {
        try stream("git", "push", "--atomic", "origin", "main", "refs/tags/\(version)")
    } catch {
        throw Failure(description: "\(error). Nothing was pushed; to start over: git tag -d \(version) && git reset --hard HEAD~1")
    }

    let notesFile = FileManager.default.temporaryDirectory.appending(path: "yoto-swift-\(version)-notes.md")
    try notes.write(to: notesFile, atomically: true, encoding: .utf8)
    var release = ["gh", "release", "create", "\(version)", "--verify-tag", "--title", "yoto-swift \(version)", "--notes-file", notesFile.path(percentEncoded: false)]
    if version.prerelease != nil { release.append("--prerelease") }
    do {
        try execute(release, capturing: false)
    } catch {
        throw Failure(description: "\(error). The tag is pushed: publish the release with `gh release create \(version) --verify-tag --notes-file \(notesFile.path(percentEncoded: false))`")
    }
    print("\nReleased yoto-swift \(version).")
} catch {
    FileHandle.standardError.write(Data("release: \(error)\n".utf8))
    exit(1)
}
