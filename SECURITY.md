# Security

Please report vulnerabilities privately, through GitHub's
[private vulnerability reporting](https://docs.github.com/code-security/security-advisories/guidance-on-reporting-and-writing-information-about-vulnerabilities/privately-reporting-a-security-vulnerability)
on this repository, not in a public issue. You'll get an answer within a week.

What the library does to protect accounts:
- OAuth with PKCE only; no client secret is ever needed or stored.
- Tokens are kept through `TokenPersistence`; `KeychainTokenPersistence` stores them in the
  keychain. The library never logs tokens.
- Refresh tokens are single use: a refresh replaces both tokens atomically, and concurrent callers
  share one refresh.

Problems in Yoto's own services should go to Yoto.
