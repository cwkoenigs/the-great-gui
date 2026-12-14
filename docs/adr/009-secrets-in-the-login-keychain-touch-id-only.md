# local-009: Secrets in the login keychain, Touch ID only where asked

## Status

accepted

- **Date:** 2026-11-09
- **Context:** Secrets must live in the macOS Keychain and never in the registry, the history or a log;
  some commands must ask for Touch ID. Clark chose, when asked: Touch ID only for `gate = true` commands,
  a ⌘K section in the main window for the secrets screen.
- **Options considered:**
  1. **Data-protection keychain with SecAccessControl**: per-item biometrics, but it needs an application
     identifier entitlement and provisioning, which a SwiftPM build signed with a self-made certificate
     does not have.
  2. **Generic-password items in the login keychain**: chosen. Service = the bundle identifier, account =
     the secret's name. Access is the Keychain's own: tied to the identifier and the signing certificate.
  3. **Touch ID on every secret use**: offered, declined; the Keychain guards the items, the gate is explicit.
- **Decision:** `Secrets.SecretStore` (names, get, set/replace, delete; listing reads attributes only so it
  never prompts). `AppModel.launch` fetches each `keychain:` value into the environment and the redaction
  list; a missing or denied secret refuses the run with the fix. `Gate.ask` wraps LocalAuthentication's
  `deviceOwnerAuthentication`: Touch ID with the password as fallback, every run, the command's name in
  the prompt; cancel means no run. The embedded terminal cannot be redacted and the README says so.
- **Consequences:** With ad-hoc signing the Keychain asks again after every rebuild (local-010). Secret
  values exist in the app's memory while a run is prepared and in the child's environment; a program that
  prints them in the terminal frame shows them.
- **Validation:** `SecretsTests` round-trips against the login keychain under a throwaway service and
  removes its items. The live window was driven with a test instance under its own service.
