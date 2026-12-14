# the-great-gui

the-great-gui is a native Mac app, with a command line (`great-gui`) beside it, for the terminal commands a person keeps: one registry file, `commands.toml`, to browse, run and schedule them from, their secrets held in the macOS Keychain, a list of the programs the Mac should have, and a team's shared registry followed read-only. The same window reads the docs of registered repositories, starts new projects from ds-next's scaffolds and keeps a local Markdown wiki; it is a Swift package, built on the Mac it runs on with Apple's command-line tools alone.

## Uses

- macOS 26 — the only platform: a SwiftUI and AppKit window, built and signed on the Mac it runs on (`Package.swift`, `scripts/bundle.sh`). Its own tools `sips` and `iconutil` make the app icon (`assets/make-icon.sh`), and `osascript` asks the running app to quit before an update reopens it (`scripts/update.sh`).
- Apple command-line tools — `swift`, `git`, `make` and `codesign` build, sign and update the app, and `xcrun` runs the wiki's offline test (`scripts/test-wiki-offline.sh`); Xcode is optional (`Makefile`, `scripts/install.sh`).
- Python 3 — runs the helpers the app carries (`Sources/GreatGUI/Resources/*.py`) and the update, token and bundle scripts in `scripts/`; standard library only.
- macOS Keychain — holds every secret and every credential file as an item under the app's own service (`Sources/Secrets`), and the self-signed signing identity that keeps that access the same after a rebuild: the Mac's own `openssl` makes the certificate and `security import` adds it (`scripts/identity.sh`).
- launchd — runs the scheduled commands: one LaunchAgent for each command with a `schedule`, written and loaded by `Scheduler.sync` (`Sources/Scheduler/Scheduler.swift`).
- Touch ID (LocalAuthentication) — asked before a gated command runs, with the login password as the fallback (`Sources/GreatGUI/Model/Gate.swift`).
- macOS notifications — say when a scheduled run failed (`Sources/GreatGUI/Model/Notifier.swift`).
- Apple Intelligence on-device model — FoundationModels files a source into the wiki, answers questions from it and reviews it; Vision and PDFKit read the text of images and PDFs (`Sources/GreatGUI/Wiki/WikiAssistant.swift`).
- Git — the personal registry folder takes a commit for each change (`RegistryWriter`), the team's registry is a clone followed read-only (`TeamSync`), the update check is a `git fetch` in the app's own checkout (`UpdateCheck`), and the wiki saves its revisions to a repository inside its folder (`WikiHistory`). No git host is named in the code.
- GitHub — the build fetches its two Swift packages, TOMLKit and SwiftTerm, from github.com, read-only and with no sign-in (`Package.swift`).
- ds-next (`ds-next docs`, `ask-docs`, `ds-next project-guide --gui`, `ds-next curate`, `ds-next scaffolds --json`, `ds-next new --json`) — the engine behind Docs, New Project and repository curation: the app runs `ds-next docs`, `ask-docs`, `project-guide --gui` and `curate` (`DocsLibrary`, `DocsChat`, `ProjectGuide`, `RepositoryLibrary`), and `make update-dependencies` keeps its checkout current.
- ds-code — a checkout that `make update-dependencies` updates, builds and puts on the PATH the app gives ds-next; the app does not call it itself (`scripts/update_dependencies.py`).
- Docs renderer (Docusaurus) — the site `ds-next docs` builds with, inside ds-next (`src/ds_next/docs_site`) or a checkout of its own named by `DS_DOCS_SHELL`; the Docs screen shows the built site from a server on loopback (`Sources/GreatGUI/Model/DocsServer.swift`).
- canon — its terminal design export, `terminal-design/design-system/tokens.json`, is the source of `Sources/TerminalDesign/Tokens.swift` (`make tokens`, `scripts/gen_tokens.py`, found at `~/Developer/canon` or `DS_CANON`); its web kit is the reference for each primitive's look.
- Vercel — Infra Details for a repository: the Vercel CLI (`vercel api`, the person's own sign-in) reads the deployment behind a production hostname, once or on a schedule (`Sources/GreatGUI/Resources/refresh_vercel_infra.py`, `VercelInfrastructure`).
- Codex CLI — the Codex Helper terminal (`codex --no-alt-screen`), and one of the two providers that answer questions in Docs (`ds-next ask-docs --provider codex`).
- Cortex Code CLI — the other provider that answers questions in Docs (`ds-next ask-docs --provider cortex`).
- Agent runtimes (Claude Code, Codex, Hermes, Cortex Code) — `skills/*` and the team's skills are linked into the skills folder of each one that is installed (`scripts/install-skills.sh`, `TeamSync`).
- VS Code — the editor the repo is set up for (`.vscode/`), and where the app opens a cited source at its line, by a `vscode:` link (`Sources/GreatGUI/Model/RepositoryLibrary.swift`).
- Homebrew — installs JetBrains Mono, the design's typeface, when it is there (`scripts/install.sh`), and is the `brew` and `cask` method of a `[[tool]]`.
- uv — a `[[tool]]` method, and what installs ds-next from its lockfile in `make update-dependencies`.
- npm (Node.js) — a `[[tool]]` method, and what builds ds-code and the Docs renderer in `make update-dependencies`.
- pipx, pip, cargo, go — the other `[[tool]]` methods: asked what is installed, and run only when a person asks for an install or an update (`Sources/Registry/Tools.swift`).
- Snowflake CLI — a setting only: the Snowflake profile in Settings is passed to the shells the window opens as `SNOWFLAKE_DEFAULT_CONNECTION_NAME`; the app never runs `snow` (`Sources/GreatGUI/Model/AppModel.swift`).

## Not used

- ds-system — the team's update command, `ds-system update`, named in `docs/new-project.md` where it reviews how a teammate gets a new ds-next. Nothing in this repo runs it.
- internal GitLab — named in `docs/state/PLAN.md` as where a copy of the app is pushed for Macs that only pull from github.com. The build and the app never reach it; `gitlab-token` elsewhere is only the example name in the secrets help.
- Docker — named once, in `docs/new-project.md`, for the Dockerfile that `ds deploy` needs in a canon-made project. This repo has no container.
- the Anthropic API — `ANTHROPIC_API_KEY` is one of the example variable names in `skills/use-secret/SKILL.md`. The app calls no Anthropic service.
- Postgres — an example only: a credential the `use-secret` skill says it can hand to a command, and a `postgres://` address in a test of `.env` parsing (`Tests/SecretsTests/FileSecretsTests.swift`). The app has no database.
- so-curate-repo — a skill kept outside this repo. The Codex Helper's instructions point an agent to it for project findings, "when available" (`Sources/GreatGUI/Resources/Helper/AGENTS.md`); the app does not carry or run it.

<!-- miki:pages:start -->
## Pages

Every file in `docs/`, written by `miki index`. Do not edit this list.

- [Status](status.md)
- [Log](log.md)
- [The modern look · plan (built 2026-11-09; see decision local-013)](modern-look.md)
- [New Project from the canon: to implement](new-project.md)
- [Infra details for a repository](repository-infrastructure.md)
- [Team tooling: to implement](team-tooling.md)

### adr

- [local-001: A native SwiftUI app](adr/001-a-native-swiftui-app.md) — accepted
- [local-002: Tokens generated, primitives hand-ported](adr/002-tokens-generated-primitives-hand-ported.md) — accepted
- [local-003: JetBrains Mono installed per machine, not bundled](adr/003-jetbrains-mono-installed-per-machine-not-bundled.md) — accepted
- [local-004: Build and signing](adr/004-build-and-signing.md) — accepted
- [local-005: macOS 26 floor, Swift language mode 5](adr/005-macos-26-floor-swift-language-mode-5.md) — accepted
- [local-006: The command-line tools build, and `@State`](adr/006-the-command-line-tools-build-and-state.md) — accepted
- [local-007: TOMLKit and SwiftTerm](adr/007-tomlkit-and-swiftterm.md) — accepted
- [local-008: Where things live, which shell runs](adr/008-where-things-live-which-shell-runs.md) — accepted
- [local-009: Secrets in the login keychain, Touch ID only where asked](adr/009-secrets-in-the-login-keychain-touch-id-only.md) — accepted
- [local-010: A self-made signing certificate, kept out of git](adr/010-a-self-made-signing-certificate-kept-out-of.md) — accepted
- [local-011: Three doors, one writer](adr/011-three-doors-one-writer.md) — accepted
- [local-012: The registry is its own private repository, and every add is a commit](adr/012-the-registry-is-its-own-private-repository-and.md) — accepted
- [local-013: A second, native look over the same model](adr/013-a-second-native-look-over-the-same-model.md) — accepted
- [local-014: Edit, delete and reorder rewrite one block, not the file](adr/014-edit-delete-and-reorder-rewrite-one-block-not.md) — accepted
- [local-015: Updating is a pull and a rebuild, from the shell or the app menu](adr/015-updating-is-a-pull-and-a-rebuild-from.md) — accepted
- [local-016: Teammates install by building; no Apple account anywhere](adr/016-teammates-install-by-building-no-apple-account-anywhere.md) — accepted
- [local-017: Scheduled commands are launchd agents written from the registry](adr/017-scheduled-commands-are-launchd-agents-written-from-the.md) — accepted
- [local-018: The app icon is drawn by code and committed](adr/018-the-app-icon-is-drawn-by-code-and.md) — accepted
- [local-019: Whole credential files in the Keychain, as a path or as an environment](adr/019-whole-credential-files-in-the-keychain-as-a.md) — accepted
- [local-020: Agents use secrets by name: `secrets`, `exec`, masked output, a skill](adr/020-agents-use-secrets-by-name-secrets-exec-masked.md) — accepted
- [local-021: The app looks for a newer version daily and installs nothing](adr/021-the-app-looks-for-a-newer-version-daily.md) — accepted
- [local-022: Team tooling: a shared registry, registered installs, data back](adr/022-team-tooling-a-shared-registry-registered-installs-data.md) — proposed
- [local-023: The command line answers agents in JSON](adr/023-the-command-line-answers-agents-in-json.md) — accepted
- [local-024: Agents use stored secrets without approval](adr/024-agents-use-stored-secrets-without-approval.md) — accepted
- [local-025: The Data Science theme was tried and taken out](adr/025-the-data-science-theme-was-tried-and-taken.md) — rejected
- [local-026: The Paper and Ink theme, chosen in Settings and on by default](adr/026-the-paper-and-ink-theme-chosen-in-settings.md) — accepted
- [local-027: The team's registry is a separate repository, joined by address](adr/027-the-team-s-registry-is-a-separate-repository.md) — accepted
- [local-028: Tools are listed by the registry and installed only when asked](adr/028-tools-are-listed-by-the-registry-and-installed.md) — accepted
- [local-029: Every command answers in JSON; a run's own output goes to stderr](adr/029-every-command-answers-in-json-a-run-s.md) — accepted
- [local-030: Nine install methods, a form for tools, team changes spelled out, ink buttons](adr/030-nine-install-methods-a-form-for-tools-team.md) — accepted
- [local-031: A mirror on the team's own git host](adr/031-a-mirror-on-the-team-s-own-git.md) — accepted
- [local-032: One look; the terminal look and the gallery are removed](adr/032-one-look-the-terminal-look-and-the-gallery.md) — accepted
- [local-033: `make snapshot` draws the window, off screen](adr/033-make-snapshot-draws-the-window-off-screen.md) — accepted
- [local-034: The installer names no host; a build says what it was built from](adr/034-the-installer-names-no-host-a-build-says.md) — accepted
- [local-035: The Keychain is read off the main thread; `make install` makes a signing identity](adr/035-the-keychain-is-read-off-the-main-thread.md) — accepted
- [local-036: One visual language, drawn from the theme](adr/036-one-visual-language-drawn-from-the-theme.md) — accepted
- [local-037: A team command's schedule stays held back; a copy offers it as a switch that starts off](adr/037-a-team-command-s-schedule-stays-held-back.md) — accepted
- [local-038: `--capture` puts a run's output in the result object](adr/038-capture-puts-a-run-s-output-in-the.md) — accepted
- [local-039: The hub waits](adr/039-the-hub-waits.md) — accepted
- [local-040: A Mac starts in dark ds-next; the dog and the cat stay in the window](adr/040-a-mac-starts-in-dark-ds-next-the.md) — accepted
- [local-041: The second theme is called Paper and Ink, and the repository is public](adr/041-the-second-theme-is-called-paper-and-ink.md) — accepted
- [local-042: Save scratch terminal steps as a runnable command](adr/042-save-scratch-terminal-steps-as-a-runnable-command.md) — accepted
- [local-043: Set up reusable credentials once](adr/043-set-up-reusable-credentials-once.md) — accepted
- [local-044: Open canon and team skills from Great GUI](adr/044-open-canon-and-team-skills-from-great-gui.md) — accepted
- [local-045: Ask canon with Codex or Cortex](adr/045-ask-canon-with-codex-or-cortex.md) — accepted
- [local-046: Keep runs, registry writes and schedules tied to their owners](adr/046-keep-runs-registry-writes-and-schedules-tied-to.md) — accepted
- [local-047: Preserve local edits when updating a preview checkout](adr/047-preserve-local-edits-when-updating-a-preview-checkout.md) — accepted
- [local-048: Merge independent edits in the same file during Update](adr/048-merge-independent-edits-in-the-same-file-during.md) — accepted
- [local-049: Preview scaffold files before creating a project](adr/049-preview-scaffold-files-before-creating-a-project.md) — accepted
- [local-050: Create a project from its current scaffold preview](adr/050-create-a-project-from-its-current-scaffold-preview.md) — accepted
- [local-051: Open a guided project terminal from the sidebar](adr/051-open-a-guided-project-terminal-from-the-sidebar.md) — accepted
- [local-052: Edit project files and reusable scaffold templates in the preview](adr/052-edit-project-files-and-reusable-scaffold-templates-in.md) — accepted
- [local-053: Add and remove files in the scaffold preview](adr/053-add-and-remove-files-in-the-scaffold-preview.md) — accepted
- [local-054: Rename or move a scaffold file from its preview](adr/054-rename-or-move-a-scaffold-file-from-its.md) — accepted
- [local-055: Browse registered repositories in the Library](adr/055-browse-registered-repositories-in-the-library.md) — accepted
- [local-056: Run curation skills in the selected repository](adr/056-run-curation-skills-in-the-selected-repository.md) — accepted
- [local-057: Read repository knowledge in the shared Docs site](adr/057-read-repository-knowledge-in-the-shared-docs-site.md) — accepted
- [local-058: Keep distilled Docs questions on this Mac](adr/058-keep-distilled-docs-questions-on-this-mac.md) — accepted
- [local-059: Approve suggested FAQ pages in Recently Asked](adr/059-approve-suggested-faq-pages-in-recently-asked.md) — accepted
- [local-060: Offer local curation reminders for watched repositories](adr/060-offer-local-curation-reminders-for-watched-repositories.md) — accepted
- [local-061: Run the Great GUI helper in the installed Codex CLI](adr/061-run-the-great-gui-helper-in-the-installed.md) — accepted
- [local-062: Open a login shell from Terminal](adr/062-open-a-login-shell-from-terminal.md) — accepted
- [local-063: Keep a terminal for each local checkout](adr/063-keep-a-terminal-for-each-local-checkout.md) — accepted
- [local-064: Read repository Markdown in the shared Docs reader](adr/064-read-repository-markdown-in-the-shared-docs-reader.md) — accepted
- [local-065: Refresh Docs after local Markdown changes](adr/065-refresh-docs-after-local-markdown-changes.md) — accepted
- [local-066: Read environment details from the repository](adr/066-read-environment-details-from-the-repository.md) — accepted
- [local-067: Offer Vercel deployment tracking at registration](adr/067-offer-vercel-deployment-tracking-at-registration.md) — accepted
- [local-068: Show the last verified production commit on the Docs overview](adr/068-show-the-last-verified-production-commit-on-the.md) — accepted
- [local-069: Compare source revisions served on the same production hostname](adr/069-compare-source-revisions-served-on-the-same-production.md) — accepted
- [local-070: Summarize the verified deployment range in Docs](adr/070-summarize-the-verified-deployment-range-in-docs.md) — accepted
- [local-071: Update the selected dependency checkouts and rebuild on request](adr/071-update-the-selected-dependency-checkouts-and-rebuild-on.md) — accepted
- [local-072: Resume work from the registered repository’s handoff](adr/072-resume-work-from-the-registered-repository-s-handoff.md) — accepted
- [local-073: Draft project handoffs from local test results](adr/073-draft-project-handoffs-from-local-test-results.md) — accepted
- [local-074: Keep the personal wiki on this Mac](adr/074-keep-the-personal-wiki-on-this-mac.md) — accepted
- [local-075: Use the local wiki for repository and project tools](adr/075-use-the-local-wiki-for-repository-and-project.md) — accepted
- [local-076: Review and maintain the wiki on-device](adr/076-review-and-maintain-the-wiki-on-device.md) — accepted
- [local-077: Converse beside a wiki page](adr/077-converse-beside-a-wiki-page.md) — accepted
- [local-078: Show wiki files by filename](adr/078-show-wiki-files-by-filename.md) — accepted
- [local-079: Keep the live deployment out of the checkout](adr/079-keep-the-live-deployment-out-of-the-checkout.md) — accepted

### state

- [Where it is weak](state/FINDINGS.md)
- [Audit log](state/LOG.md)
- [What to improve](state/PLAN.md)
- [What really works](state/WORKS.md)
<!-- miki:pages:end -->
