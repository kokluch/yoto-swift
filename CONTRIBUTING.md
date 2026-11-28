# Contributing

Thanks for helping! Issues and pull requests are welcome; for larger changes, open an issue
first so we can agree on the approach.

## Rules

- **No secrets or private data in the repository**: no client IDs, tokens, emails, card IDs or
  device IDs from a real account, in code, tests, fixtures or commit messages. Tests use canned
  responses (`StubTransport`); trim real responses to their shape, with made-up IDs, before adding
  them as fixtures.
- **Keep unknown fields**: Yoto replaces the whole card on update, so `Card`, `Chapter` and
  `Track` keep every field they don't model and write it back unchanged (`FieldCoding.swift`).
  New fields are read with `FieldReader` and written with `FieldWriter`; they never rebuild the
  JSON from scratch.
- **Tests with every change** ([Swift Testing](https://developer.apple.com/xcode/swift-testing/)).
  `swift test` must pass offline.
- **Live tests** (`YOTO_ACCESS_TOKEN` …) are opt-in and must restore what they change.
- **Changelog**: add a line under `## [Unreleased]` in [CHANGELOG.md](CHANGELOG.md) for every
  change users can see (CI checks it; internal changes get the `skip changelog` label).
- **Public API** follows the
  [Swift API Design Guidelines](https://www.swift.org/documentation/api-design-guidelines/), with a
  doc comment on every public symbol.
- **Undocumented API behavior** you rely on: note it in a doc comment (what you observed, and when).
- Code, comments and docs in English.

## Development

```sh
swift build
swift test
```

Releases are made by the maintainer with `Scripts/release.swift` (see [RELEASING.md](RELEASING.md)).

Everyone taking part follows the [code of conduct](CODE_OF_CONDUCT.md). By contributing, you
agree to license your work under the MIT license of this project.
