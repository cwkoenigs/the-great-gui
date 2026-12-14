# local-035: The Keychain is read off the main thread; `make install` makes a signing identity

## Status

accepted

- **Date:** 2026-11-13
- **Context:** A Keychain dialog froze the window: the read for a run, and the comparison of each
  credential file on the Secrets screen, were on the main thread. An ad-hoc signed build is a new app to
  the Keychain after every rebuild, so every update asked again, per secret. At work no Apple ID,
  account or email may be involved (Clark).
- **Decision:** A run that needs a secret goes to a new status, `unlocking` ("reading the Keychain"),
  while `RunEnvironment.build` runs detached; the answer is matched to the run by a new `RunState.id`.
  The Secrets screen's look runs detached and only the newest answer is taken. `scripts/identity.sh`,
  run by `make install`, makes a self-signed code-signing certificate on the Mac with `openssl`, imports
  it into the login keychain and names it in `.sign-identity`; a Mac that has one keeps it. No trust
  setting is added: `codesign` signs with a self-signed identity that is named outright.
- **Consequences:** Run is disabled while a run is unlocking, so a second click cannot queue a second
  dialog. Rows on the Secrets screen arrive a moment after the screen. Store, Restore and Save in the
  Secrets screen still call the Keychain on the main thread. The first build signed with a new identity
  asks for the login password once, so `codesign` may use the key.
- **Validation:** In a scratch bundle with a made-up secret: with the Keychain dialog up, a click on
  another row selected it; after Deny the command said why it did not run. The identity script was run
  whole against a throwaway keychain (made, named, found again); an app was signed with such a
  certificate. Not run against a real login keychain: this Mac already has `the-great-gui dev`.
