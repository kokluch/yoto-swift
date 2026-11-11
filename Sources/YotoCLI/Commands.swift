import Foundation
import YotoAPI
import YotoRealtime

struct Commands {
    let session: Session
    let arguments: Arguments

    private var client: YotoClient { session.client }
    private var wantsJSON: Bool { arguments.flags.contains("json") }

    // MARK: - Account

    func login() async throws {
        guard !session.settings.clientID.isEmpty else {
            throw CLIError.usage("a client ID is needed: yoto login --client-id <ID> (from dashboard.yoto.dev)")
        }
        let request = session.oauth.makeAuthorizationRequest()
        print("Opening Yoto's sign-in page. If nothing opens, visit:\n\(request.url.absoluteString)\n")
        let opener = Process()
        opener.executableURL = URL(fileURLWithPath: "/usr/bin/open")
        opener.arguments = [request.url.absoluteString]
        try? opener.run()

        let callback = try await LoopbackCallback.wait(port: session.settings.port)
        let tokens = try await session.oauth.completeAuthorization(request, callbackURL: callback)
        try await session.tokens.store(tokens)
        try session.saveSettings()
        if !tokens.missingScopes.isEmpty {
            print("Signed in, but Yoto did not grant: \(tokens.missingScopes.joined(separator: ", ")).")
            print("Pre-approve them in your app's settings on dashboard.yoto.dev, then log in again.")
        } else {
            print("Signed in.")
        }
    }

    func logout() async throws {
        try await session.tokens.clear()
        print("Signed out.")
    }

    // MARK: - Playlists

    func playlists() async throws {
        try await session.requireSession()
        let playlists = try await client.myContent()
        if wantsJSON {
            try printJSON(playlists.map { ["cardId": $0.cardId, "title": $0.title] })
            return
        }
        guard !playlists.isEmpty else { return print("No playlists.") }
        print(Format.table([["CARD", "TITLE"]] + playlists.map { [$0.cardId, $0.title] }))
    }

    func show() async throws {
        try await session.requireSession()
        let card = try await client.card(id: try arguments.positional(0, "card-id"), includeMedia: false)
        if wantsJSON {
            let data = try JSONEncoder.pretty.encode(JSONValue.object(card.json))
            print(String(decoding: data, as: UTF8.self))
            return
        }
        print("\(card.title)  [\(card.cardId)]  \(Format.duration(card.totalDuration))")
        if !card.summary.isEmpty { print(card.summary) }
        print("")
        let rows = card.chapters.enumerated().map { index, chapter in
            [String(index + 1), Format.duration(chapter.duration), chapter.iconReference == nil ? "-" : "icon", chapter.title]
        }
        print(Format.table([["#", "LENGTH", "ICON", "TITLE"]] + rows))
    }

    func create() async throws {
        try await session.requireSession()
        let title = try arguments.positional(0, "title")
        var card = Card.newPlaylist(title: title)
        card.appendTracks(try await uploadFiles(Array(arguments.positional.dropFirst())))
        let cardId = try await client.create(card)
        print("Created “\(title)” [\(cardId)] with \(card.chapters.count) tracks.")
    }

    func add() async throws {
        try await session.requireSession()
        let cardId = try arguments.positional(0, "card-id")
        var card = try await client.card(id: cardId, includeMedia: false)
        let added = card.appendTracks(try await uploadFiles(Array(arguments.positional.dropFirst())))
        try await client.update(card)
        print("Added \(added.count) tracks to “\(card.title)”.")
    }

    func rename() async throws {
        try await session.requireSession()
        let cardId = try arguments.positional(0, "card-id")
        let title = try arguments.positional(1, "title")
        var card = try await client.card(id: cardId, includeMedia: false)
        card.title = title
        try await client.update(card)
        print("Renamed to “\(title)”.")
    }

    func delete() async throws {
        try await session.requireSession()
        let cardId = try arguments.positional(0, "card-id")
        guard arguments.flags.contains("yes") else {
            throw CLIError.usage("deleting cannot be undone: add --yes to confirm (tip: `yoto backup` first)")
        }
        try await client.deleteCard(id: cardId)
        print("Deleted \(cardId).")
    }

    func backup() async throws {
        try await session.requireSession()
        let folder = URL(fileURLWithPath: try arguments.positional(0, "folder"), isDirectory: true)
        let archive = CardArchive(directory: folder)
        let playlists = try await client.myContent()
        for (index, playlist) in playlists.enumerated() {
            print("[\(index + 1)/\(playlists.count)] \(playlist.title)")
            try archive.save(try await client.card(id: playlist.cardId, includeMedia: false))
        }
        print("Saved \(playlists.count) playlists in \(folder.path).")
    }

    /// Uploads files (folders are expanded, in natural order), one track each, titled from the file name.
    private func uploadFiles(_ paths: [String]) async throws -> [(audio: TranscodedAudio, title: String)] {
        let files = AudioFiles.collect(from: paths.map { URL(fileURLWithPath: $0) })
        guard !files.isEmpty else { throw CLIError.usage("no audio files given (MP3, M4A, WAV, FLAC, OGG…)") }
        var tracks: [(audio: TranscodedAudio, title: String)] = []
        for (index, file) in files.enumerated() {
            print("[\(index + 1)/\(files.count)] uploading \(file.lastPathComponent)…")
            let audio = try await client.uploadAudio(
                try Data(contentsOf: file),
                fileName: file.lastPathComponent,
                contentType: AudioFiles.contentType(for: file)
            )
            tracks.append((audio, TitleCleaner.title(fromFileName: file.lastPathComponent)))
        }
        return tracks
    }

    // MARK: - Players

    func players() async throws {
        try await session.requireSession()
        let players = try await client.players()
        if wantsJSON {
            try printJSON(players.map { ["deviceId": $0.deviceId, "name": $0.name, "online": $0.isOnline ? "yes" : "no"] })
            return
        }
        guard !players.isEmpty else { return print("No players.") }
        print(Format.table([["DEVICE", "NAME", "ONLINE"]] + players.map { [$0.deviceId, $0.name, $0.isOnline ? "yes" : "no"] }))
    }

    func status() async throws {
        let player = try await player(named: try arguments.positional(0, "player"))
        let connection = try await connect(to: player)
        defer { Task { await connection.disconnect() } }
        try await connection.send(.requestStatus)
        let state = await firstState(of: connection, within: .seconds(5))
        print("\(player.name): \(Self.describe(state))")
    }

    func control(_ action: String) async throws {
        let player = try await player(named: try arguments.positional(0, "player"))
        let command: PlayerCommand
        switch action {
        case "play": command = .play(cardId: try arguments.positional(1, "card-id"))
        case "pause": command = .pause
        case "resume": command = .resume
        case "stop": command = .stop
        default:
            guard let level = Int(try arguments.positional(1, "0-16")), (0...16).contains(level) else {
                throw CLIError.usage("volume goes from 0 to 16")
            }
            command = .setVolume(level)
        }
        let connection = try await connect(to: player)
        try await connection.send(command)
        // Give the broker a moment to deliver before the process exits.
        try await Task.sleep(for: .milliseconds(500))
        await connection.disconnect()
        print("\(player.name): \(action) sent.")
    }

    private func player(named name: String) async throws -> Player {
        try await session.requireSession()
        let players = try await client.players()
        if let match = players.first(where: { $0.deviceId == name })
            ?? players.first(where: { $0.name.compare(name, options: [.caseInsensitive, .diacriticInsensitive]) == .orderedSame }) {
            return match
        }
        throw CLIError.failed("no player “\(name)”. Known: \(players.map(\.name).joined(separator: ", "))")
    }

    private func connect(to player: Player) async throws -> PlayerConnection {
        guard player.isOnline else { throw CLIError.failed("\(player.name) is offline.") }
        let tokens = session.tokens
        let connection = PlayerConnection(deviceId: player.deviceId) { try await tokens.validAccessToken() }
        try await connection.connect()
        return connection
    }

    private func firstState(of connection: PlayerConnection, within timeout: Duration) async -> PlayerState? {
        await withTaskGroup(of: PlayerState?.self) { group in
            group.addTask {
                for await state in connection.states where state.batteryLevel != nil || state.playbackStatus != nil {
                    return state
                }
                return nil
            }
            group.addTask {
                try? await Task.sleep(for: timeout)
                return nil
            }
            let first = await group.next() ?? nil
            group.cancelAll()
            return first
        }
    }

    static func describe(_ state: PlayerState?) -> String {
        guard let state else { return "no answer (is it awake?)" }
        var parts: [String] = []
        if let status = state.playbackStatus {
            let title = state.chapterTitle ?? state.trackTitle
            parts.append(title.map { "\(status) “\($0)”" } ?? status)
        }
        if let battery = state.batteryLevel { parts.append("battery \(battery)%\(state.isCharging == true ? " (charging)" : "")") }
        if let volume = state.volume { parts.append("volume \(volume)") }
        return parts.isEmpty ? "no details yet" : parts.joined(separator: ", ")
    }

    private func printJSON(_ value: some Encodable) throws {
        print(String(decoding: try JSONEncoder.pretty.encode(value), as: UTF8.self))
    }
}

extension JSONEncoder {
    static var pretty: JSONEncoder {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        return encoder
    }
}
