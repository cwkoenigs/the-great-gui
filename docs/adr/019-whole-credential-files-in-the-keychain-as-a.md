# local-019: Whole credential files in the Keychain, as a path or as an environment

## Status

accepted

- **Date:** 2026-11-10
- **Context:** Clark asked for a way to hold a whole `.env` or a Snowflake `connections.toml` securely.
  Secrets were single values placed in a command's environment (local-009). The app goes to teammates,
  and he ruled that a secret's value must never move between Macs.
- **Options considered:** an env file only, never on disk (fits `.env`, not a file a tool reads from a
  fixed path); a file restored to its path (fits `connections.toml`); both (chosen, when asked). A second
  registry file for the pointers (two files to keep in step; declined) or `[[file]]` in `commands.toml`
  (chosen). A digest in a Keychain attribute so the list never reads a value (it would let anyone running
  as the user test guesses against a short file offline; declined) or comparing bytes (chosen).
- **Decision:** `[[file]]` (name, path, mode, desc) is a pointer; the bytes are one generic-password item
  under the name, in the same service as every secret. `Secrets.FileSecrets` compares, stores and
  restores: an atomic write through a private temporary file, mode 600 by default, folders it creates
  700, 1 MB at most, a file that differs left alone unless forced. A command's `env_file = "keychain:NAME"`
  is parsed by `DotEnv` at run time and joins the environment under the command's own `env`.
  `RunEnvironment.build` is the one place a run's environment is made, for the window and for
  `great-gui run`. `great-gui file [add|store|restore|remove]`, the secrets screen in both looks, and the
  `env_file` field of the form are the doors. The block splitter knows `[[file]]` headers, so editing,
  removing or reordering a command leaves the file blocks alone.
- **Consequences:** Listing the files reads their Keychain copies to compare, so an ad-hoc signed build is
  asked once per file after a rebuild (the certificate of local-010 quiets it); listing plain secrets still
  reads attributes only. Env-file values under six characters are not redacted. A restored file is on
  disk in the clear, as the tool that reads it requires. There is no export, import or sync, by rule.
- **Validation:** `RegistryFilesTests` (parsing, refusals, the writer, command edits beside file blocks)
  and `FileSecretsTests` against the login keychain under a throwaway service (every state, bytes that are
  not text, private folders, no temporary file left, refusals, the `.env` grammar, errors that never quote
  a line). Live: the command line against a scratch registry, service and folder.
