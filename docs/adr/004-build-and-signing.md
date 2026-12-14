# local-004: Build and signing

## Status

accepted

- **Date:** 2026-11-09
- **Context:** No Xcode and no signing identity on the home Mac; the work Mac unknown. Keychain binds items
  to the identifier and the signing certificate.
- **Decision:** `swift build` plus `scripts/bundle.sh`, which wraps the binary as an `.app` and signs with
  `SIGN_IDENTITY` (ad-hoc by default). A self-signed code-signing certificate per Mac gives a stable
  identity. `BUNDLE_ID` defaults to `com.cwkoenigs.the-great-gui`; change it before any secret exists.
- **Consequences:** The default build re-prompts Keychain after each rebuild until a certificate is made.
