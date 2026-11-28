# AGENTS.md

Instructions for AI coding agents working on yoto-swift. Humans: see [CONTRIBUTING.md](CONTRIBUTING.md).

## Project

A Swift package for Yoto's player API: `YotoAPI` (REST: OAuth with PKCE, playlists as a lossless
`Card` model, uploads, icons, family library, players), `YotoRealtime` (MQTT player control) and
the `yoto` CLI (`YotoCLI`). No third-party dependencies. Swift 6.2, strict concurrency,
macOS 15+ and iOS 18+ (the CLI is macOS only).

## Commands

```sh
xcrun swift build
xcrun swift test                                   # offline, must pass before every commit
xcrun swift test --filter CodableCardTests         # one suite
xcodebuild -scheme YotoAPI -destination 'generic/platform=iOS' build   # iOS still builds
Scripts/release.swift <version> --dry-run          # never run without --dry-run unless asked
```

Use Xcode's toolchain (`xcrun swift`). Live tests (`LiveCardTests`, `LivePlayerTests`) need a real
account (`YOTO_ACCESS_TOKEN`…) and publish changes: don't run them unless asked.

## Architecture

- **Requests**: every REST call goes through `YotoClient`'s private `send`/`perform`
  (`YotoClient.swift`): bearer token from `TokenStore`, one retry after a 401 via
  `refreshAfterRejection(of:)`, then `YotoAPIError.sessionExpired`. Endpoints for players, the
  family library and uploads are `YotoClient` extensions in their own files. `HTTPTransport` is
  the only network seam (`URLSession` conforms; tests use `StubTransport`, which replays canned
  responses per path and records requests).
- **Tokens**: the `TokenStore` actor refreshes shortly before expiry and keeps a single
  `refreshTask`, so concurrent callers share one refresh (Yoto's refresh tokens are single use).
  `hasSession(requesting:)` discards a session made with other scopes.
- **Card model**: `Card` → `CardContent` / `CardConfig` / `CardMetadata` (`CardParts.swift`) →
  `Chapter` → `Track` (`Chapter.swift`). Each level decodes with `FieldReader`, keeps the rest in
  `UnknownFields` and encodes with `FieldWriter`; the header of `FieldCoding.swift` explains the
  rules. `@LocalOnly` values (list identities, icon and preview URLs) are left out of `==`,
  hashing and coding. Playback options and details are computed properties over stored fields
  (`CardSettings.swift`, `TrackEvents.swift`).
- **Loading and saving a card**: `card(id:)` fetches the editable and the playable variants
  concurrently and copies media URLs from the playable one (`attachMedia`). `update`/`create`
  POST `/content` with `CardUpdate`: only the card ID (not when creating), title, content and
  metadata, with media totals recomputed. Every chapter editor renumbers chapter keys and labels
  (`renumberChapters`).
- **Uploads**: audio asks for an upload URL by SHA-256 (none means Yoto already has the file),
  PUTs it, then polls until transcoded (`uploadAudio`). Icons are sent raw, with a multipart form
  as fallback when Yoto answers 400 or 415.
- **Realtime**: the `PlayerConnection` actor speaks MQTT 3.1.1 (hand-written `MQTTCodec.swift`)
  over `URLSessionWebSocketTask` to Yoto's AWS IoT broker, authenticated by a JWT custom authorizer
  in the username. It subscribes to `device/<id>/data/events`, `…/data/status` and
  `…/response`, publishes commands to `device/<id>/command/<suffix>`, and folds messages into
  `PlayerState` (`merge`) for its `states` stream.
- **CLI**: `YotoCLI.swift` holds the usage text, the dispatch and `Session` (client ID and port in
  `~/Library/Application Support/yoto-swift/cli.json`, tokens in the keychain); `Arguments` is a
  small parser (no ArgumentParser dependency); `LoopbackCallback` is a one-shot localhost server
  for the OAuth redirect.
- **Docs and release**: DocC catalogs in `Sources/*/*.docc` (`.spi.yml` for the Swift Package
  Index); `Scripts/release.swift` dates `CHANGELOG.md`, tags, pushes and publishes the GitHub
  release (see `RELEASING.md`).

## Rules

- **No private data**, anywhere (code, tests, fixtures, docs, commit messages): no client IDs,
  tokens, emails, real card or device IDs, and no names of private projects. Fixtures are real
  responses trimmed to their shape, with made-up IDs.
- **Nothing is lost**: Yoto replaces the whole card on update. New fields go through
  `FieldReader`/`FieldWriter` like the others, never a rebuilt JSON; a structure that doesn't fit
  (content, chapters, tracks) must fail to decode rather than be edited. `CodableCardTests` checks
  round trips.
- **Undocumented API behavior** (fields, quirks): say what was observed in the doc comment.
- **Tests with every change** (Swift Testing, `StubTransport` for HTTP, no network).
- **Changelog**: every change users can see adds a line under `## [Unreleased]` in
  `CHANGELOG.md` (Keep a Changelog sections: Added, Changed, Deprecated, Removed, Fixed, Security).
- **Public API**: [Swift API Design Guidelines](https://www.swift.org/documentation/api-design-guidelines/),
  a doc comment on every public symbol, `Sendable` types. While in `0.x`, breaking changes are
  allowed but go under "Changed" or "Removed" in the changelog.
- Code, comments, docs and commit messages in English.
