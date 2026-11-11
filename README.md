# yoto-swift

A Swift package and a command-line tool for the [Yoto](https://yotoplay.com) player API: manage
"Make Your Own" (MYO) playlists, icons, the family library and players, and control players in
real time.

> **Unofficial.** This project is not affiliated with, endorsed by or supported by Yoto Ltd.
> "Yoto" is a trademark of its owner. Use it with your own Yoto account and within
> [Yoto's developer terms](https://yoto.dev).

## What's inside

| Product | What it does |
| --- | --- |
| `YotoAPI` | OAuth 2 (Authorization Code + PKCE, single-use refresh tokens handled for you), MYO playlists as a **typed, lossless `Codable` card model** (fields the library doesn't know survive edits), audio upload and transcoding, covers, icons (public and your own, 16×16 PNG/GIF), family library and groups, players and their settings. |
| `YotoRealtime` | Player control and live state over Yoto's MQTT broker (WebSocket): play a card, pause, resume, stop, volume, night light, sleep timer; battery, what's playing. |
| `yoto` | A CLI over the same features (macOS). |

Requirements: Swift 6.2 (Xcode 26 or later). Library: macOS 15+, iOS 18+. CLI: macOS.

## Get a client ID

The API needs a client ID from Yoto (free, for any Yoto account):

1. Sign in to <https://dashboard.yoto.dev> and create an application: public client, PKCE, **no secret**.
2. Add your callback URLs, e.g. `myapp://oauth/callback` for an app and `http://localhost:8765/callback` for the CLI.
3. **Pre-approve every scope you will request**, including the `…:view` ones. Otherwise Yoto's
   sign-in page shows "Oops, something went wrong" (`access_denied: … scopes that have not been
   pre-approved`). Full access uses:
   `offline_access user:content:view user:content:manage user:icons:manage family:view family:library:view family:library:manage family:devices:view family:devices:manage family:devices:control`
   (`YotoConfiguration.defaultScopes`). "View" scopes must be requested explicitly: a "manage"
   scope does not imply its "view" counterpart.

## Use the library

```swift
// Package.swift
.package(url: "https://github.com/kokluch/yoto-swift.git", from: "0.1.0"),
// target dependencies
.product(name: "YotoAPI", package: "yoto-swift"),
.product(name: "YotoRealtime", package: "yoto-swift"),
```

```swift
import YotoAPI

let configuration = YotoConfiguration(clientID: "<client ID>", redirectURI: URL(string: "myapp://oauth/callback")!)
let oauth = OAuthClient(configuration: configuration)
let tokens = TokenStore(oauth: oauth, persistence: KeychainTokenPersistence(service: "com.example.myapp"))
let client = YotoClient(configuration: configuration, tokens: tokens)

// Sign in: open `request.url` (ASWebAuthenticationSession, a browser…), then hand back the redirect.
let request = oauth.makeAuthorizationRequest()
let callbackURL: URL = /* the redirect your app received */
try await tokens.store(try await oauth.completeAuthorization(request, callbackURL: callbackURL))

// Edit a playlist without losing anything.
let playlists = try await client.myContent()
var card = try await client.card(id: playlists[0].cardId)
card.title = "Bedtime stories"
let audio = try await client.uploadAudio(try Data(contentsOf: fileURL), fileName: "wolf.mp3", contentType: "audio/mpeg")
card.appendTracks([(audio: audio, title: "The Wolf")])
try await client.update(card)
```

```swift
import YotoRealtime

let player = try await client.players().first { $0.isOnline }!
let connection = PlayerConnection(deviceId: player.deviceId) { try await tokens.validAccessToken() }
try await connection.connect()
try await connection.send(.play(cardId: card.cardId))
for await state in connection.states { print(state.batteryLevel ?? 0, state.chapterTitle ?? "") }
```

Notes:
- Playback options use fields Yoto's API doesn't document (`config.resumeTimeout`, `config.shuffle`,
  `config.autoadvance`, `editSettings.autoOverlayLabels`); see `CardSettings`.
- Uploads are deduplicated by SHA-256: uploading the same file twice reuses it (`yoto:#<sha256>`).
- `HTTPTransport` is the only network seam: pass a stub to test your code without the network.

## Use the CLI

```sh
swift build -c release && cp .build/release/yoto /usr/local/bin/
yoto login --client-id <client ID>        # opens the browser; the session goes to the keychain
yoto playlists
yoto create "Bedtime" ~/Music/Stories/    # one track per file, natural order
yoto players
yoto play "Bedroom" <card-id>
yoto help
```

## Development

```sh
swift build
swift test
```

Tests run offline against canned responses. Live tests (they **edit and publish** a playlist, then
restore it: use a throwaway copy) run only when `YOTO_ACCESS_TOKEN` and `YOTO_LIVE_CARD_ID` are set;
the MQTT live test needs `YOTO_ACCESS_TOKEN` and `YOTO_LIVE_DEVICE_ID`.

See [CONTRIBUTING.md](CONTRIBUTING.md) and [SECURITY.md](SECURITY.md).

## License

MIT, see [LICENSE](LICENSE).
