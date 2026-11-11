# Changelog

## 0.1.0 (unreleased)

First version, extracted from the Bobine app.

- `YotoAPI`: OAuth PKCE and token store, MYO playlists (lossless card model, playback options,
  metadata, streams, multi-track chapters), audio upload with transcoding (optional server-side
  loudness), covers, icons, family library and groups, players and their settings, local card
  archive.
- `YotoRealtime`: MQTT player control and live state.
- Card editing: combine chapters into one multi-track chapter, separate them again, copy
  chapters from another playlist without uploading.
- Card details: genres (`metadata.genres`), copyright, online-only playback.
- Track end commands (`events.onEnd`: stop, repeat).
- Public initializers for `FamilyCard` and `Player`, to rebuild them from a local cache.
- `uploadIcon` sends the raw image (with a `filename`), and a multipart form only if Yoto answers
  400 or 415: the form alone was refused with HTTP 400.
- `Chapter.hasIcon`: false for no icon or Yoto's "MYO Default Icon" (`DisplayIcon.myoDefaultMediaID`, put on
  tracks uploaded without one); `CardHealth.missingIcons` counts those chapters.
- `Chapter.IconSnapshot` and `Card.restoreIcon(_:ofChapter:)` put a chapter's icons back exactly.
- `Card`, `Chapter` and `Track` are typed `Codable` models that keep every field they don't model
  (and known fields with unexpected values) and write them back unchanged; `JSONValue`,
  `Card(json:)` and `card.json` are gone (use `JSONDecoder`/`JSONEncoder`, compare with `==`,
  which ignores local values). `Card.empty`. `Player` and `FamilyCard` are `Decodable`.
- `yoto` CLI: login, playlists, show, create, add, rename, delete, backup, players, status, play,
  pause, resume, stop, volume.
