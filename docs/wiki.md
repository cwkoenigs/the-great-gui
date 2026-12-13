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
- ds-next — the engine behind Docs, New Project and repository curation: the app runs `ds-next docs`, `ask-docs`, `project-guide --gui` and `curate` (`DocsLibrary`, `DocsChat`, `ProjectGuide`, `RepositoryLibrary`), and `make update-dependencies` keeps its checkout current.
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
- [The modern look · plan (built 2026-11-09; see DECISIONS local-013)](modern-look.md)
- [New Project from the canon: to implement](new-project.md)
- [Infra details for a repository](repository-infrastructure.md)
- [Team tooling: to implement](team-tooling.md)

### state

- [Where it is weak](state/FINDINGS.md)
- [Audit log](state/LOG.md)
- [What to improve](state/PLAN.md)
- [What really works](state/WORKS.md)
<!-- miki:pages:end -->
