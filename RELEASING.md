# Going public (checklist)

The repository starts private. When the owner says go:

1. Re-read the history for anything private: `git log -p | grep -iE "tpc_|token|secret|@"`
   (client IDs, tokens, emails, real card or device IDs).
2. Confirm the license (MIT by default) and the "Unofficial" notice in the README.
3. Make it public: `gh repo edit kokluch/yoto-swift --visibility public --accept-visibility-change-consequences`.
4. Turn on private vulnerability reporting and Dependabot alerts in the repository settings.
5. Check that CI runs (it is skipped while the repository is private).
6. Move the CHANGELOG entry to a date and tag: `git tag 0.1.0 && git push --tags`.
7. Bobine can then depend on the tagged URL instead of the submodule, if preferred.
