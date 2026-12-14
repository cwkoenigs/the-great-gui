# local-034: The installer names no host; a build says what it was built from

## Status

accepted

- **Date:** 2026-11-13
- **Context:** The README and `install.sh` pointed at one git host; teammates clone from another. The
  built app's Info.plist had an empty version, because `bundle.sh` looked for a name `Version.swift` does
  not have. The work Macs can read from github.com, so the build may fetch its packages there.
- **Decision:** `install.sh` has no default address: run from a checkout it uses that; otherwise it needs
  `GREAT_GUI_REPO`. The README's install line says `ADDRESS`. The wait for Apple's command-line tools
  ends after twenty minutes with a message. When `~/.local/bin` is not on PATH the installer asks, in a
  terminal, whether to add one line to `~/.zprofile`. It honours `GREAT_GUI_REGISTRY` and `GREAT_GUI_TEAM`.
  `bundle.sh` reads `static let string`, fails loudly when it finds no version, and writes the short commit
  (with `+changes` for a tree with uncommitted tracked changes) as `GreatGUICommit`; `great-gui version`
  and Settings show `0.1.0 (commit)`.
- **Consequences:** `great-gui version` prints more than a bare number. A debug binary outside a bundle
  shows the bare version. The packages still come from github.com at build time.
- **Validation:** `sh -n` on the scripts; the no-address refusal and the PATH question's three answers run
  in a throwaway home folder (the terminal check stubbed); the version lines run on their own; a scratch
  bundle with the key printed `0.1.0 (d94ef47+changes)`. `bundle.sh` and `install.sh` were not run whole:
  they replace the app Clark is running.
