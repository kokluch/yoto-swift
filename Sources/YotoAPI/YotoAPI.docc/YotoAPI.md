# ``YotoAPI``

Sign in to Yoto, and read and edit "Make Your Own" playlists, icons, the family library and players.

## Overview

``YotoClient`` talks to Yoto's REST API on behalf of a signed-in account. ``OAuthClient`` signs in
with OAuth 2 and PKCE (no client secret), and ``TokenStore`` keeps the session valid, rotating
Yoto's single-use refresh tokens.

Playlists are ``Card`` values: typed `Codable` models that keep every field they don't model and
write it back unchanged. Yoto replaces the whole card on update, so edits made with this library
never erase what another app set.

To control players in real time, see the `YotoRealtime` module.

> Important: This project is unofficial: it isn't affiliated with, endorsed by or supported by
> Yoto Ltd.

## Topics

### Essentials

- <doc:GettingStarted>
- ``YotoConfiguration``
- ``YotoClient``

### Signing in

- ``OAuthClient``
- ``AuthorizationRequest``
- ``PKCEPair``
- ``TokenStore``
- ``TokenSet``
- ``TokenPersistence``
- ``KeychainTokenPersistence``
- ``InMemoryTokenPersistence``

### Playlists

- ``ContentSummary``
- ``Card``
- ``Chapter``
- ``Track``
- ``CardCategory``
- ``EndOfTrackBehavior``
- ``TrackEndCommand``
- ``CardHealth``
- ``CardArchive``
- ``LocalOnly``

### Audio, icons and titles

- ``TranscodedAudio``
- ``AudioUploadPhase``
- ``AudioFiles``
- ``DisplayIcon``
- ``IconCatalog``
- ``TitleCleaner``
- ``DuplicateFinder``

### Family and players

- ``FamilyCard``
- ``LibraryGroup``
- ``Player``
- ``PlayerSettings``

### Errors and testing

- ``YotoAPIError``
- ``HTTPTransport``
