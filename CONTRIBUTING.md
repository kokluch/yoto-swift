# Contributing

Thanks for helping! A few rules keep the library useful and safe:

- **No secrets in the repository**: no client IDs, tokens, card IDs or device IDs from a real
  account in code, tests or fixtures. Tests use canned responses (`StubTransport`); trim real
  responses to their shape before adding them as fixtures.
- **Keep unknown fields**: `Card`, `PlayerSettings` and friends wrap Yoto's raw JSON so fields the
  library doesn't model survive a round trip. New accessors read and write that JSON; they don't
  rebuild it.
- **Tests with every change** (Swift Testing). `swift test` must pass offline.
- **Live tests** (`YOTO_ACCESS_TOKEN` …) are opt-in and must restore what they change.
- Code, comments and docs in English. Public API follows the
  [Swift API Design Guidelines](https://www.swift.org/documentation/api-design-guidelines/).
- Undocumented API behavior you rely on: note it in a doc comment (what you observed, and when).

Open an issue first for larger changes. By contributing, you agree to license your work under the
MIT license of this project.
