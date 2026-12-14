# local-010: A self-made signing certificate, kept out of git

## Status

accepted

- **Date:** 2026-11-09
- **Context:** Keychain access follows the signing certificate; this Mac had none, and Clark chose to make
  one in Keychain Access rather than have it generated from the command line.
- **Decision:** `scripts/bundle.sh` signs with `SIGN_IDENTITY`, else the first line of a git-ignored
  `.sign-identity` file, else ad-hoc. `make identity` lists the Mac's code-signing certificates and what
  the file names. README gives the three Keychain Access steps.
- **Consequences:** Each Mac makes its own certificate; nothing about signing is shared or committed.
