import Foundation
import YotoAPI
import YotoRealtime

@main
struct YotoCLI {
    static let usage = """
    yoto – manage Yoto "Make Your Own" playlists and players from the terminal (unofficial).

    Account
      yoto login [--client-id ID] [--port 8765]   Sign in in the browser (PKCE). The client ID comes from
                                                  dashboard.yoto.dev, with http://localhost:<port>/callback
                                                  as an allowed callback URL. Remembered after the first login.
      yoto logout                                 Forget the session (keychain).

    Playlists
      yoto playlists [--json]                     List your MYO playlists.
      yoto show <card-id> [--json]                Chapters, durations and icons of a playlist.
      yoto create <title> <audio files or folders…>
                                                  New playlist, one track per file (in natural order).
      yoto add <card-id> <audio files or folders…>
                                                  Append tracks to a playlist and publish it.
      yoto rename <card-id> <title>               Rename a playlist.
      yoto delete <card-id> --yes                 Delete a playlist (cannot be undone).
      yoto backup <folder>                        Save every playlist's JSON into <folder>.

    Players
      yoto players [--json]                       List players and whether they are online.
      yoto status <player>                        What it plays, battery, volume (live, over MQTT).
      yoto play <player> <card-id>                Start a playlist.
      yoto pause|resume|stop <player>
      yoto volume <player> <0-16>

    <player> is a device ID or a name (case-insensitive). YOTO_CLIENT_ID can replace --client-id.
    """

    static func main() async {
        let arguments = Arguments(Array(CommandLine.arguments.dropFirst()))
        do {
            try await run(arguments)
        } catch {
            FileHandle.standardError.write(Data("yoto: \(error)\n".utf8))
            exit(1)
        }
    }

    static func run(_ arguments: Arguments) async throws {
        if arguments.flags.contains("help") || ["", "help"].contains(arguments.command) {
            print(usage)
            return
        }
        let session = try Session(arguments: arguments)
        let commands = Commands(session: session, arguments: arguments)
        switch arguments.command {
        case "login": try await commands.login()
        case "logout": try await commands.logout()
        case "playlists": try await commands.playlists()
        case "show": try await commands.show()
        case "create": try await commands.create()
        case "add": try await commands.add()
        case "rename": try await commands.rename()
        case "delete": try await commands.delete()
        case "backup": try await commands.backup()
        case "players": try await commands.players()
        case "status": try await commands.status()
        case "play", "pause", "resume", "stop", "volume": try await commands.control(arguments.command)
        default: throw CLIError.usage("unknown command “\(arguments.command)”")
        }
    }
}

/// Client ID, port and the signed-in client, shared by every command.
struct Session {
    struct Settings: Codable {
        var clientID: String
        var port: UInt16
    }

    static let settingsFile = URL.applicationSupportDirectory.appending(path: "yoto-swift/cli.json")
    static let keychainService = "yoto-swift-cli"

    let settings: Settings
    let configuration: YotoConfiguration
    let oauth: OAuthClient
    let tokens: TokenStore
    let client: YotoClient

    init(arguments: Arguments) throws {
        let saved = (try? Data(contentsOf: Self.settingsFile)).flatMap { try? JSONDecoder().decode(Settings.self, from: $0) }
        let clientID = arguments.options["client-id"] ?? ProcessInfo.processInfo.environment["YOTO_CLIENT_ID"] ?? saved?.clientID ?? ""
        let port = arguments.options["port"].flatMap(UInt16.init) ?? saved?.port ?? 8765
        settings = Settings(clientID: clientID, port: port)
        configuration = YotoConfiguration(clientID: clientID, redirectURI: URL(string: "http://localhost:\(port)/callback")!)
        oauth = OAuthClient(configuration: configuration)
        tokens = TokenStore(oauth: oauth, persistence: KeychainTokenPersistence(service: Self.keychainService))
        client = YotoClient(configuration: configuration, tokens: tokens)
    }

    func saveSettings() throws {
        try FileManager.default.createDirectory(at: Self.settingsFile.deletingLastPathComponent(), withIntermediateDirectories: true)
        try JSONEncoder().encode(settings).write(to: Self.settingsFile, options: .atomic)
    }

    func requireSession() async throws {
        guard await tokens.hasSession(requesting: configuration.scopes) else {
            throw CLIError.failed("not signed in: run `yoto login`.")
        }
    }
}
