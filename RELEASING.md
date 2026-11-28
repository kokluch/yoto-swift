# Releasing

## Publishing a version

1. Check that `## [Unreleased]` in [CHANGELOG.md](CHANGELOG.md) lists everything users will notice.
2. Pick the version, following [Semantic Versioning](https://semver.org): while in `0.x`, a minor
   version may break the API; a patch never does.
3. Look first, then release:

   ```sh
   Scripts/release.swift 0.2.0 --dry-run
   Scripts/release.swift 0.2.0
   ```

The script stops unless you are on a clean `main`, up to date with `origin`, with the GitHub CLI
signed in (`gh auth login`), and the version comes after the latest tag. It then:

- builds and runs the tests;
- turns `## [Unreleased]` into `## [0.2.0] - <date>` (with a fresh, empty Unreleased section and
  the comparison links at the bottom);
- points the README's install snippet at the new version;
- commits "Release 0.2.0", creates the annotated tag `0.2.0`, and pushes both at once;
- publishes the GitHub release, with the changelog section as its notes.

Pre-releases (`1.0.0-beta.1`) are marked as such on GitHub and leave the README alone. If a step
fails, the script says how to finish or undo it.

## Going public (once)

1. Re-read the history for anything private: `git log -p | grep -iE "tpc_|token|secret|@"`
   (client IDs, tokens, emails, real card or device IDs, names of private projects).
2. Confirm the license (MIT) and the "Unofficial" notice in the README.
3. Make the repository public:
   `gh repo edit kokluch/yoto-swift --visibility public --accept-visibility-change-consequences`.
4. In the repository settings, turn on private vulnerability reporting, Dependabot alerts and
   Discussions.
5. Describe it:
   `gh repo edit kokluch/yoto-swift --description "Swift client for the Yoto player API, with a CLI (unofficial)" --add-topic swift,swift-package,yoto,api-client,mqtt,cli`.
6. Check that CI runs (it is skipped while the repository is private).
7. Release the first version: `Scripts/release.swift 0.1.0`.
8. Add the package to the [Swift Package Index](https://swiftpackageindex.com/add-a-package): it
   builds the documentation (`.spi.yml`) and tests every platform. Then add its badges to the
   README.
