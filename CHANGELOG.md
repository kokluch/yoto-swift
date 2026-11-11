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
- `yoto` CLI: login, playlists, show, create, add, rename, delete, backup, players, status, play,
  pause, resume, stop, volume.
