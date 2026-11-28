<div align="center">

# yoto-swift

**A modern Swift client for the [Yoto](https://yotoplay.com) player API, and a `yoto` command-line tool.**

Manage "Make Your Own" playlists, icons, the family library and players, and control players in real time.

[![CI](https://github.com/kokluch/yoto-swift/actions/workflows/ci.yml/badge.svg)](https://github.com/kokluch/yoto-swift/actions/workflows/ci.yml)
[![Swift 6.2](https://img.shields.io/badge/Swift-6.2-F05138?logo=swift&logoColor=white)](https://www.swift.org)
[![Platforms](https://img.shields.io/badge/platforms-macOS%2015%2B%20%7C%20iOS%2018%2B-0A84FF?logo=apple&logoColor=white)](#requirements)
[![Swift Package Manager](https://img.shields.io/badge/SwiftPM-compatible-34C759)](#installation)
[![Strict concurrency](https://img.shields.io/badge/concurrency-strict-8E44AD)](https://www.swift.org/documentation/concurrency/)
[![License: MIT](https://img.shields.io/badge/license-MIT-lightgrey)](LICENSE)

[Features](#features) •
[Requirements](#requirements) •
[Installation](#installation) •
[Quick start](#quick-start) •
[Guide](#guide) •
[CLI](#command-line-tool) •
[Contributing](#contributing)

</div>

> [!IMPORTANT]
> **Unofficial.** This project is not affiliated with, endorsed by or supported by Yoto Ltd.
> "Yoto" is a trademark of its owner. Use it with your own Yoto account and within
> [Yoto's developer terms](https://yoto.dev).

## Features

- 🔐 **Sign-in done right**: OAuth 2 Authorization Code with PKCE (no client secret), tokens in the
  keychain, Yoto's single-use refresh tokens rotated for you (concurrent callers share one refresh).
- 🧩 **Lossless playlists**: `Card` is a typed `Codable` model that keeps every field it doesn't model
  and writes it back unchanged. Yoto replaces the whole card on update, so your edits never erase
  what another app set.
- ✏️ **Full editing**: tracks, streams, chapters (combine, separate, reorder), icons, cover, playback
  options (play from start, shuffle, hidden track numbers, end of track) and details (category,
  ages, languages, author, narrator, genres, copyright).
- ⬆️ **Uploads**: audio with Yoto's transcoding (progress phases, optional loudness normalization,
  SHA-256 deduplication), cover images, 16×16 icons (PNG or GIF).
- 👨‍👩‍👧 **Family**: the family library and its groups, players and their settings.
- 📡 **Real time** (`YotoRealtime`): play, pause, resume, stop, volume, night light and sleep timer,
  plus live battery, volume and what's playing, over Yoto's MQTT broker.
- 🗂️ **Version archive**: `CardArchive` keeps every version of a playlist on disk, to restore it later.
- ⌨️ **`yoto` CLI** over the same features.
- 🧪 **Testable**: one network seam (`HTTPTransport`), `Sendable` types and actors, Swift 6 strict
  concurrency, an offline test suite.

## Requirements

| | Minimum |
| --- | --- |
| Swift | 6.2 (Xcode 26 or later) |
| `YotoAPI`, `YotoRealtime` | macOS 15, iOS 18 |
| `yoto` CLI | macOS 15 |
| Yoto | An account and a client ID from [dashboard.yoto.dev](https://dashboard.yoto.dev) (free) |

No third-party dependencies: everything is built on Foundation and `URLSession`.

## Installation

### Swift Package Manager

Add the package to your `Package.swift`:

```swift
dependencies: [
    .package(url: "https://github.com/kokluch/yoto-swift.git", from: "0.1.0"),
],
targets: [
    .target(
        name: "MyApp",
        dependencies: [
            .product(name: "YotoAPI", package: "yoto-swift"),
            .product(name: "YotoRealtime", package: "yoto-swift"), // optional: live player control
        ]
    ),
]
```

### Xcode

**File ▸ Add Package Dependencies…**, enter `https://github.com/kokluch/yoto-swift.git`, then add
`YotoAPI` (and `YotoRealtime` if you control players) to your target.

| Product | What it does |
| --- | --- |
| `YotoAPI` | REST API: sign-in, playlists, uploads, icons, family library and groups, players. |
| `YotoRealtime` | Player control and live state over MQTT (WebSocket). |
| `yoto` | Command-line tool (macOS). |

## Get a client ID

The API needs a client ID from Yoto, free for any Yoto account:

1. Sign in to <https://dashboard.yoto.dev> and create an application: public client, PKCE, **no secret**.
2. Add your callback URLs, e.g. `myapp://oauth/callback` for an app and
   `http://localhost:8765/callback` for the CLI.
3. **Pre-approve every scope you will request**, including the `…:view` ones.

> [!WARNING]
> A scope that isn't pre-approved makes Yoto's sign-in page show "Oops, something went wrong"
> (`access_denied: … scopes that have not been pre-approved`). Full access uses
> `YotoConfiguration.defaultScopes`:
> `offline_access user:content:view user:content:manage user:icons:manage family:view family:library:view family:library:manage family:devices:view family:devices:manage family:devices:control`.
> "View" scopes must be requested explicitly: a "manage" scope doesn't imply its "view" counterpart.

## Quick start

### 1. Sign in

```swift
import YotoAPI

let configuration = YotoConfiguration(
    clientID: "<your client ID>",
    redirectURI: URL(string: "myapp://oauth/callback")!
)
let oauth = OAuthClient(configuration: configuration)
let tokens = TokenStore(oauth: oauth, persistence: KeychainTokenPersistence(service: "com.example.myapp"))
let client = YotoClient(configuration: configuration, tokens: tokens)

if await !tokens.hasSession(requesting: configuration.scopes) {
    let request = oauth.makeAuthorizationRequest()
    // Show request.url (ASWebAuthenticationSession, a browser…) and get the redirect back.
    let callbackURL = try await presentSignIn(at: request.url)
    try await tokens.store(try await oauth.completeAuthorization(request, callbackURL: callbackURL))
}
```

From then on, `client` adds a valid access token to every request and refreshes it when needed.

### 2. Edit a playlist

```swift
let playlists = try await client.myContent()
var card = try await client.card(id: playlists[0].cardId)

card.title = "Bedtime stories"
card.playsFromStart = true

let file = URL(filePath: "/path/to/The Wolf.mp3")
let audio = try await client.uploadAudio(
    try Data(contentsOf: file),
    fileName: file.lastPathComponent,
    contentType: AudioFiles.contentType(for: file)
)
card.appendTracks([(audio: audio, title: TitleCleaner.title(fromFileName: file.lastPathComponent))])

try await client.update(card)
```

### 3. Play it on a player

```swift
import YotoRealtime

let player = try await client.players().first { $0.isOnline }!
let connection = PlayerConnection(deviceId: player.deviceId) { try await tokens.validAccessToken() }
try await connection.connect()
try await connection.send(.play(cardId: card.cardId))

for await state in connection.states {
    print(state.trackTitle ?? "–", state.batteryLevel.map { "\($0) %" } ?? "")
}
```

## Guide

<details>
<summary><b>Sessions and tokens</b></summary>

- `TokenStore` is an actor: it hands out a valid access token (`validAccessToken()`), refreshes it
  shortly before it expires, and stores the new pair. Yoto's refresh tokens are single use, so a
  refresh replaces both tokens at once and concurrent callers share it.
- Persistence is pluggable: `KeychainTokenPersistence(service:account:)` for apps,
  `InMemoryTokenPersistence` for tests, or your own `TokenPersistence`.
- `hasSession(requesting:)` tells whether a stored session covers the scopes you need (skip the
  sign-in), `clear()` signs out.

</details>

<details>
<summary><b>Playlists</b></summary>

```swift
// New playlist, with an internet radio stream.
var playlist = Card.newPlaylist(title: "Road trip")
playlist.appendStream(title: "Radio", url: URL(string: "https://example.com/live.mp3")!, format: "mp3")
let newID = try await client.create(playlist)

// Playback options and details.
card.isShuffled = true
card.endOfTrack = .repeat
card.category = .stories
card.minAge = 3
card.languages = ["fr"]
card.summary = "Five stories for the evening."
try await client.update(card)

// Copy and delete.
let copyID = try await client.createCopy(of: card, title: "Bedtime stories (copy)")
try await client.deleteCard(id: newID)
```

- `myContent()` lists your playlists (`ContentSummary`); `card(id:)` loads one with its icon and
  audio URLs (`includeMedia: false` is faster when you only edit).
- Compare cards with `==`: it ignores local-only values such as list identities and preview URLs.
  Store them with `JSONEncoder`; they decode back losslessly.
- Chapters can be combined into one multi-track chapter and separated again
  (`combineChapters(_:)`, `separateTracks(of:)`), moved, renamed or removed;
  `removeDuplicateChapters()` drops tracks whose audio already appears earlier.

</details>

<details>
<summary><b>Audio, covers and icons</b></summary>

```swift
// Audio: Yoto transcodes it; the call returns once it's ready.
let story = try await client.uploadAudio(
    try Data(contentsOf: file),
    fileName: file.lastPathComponent,
    contentType: AudioFiles.contentType(for: file),
    normalizesLoudness: true
) { phase in print(phase) } // .uploading, then .transcoding

// Cover: Yoto crops it to the card format.
card.coverURL = try await client.uploadCover(try Data(contentsOf: coverFile), contentType: "image/jpeg")

// Icons: Yoto's public library and yours.
let catalog = IconCatalog(publicIcons: try await client.publicIcons(), userIcons: try await client.userIcons())
card.applyNumberIcons(from: catalog)
if let moon = catalog.search("moon").first, let first = card.chapters.first {
    card.setIcon(moon, forChapters: [first.id])
}
let dragon = try await client.uploadIcon(try Data(contentsOf: iconFile), fileName: "dragon.png", contentType: "image/png")
```

Uploads are deduplicated by SHA-256: the same file uploaded twice is stored once. Icons are 16×16
images (PNG, or GIF for animated ones).

</details>

<details>
<summary><b>Family library, groups and players</b></summary>

```swift
let library = try await client.familyLibrary()   // every card of the family, MYO or not
let group = try await client.createGroup(named: "Bedtime", cardIds: [card.cardId])

var settings = try await client.settings(of: player)
settings.maxVolume = 10
settings.nightMaxVolume = 6
try await client.update(settings)
```

</details>

<details>
<summary><b>Real-time control</b></summary>

`PlayerConnection` (an actor) talks to one player over Yoto's MQTT broker. Commands:
`.play(cardId:chapterKey:trackKey:)`, `.pause`, `.resume`, `.stop`, `.setVolume(_:)` (0–16),
`.setNightLight(red:green:blue:)`, `.setSleepTimer(seconds:)`, `.requestStatus`. Its `states`
stream reports volume, battery, charging, the card, chapter and track playing, and the position.
Call `disconnect()` when done.

</details>

<details>
<summary><b>Version history</b></summary>

```swift
let archive = CardArchive(directory: URL.applicationSupportDirectory.appending(path: "Versions"))
try archive.save(card)   // before publishing a change

for version in try archive.versions(of: card.cardId) {
    let saved = try CardArchive.card(at: version)
    print(CardArchive.date(of: version) ?? .distantPast, saved.title)
}
```

</details>

<details>
<summary><b>Errors</b></summary>

Every call throws `YotoAPIError`: `notSignedIn`, `sessionExpired` (sign in again),
`authorizationDenied(code:description:)`, `http(status:body:)`, `transcodingTimedOut`…

```swift
do {
    try await client.update(card)
} catch YotoAPIError.sessionExpired {
    // Show the sign-in again.
} catch YotoAPIError.http(let status, let body) {
    print("Yoto answered \(status): \(body)")
}
```

</details>

<details>
<summary><b>Testing your code</b></summary>

`HTTPTransport` is the only network seam: give the client a stub to test your code offline.

```swift
struct CannedTransport: HTTPTransport {
    let body: Data

    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        (body, HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!)
    }
}

let offline = YotoClient(
    configuration: configuration,
    tokens: TokenStore(oauth: oauth, persistence: InMemoryTokenPersistence(
        TokenSet(accessToken: "test", refreshToken: nil, expiresAt: .distantFuture)
    )),
    transport: CannedTransport(body: Data(#"{"cards": []}"#.utf8))
)
let none = try await offline.myContent() // []
```

</details>

## Documentation

The API reference and a getting-started guide are DocC catalogs: in Xcode, choose
**Product ▸ Build Documentation**. They will also be hosted on the
[Swift Package Index](https://swiftpackageindex.com).

## Command-line tool

```sh
git clone https://github.com/kokluch/yoto-swift.git && cd yoto-swift
swift build -c release && cp .build/release/yoto /usr/local/bin/

yoto login --client-id <client ID>     # opens the browser; allow http://localhost:8765/callback
yoto playlists
yoto create "Bedtime" ~/Music/Stories/ # one track per file, in natural order
yoto play "Bedroom" <card-id>
```

| Command | What it does |
| --- | --- |
| `login [--client-id ID] [--port 8765]` / `logout` | Sign in in the browser (PKCE), or forget the session. |
| `playlists [--json]` | List your MYO playlists. |
| `show <card-id> [--json]` | Chapters, durations and icons of a playlist. |
| `create <title> <files or folders…>` | New playlist, one track per file. |
| `add <card-id> <files or folders…>` | Append tracks and publish. |
| `rename <card-id> <title>` | Rename a playlist. |
| `delete <card-id> --yes` | Delete a playlist (can't be undone). |
| `backup <folder>` | Save every playlist's JSON. |
| `players [--json]` | List players and whether they're online. |
| `status <player>` | What it plays, battery, volume (live). |
| `play <player> <card-id>`, `pause`, `resume`, `stop`, `volume <player> <0-16>` | Control a player. |

`<player>` is a device ID or a name (case-insensitive). `YOTO_CLIENT_ID` can replace `--client-id`.
The session is kept in the keychain, the client ID and port in
`~/Library/Application Support/yoto-swift/cli.json`. Run `yoto help` for the full list.

## Good to know

- Playback options use fields Yoto's API doesn't document (`config.resumeTimeout`, `config.shuffle`,
  `config.autoadvance`, `editSettings.autoOverlayLabels`); see `CardSettings.swift`. They match
  what Yoto's own apps write, and may change without notice.
- Updating a playlist replaces it entirely on Yoto's side: always edit a card you loaded with
  `card(id:)`, never one rebuilt from a summary.

## Development

```sh
swift build
swift test
```

Tests use [Swift Testing](https://developer.apple.com/xcode/swift-testing/) and run offline
against canned responses. Live tests are opt-in:

| Test | Needs | What it does |
| --- | --- | --- |
| `LiveCardTests` | `YOTO_ACCESS_TOKEN`, `YOTO_LIVE_CARD_ID` | Edits and publishes a playlist, then restores it: **use a throwaway copy**. |
| `LivePlayerTests` | `YOTO_ACCESS_TOKEN`, `YOTO_LIVE_DEVICE_ID` | Connects to a player over MQTT and reads its status. |

CI builds and tests on macOS and builds the libraries for iOS.

## Status and versioning

yoto-swift is young: `0.x` versions may change the API between minor releases. It follows
[Semantic Versioning](https://semver.org) from `1.0`. Changes are listed in the
[changelog](CHANGELOG.md).

## Contributing

Issues and pull requests are welcome. Please read [CONTRIBUTING.md](CONTRIBUTING.md) first: no real
account data in tests, unknown fields must survive edits, and every change comes with tests.

Found a security issue? Please report it privately, as described in [SECURITY.md](SECURITY.md).

## License

yoto-swift is available under the MIT license. See [LICENSE](LICENSE).
