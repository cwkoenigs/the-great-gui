# New Project from the canon: to implement

Status: **revision 3; G1 closed; Phases 1 and 2 complete; ds-next G2 and G3 fixes applied**
(2026-11-24). ds-next `42caf60`, `32145e1`, `25f0db2` and `62778d0` are on `new-project-contract`, at
version 0.3.0. Waiting on the Windows CI run, then the ds-next release. Revision 3 applies G1's second-round fixes as the reviewer
prescribed them; see Review gates. It follows the canon's
[[change-cadence]]: intake, discovery, phases, review gates.

**Preview update (2026-11-24).** The local Great GUI now has a **Scaffolds** screen.
It loads this catalog and sends the same identity and answers to `ds-next new --json --preview`.
That additional operation returns the rendered files as `[{path, content}]` in memory. **Create Project…** on the preview now opens a parent folder picker and passes the previewed
request to `ds-next new --json --dir PARENT`. The screen reports the result and offers
**Show in Finder** for a completed repository.

**File editing (2026-11-26).** The native Scaffolds preview and the New Project terminal’s file
viewer can both apply changes to rendered project files. Starter files from the canon also
offer a source editor that preserves placeholders. Saving a source updates its local scaffold
version and index. The project creation contract checks each edited file against its preview
and includes accepted project edits in the initial commit. Both viewers also offer
**Add File…** and **Remove File…** for the current project or its reusable scaffold.
**Rename or Move…** changes the path in either scope and keeps the moved file selected.

## Intake

**What.** A New Project sheet in the-great-gui. A person picks one of the canon's accepted scaffolds,
answers its questions in a form, and gets a committed repository without opening a terminal.

**Why.** The window is the way the team's tooling reaches people ([team-tooling.md](team-tooling.md)), and
starting a project is where the team's practices start. The canon's scaffolds carry those practices
(standards, AGENTS.md, DECISIONS.md, the pre-push hook), so the window offers those scaffolds and
nothing else.

**Repos.** `ds-next` (Phases 1 and 2) and `the-great-gui` (Phase 3). `canon` is read, not changed.

**Non-goals.**

- No templates or file writing in the-great-gui. `ds-next` stays the only thing that builds a project,
  for the window, the terminal's `/new` and agents alike.
- No change to what a scaffold produces, and no new scaffolds.
- No per-scaffold questions. Every scaffold asks the same three answers (name, purpose, owner).
- The builder does not run `uv sync` or the new project's tests. "Created" means the definition under
  The contract, not "its tests pass".
- `ds create` (the separate `ds` repository) is not touched. See Follow-ups.

**Commands.**

- `ds-next`: test `uv run pytest -q`. For lint, AGENTS.md names `uv run ruff check .`, but ruff is not
  in the project's environment (see Baseline), so this plan uses `uvx ruff check .`.
- `the-great-gui`: `make check` (tests, tokens, tools-only build), `make snapshot` for visual QA.

**Done when** a person on a teammate's Mac, set up through `ds-system`, can do all of this:

- open the sheet, choose a scaffold, answer the questions and press Create;
- get a project that is **complete** in the contract's sense;
- see a bad answer under its own field;
- see a clear state when ds-next is missing or too old, when the canon has changed since the sheet
  opened, and when a create was stopped or failed partway.

## Discovery and baseline

What already exists (line numbers as of `ds-next` `main` and `the-great-gui` `main`, 2026-11-23):

- **Building.** `ds-next new NAME --answers FILE.toml [--dir DIR]` (`cli.py:58-73`) calls
  `scaffold.write` (`scaffold.py:356-387`), which:
  - refuses a symlinked destination, or one with files other than `.git`;
  - writes each file in turn, with `mkdir(parents=True, exist_ok=True)` and plain writes;
  - runs `git init`, installs the pre-push hook and commits.

  `new` then runs `reconcile.check` and prints its summary without acting on `rep.ok`.
- **Answers** (`scaffold.py:96-147`) are `name`, `purpose`, `scaffold`, `owner` (a blank owner is
  refused; an omitted one defaults to the git user), `test_cmd`, `lint_cmd`, `tags`, `snowflake`,
  `notes` and `declines`. `from_toml` passes the file's keys straight to the constructor.
  `resolve` refuses a scaffold that is unknown or not accepted.
- **The terminal's `/new`** (`ui.py:770-830`):
  - narrows the scaffolds by the words typed after `/new`;
  - takes the name and purpose defaults from the remaining words;
  - normalizes the name (`scaffold.normalize_name`) and checks it (`scaffold.name_problem`);
  - validates with `Answers`, then `render`, then "the folder already exists" (any folder, empty or
    not).
- **Scaffold identity.** `index.json` gives each scaffold a `version` and a 12-character `hash` over
  `SCAFFOLD.md` and its templates (`kb.py:250-257`). `render_scaffold` raises `CanonError` when the
  files no longer match the hash (`kb.py:265-268`). The MCP tool `scaffold_project` creates only
  for an `(id, version, hash)` that `scaffold_get` returned in the same session (`agent.py:157`,
  `agent.py:184-193`).
- **The canon on disk.** `Canon()` raises `FileNotFoundError` when there is no `index.json`
  (`kb.py:140-145`). A corrupt index raises `JSONDecodeError` or `KeyError` from `_index`. `new` does
  not pull the canon; `ds-next mcp` does.
- **Errors print to stdout.** `_err` writes through the stdout console (`cli.py:31-36`).
- **The window runs ds-next** through a login shell in two places:
  - `DocsChat.swift:92-108` interpolates a fixed provider word, waits until EOF and exit with no
    deadline, and discards stderr;
  - `DocsLibrary.swift:135-170` shell-quotes its one path and adds `~/.local/bin`,
    `/opt/homebrew/bin` and `/usr/local/bin` to PATH (`toolEnvironment`).

  `ProcessRun` (`Runner.swift`) streams one merged stdout and stderr pipe and has `terminate()`.
  None of the three has a deadline.
- **Registry parameters** are text only, so a registry command cannot offer the choice of scaffold.
  Hence a sheet.
- **Rules for new code** (`AGENTS.md`):
  - views use the `Kit` primitives: a `SheetFrame`, no system `Form` and no segmented picker;
  - no `@State`;
  - a model built for a test or a snapshot uses `Snapshot.inertScheduler(in:)`, a throwaway
    `SecretStore` service and `watch: false`.
- **Bootstrap** continues with a checkout that failed to pull (`canon/bootstrap.sh:76-78`). So
  "ran `ds-system update`" does not prove a teammate has the new ds-next.

Baseline gaps, recorded as recommendations:

- `new` does not catch `ScaffoldError` or `OSError`. Phase 2 fixes this for the paths it touches.
- ruff is not installed in ds-next's environment, and there are 40 existing findings. Not fixed here.

## The contract

The window and ds-next talk through three operations. Each prints exactly one result. A result is
compact UTF-8 JSON on **a single line**, and it is the **last line of stdout**. ds-next writes a
newline first, so the result starts on its own line even when a login file printed text without
one. Anything earlier on stdout belongs to the shell, and the window ignores it.
Diagnostics go to stderr only, so in `--json` mode `_err` and every other print go to stderr.

| Operation | Command | stdin |
| --- | --- | --- |
| catalog | `ds-next scaffolds --json` | none |
| check | `ds-next new --json --check --dir PARENT` | the request |
| create | `ds-next new --json --dir PARENT` | the request |

With `--json`, the name comes from the request. Giving `NAME` as well, or `--answers` as well, is a
usage error: exit 2 with code `usage`. Without `--json`, `new` behaves exactly as today.

**Versioning.** Every result carries `"contract": 1`.

- Within contract 1, fields may be **added** and the window ignores fields it does not know.
- Removing, renaming or changing the meaning of a field means contract 2.
- The window accepts only the contract numbers it knows.

### The catalog

```json
{"contract": 1, "op": "catalog", "ok": true,
 "canon": {"root": "/Users/…/Developer/canon", "commit": "03b9c51", "committed": "2026-11-19", "dirty": false},
 "scaffolds": [
   {"id": "ml-pipeline", "version": 1, "hash": "2b7ca807207b", "title": "ML pipeline", "path": ["ml-pipeline"],
    "type": "ml-pipeline", "outputs": ["model", "features"], "tags": ["python", "package", "ml", "pipeline", "snowflake"],
    "about": "Features in, a trained model out. …", "standards": 29}],
 "questions": [
   {"key": "name", "label": "name", "kind": "text", "required": true,
    "help": "lowercase words joined by hyphens, like ds-next", "example": "feed-model"},
   {"key": "purpose", "label": "purpose", "kind": "text", "required": true,
    "help": "one line: what it does and for whom", "example": "Weekly feed use per barn, for the barn managers"},
   {"key": "owner", "label": "owner", "kind": "text", "required": true, "default": "ckoenigs",
    "help": "who answers for this repo; the git user by default"}]}
```

- Only accepted scaffolds are listed.
- Each question `key` is the name of the answer it fills. The choice of scaffold is not a question;
  it is the `scaffolds` list.
- `owner` is required, and `default` is what the window fills in first.
- Contract 1 has one question `kind`, `text`. The window shows an unknown kind as a text field with
  its label.
- `canon.dirty` is true when the canon checkout has uncommitted changes. The window shows a notice;
  creating is still allowed, because the scaffold's hash pins its content.
- The catalog never pulls the canon. The window shows `committed` ("canon as of 19 Nov") so an old
  clone is visible.
- A catalog that fails is `"ok": false` with code `canon_unavailable` and exit 1. That covers no
  canon, and an unreadable or corrupt `index.json`. Exit 2 with no JSON still means "too old".

### The request (check and create)

```json
{"contract": 1,
 "scaffold": {"id": "ml-pipeline", "version": 1, "hash": "2b7ca807207b"},
 "answers": {"name": "feed-model", "purpose": "Weekly feed use per barn, for the barn managers", "owner": "ckoenigs"}}
```

- `scaffold` is copied from the catalog entry the person chose.
- Check and create both refuse, with `scaffold_changed`, when the canon's current version or hash for
  that id differs from the request. Creating also re-verifies the templates against the hash
  (`render_scaffold`), which gives `canon_inconsistent` when they no longer match.
- Contract 1 allows exactly the answer keys `name`, `purpose` and `owner`, each a string. An omitted
  `owner` takes the git user; a blank one is refused.
- These all refuse, with nothing written: unknown keys at either level, a value of the wrong type, a
  missing `contract`, a `contract` other than 1, and a request that is not a JSON object.

### The result of check and create

```json
{"contract": 1, "op": "create", "ok": true, "state": "complete", "path": "/Users/…/Developer/feed-model",
 "scaffold": {"id": "ml-pipeline", "version": 1, "hash": "2b7ca807207b"}, "files": 14,
 "commit": "4e1d2aa", "canon": {"adopted": 29, "pending": 0, "errors": 0}}

{"contract": 1, "op": "create", "ok": false, "state": "none", "path": "/Users/…/Developer/feed-model",
 "error": {"code": "destination_exists", "field": "name", "message": "feed-model/ already exists in /Users/…/Developer"}}

{"contract": 1, "op": "create", "ok": false, "state": "partial", "path": "/Users/…/Developer/feed-model",
 "error": {"code": "git_failed", "field": null, "message": "`git commit` failed: …",
           "recovery": "The folder holds the files but no commit. Remove it and create again, or commit by hand."}}
```

A successful check returns `"op": "check", "ok": true, "state": "none"`, the `path` it would create,
and the scaffold. `path` is present on every result after the request is parsed.

**State** says what is on disk, so the window never has to guess:

| state | Meaning | Exit |
| --- | --- | --- |
| `none` | Nothing was created or changed. This includes a `mkdir` of the destination that failed. | 0 for a check; 2 for a refusal |
| `partial` | ds-next created the destination folder, and there is no commit. Any number of files may be written, including none. | 1 |
| `committed` | Files written and committed, but a later step failed: the hook did not install, or reconcile reports errors. | 1 |
| `complete` | Committed, the pre-push hook installed and executable, `git status` clean, and `reconcile.check(path).ok`. | 0 |

**Error codes** are stable within contract 1. `field` names the answer to highlight, or is null.

| Code | State | Field | When |
| --- | --- | --- | --- |
| `bad_request` | none | — | not JSON, not an object, wrong types, missing parts |
| `unsupported_contract` | none | — | `contract` is not 1 |
| `unknown_key` | none | the key | a key contract 1 does not have |
| `usage` | none | — | `NAME` or `--answers` given with `--json`; a relative `--dir` |
| `invalid_answer` | none | `name`, `purpose` or `owner` | the `Answers` checks; for `name` the error adds `"suggestion": normalize_name(input)` |
| `scaffold_unknown` | none | — | no such id, or not accepted |
| `scaffold_changed` | none | — | version or hash differ from the request |
| `canon_unavailable` | none | — | no canon, or an unreadable or corrupt `index.json` |
| `canon_inconsistent` | none | — | templates do not match the index (`CanonError`) |
| `parent_missing` | none | — | `--dir` does not exist or is not a directory |
| `destination_exists` | none | `name` | anything at the destination, even an empty folder |
| `write_failed` | none or partial | — | `OSError` creating the destination (`none`), or writing into it after ds-next created it (`partial`) |
| `git_failed` | partial or committed | — | git is missing, fails, or times out (60 s per call) |
| `hook_failed` | committed | — | the pre-push hook is not installed |
| `reconcile_failed` | committed | — | reconcile raises, or reports errors |
| `internal` | as known | — | anything else; the message says where |

Nothing is ever deleted or retried by ds-next or by the window. `recovery` says what a person can do.

### Creating the destination

On the `--json` path ds-next creates the destination with one exclusive `mkdir` (no parents) before
it writes anything. So when two creates race for one name, exactly one gets the folder and the other
gets `destination_exists` with state `none`. Check reserves nothing: create runs every check again.

This matches the terminal's rule of "any existing folder is refused". The TOML path and the MCP path
keep `write`'s current rule, which accepts an empty or `.git`-only folder, because an agent may
scaffold into an empty clone.

## Running ds-next from the window

A new `CanonCLI` model in the-great-gui runs every operation. It is built on `Process`, not on
`DocsChat`'s pattern.

- **Arguments.** No answer text is ever placed in a shell line. The answers travel only in the stdin
  JSON. The command is `$SHELL -lc 'exec ds-next "$@"' ds-next <args…>`, so the flags and the parent
  path reach ds-next as separate arguments and are never parsed by the shell.
- **Paths.** The window expands `~` itself and sends an absolute `--dir`; ds-next refuses a relative
  one with `usage`. The process runs in a fresh temporary directory, never in the parent folder.
- **Environment.** `DocsLibrary.toolEnvironment()` (adds `~/.local/bin`, `/opt/homebrew/bin`,
  `/usr/local/bin`), plus `NO_COLOR=1` and `TERM=dumb`, without any `GREAT_GUI_*` variable.
- **Output.** stdout and stderr are drained at the same time into separate buffers, each capped
  (stdout 1 MB, stderr 64 KB). Output past the cap is read and discarded, so the process never blocks
  on a full pipe. The last non-empty line of stdout is decoded; the last 20 lines of stderr are kept
  to show when something fails.
- **Deadlines and stopping the process.** The deadlines are catalog 15 s, check 15 s and create 120 s.
  - Foundation's `Process` starts the child as the leader of its own process group, and the
    children ds-next starts (git, a signing program, a hook) join that group. This was checked on
    2026-11-23 with a Python process in the middle.
  - When a deadline passes, the window signals the **group**: `killpg(pid, SIGTERM)`, then
    `killpg(pid, SIGKILL)` after 3 s. It reaps the leader.
  - After the leader exits, the window reads the pipes for at most 2 s more, then closes them. So a
    descendant that left the group, or still holds a pipe, cannot keep the sheet waiting.
  - ds-next also gives each git call a 60 s timeout.
- **What the window can tell apart:**
  - missing executable: the shell exits 127, or stderr says the command is not found;
  - ds-next too old: exit 2 with no JSON on stdout, or an unknown `contract`;
  - malformed output: the last line is not a result;
  - a failure ds-next reported: a valid result with `ok: false`.

  For the catalog and for check, each gets its own message, and only "too old" says to run
  `ds-system update`.

  **A create is different.** Once a create has been started, anything short of a trustworthy result
  leaves the state `unknown`, because files may be on disk. That includes a crash, malformed output, an
  unknown contract and a missing result. A result is trustworthy only when all of these hold:
  - it has the request's `op`;
  - `ok` agrees with `state` (`ok` is true only for `complete`, or for `none` on a check);
  - the exit code agrees with the State table;
  - `path` is the destination that was requested.

  A result that fails any of these counts as malformed.
- **One request at a time.** Each request has an id, and a result that arrives for an earlier id is
  ignored. Create is disabled while a request runs.
- **Stopping.** While a create runs, Esc or closing the sheet asks "Stop creating?". Stopping, a
  deadline, quitting the app (which signals the group the same way), or an untrustworthy result
  leaves the state **unknown**. The sheet then shows the path with Show in Finder, and runs a check for the same name.
  If that returns `destination_exists`, the sheet says the folder may be incomplete. No retry under
  the same name is offered until the folder is dealt with.

## Phase 1: the catalog from ds-next

**Objective:** ds-next prints the catalog, built from the same question definitions the terminal's
`/new` uses, while `/new` keeps all of its behavior.
**Inputs:** G1 accepted for this revision. The branch `new-project-contract` from ds-next `main`.
**Scope:**

- **Questions.** `scaffold.py` gets the shared question data, `NEW_QUESTIONS`: key, label, kind,
  required, help, example, and where the default comes from (`git_user` or none).
- **Terminal adapter.** `ui.cmd_new` builds its `Field`s from `NEW_QUESTIONS` plus a terminal-only
  adapter. The adapter keeps four behaviors: the scaffold choice narrowed by the typed words, the
  name and purpose defaults taken from those words, `normalize_name` and `name_problem` on the name,
  and the owner default.
- **The command.** `ds-next scaffolds`: a readable table by default, and the catalog with `--json`,
  including `canon.commit`, `committed` and `dirty`.

Out of scope: any change to how `/new` looks.
**Deliverable:** one commit on the branch: the questions, the adapter, `scaffolds`, and tests.
**Exit criteria:** `uv run pytest -q` passes, and `uvx ruff check .` reports no finding in a changed
line, nor more than the baseline's 40. New tests:

- `--json` lists exactly the accepted scaffolds of the test canon, each with its version and hash, and
  `contract: 1`. Nothing but the result is on stdout.
- `canon_unavailable` comes back when there is no canon or a corrupt `index.json`. `dirty` is true
  after a file in the test canon is edited.
- Form-construction tests of `/new`. `/new python cli feed-model Weekly use` gives the right candidate
  list and the right name and purpose defaults. The name field normalizes `Feed Model` to
  `feed-model` and refuses `class`. The owner defaults to the git user.
- The existing `test_agent_ui.py` tests pass.

On this Mac, `ds-next scaffolds --json` lists the canon's five scaffolds.

## Phase 2: check and create from JSON

**Objective:** a program can check and create a project with one call each, and always learn what is
on disk afterwards.
**Inputs:** Phase 1's commit on `new-project-contract`, with its exit criteria met.
**Scope:**

- **`new --json [--check]`** reads the request and returns the results, states and error codes of The
  contract. All its output goes to stderr except the one result line. The `NAME` argument becomes
  optional and is refused together with `--json`.
- **`scaffold.write`** gets two additions, both used only by the `--json` path: an `exclusive` flag
  (one `mkdir` of the destination, no parents) and the scaffold identity that must still hold. Its
  git calls get a 60 s timeout.
- **One read of the canon.** A new `Canon.scaffold_snapshot(id)` takes the scaffold's index entry
  once. It reads `SCAFFOLD.md` and every template's bytes once, and computes the digest from those
  bytes.
  - The snapshot is refused when its digest differs from the index (`canon_inconsistent`), or when
    its version or hash differs from the request (`scaffold_changed`).
  - Rendering uses the snapshot's bytes, not a second read, and the snapshot is checked before the
    destination is created.
  - `render_scaffold` itself is rebuilt on the snapshot, so the TOML and MCP paths get the same
    guarantee.
- **The result line.** In `--json` mode it is written as a newline, the JSON, and a newline.
- **Version.** ds-next goes from `0.2.0` to `0.3.0` in this commit, before G2 and G3, so the reviewed
  delta is what ships.
- **Failures.** `OSError` at every step is caught and mapped to a state. `reconcile.check` runs inside
  that handling, and `rep.ok` decides between `committed` and `complete`.
- **The plain path.** `new` without `--json` also catches `ScaffoldError` and `OSError`, and prints an
  error instead of a traceback.

Out of scope: new answers, and the TOML and MCP paths' rule for the destination.
**Deliverable:** one commit on the branch: the `new` and `write` changes and tests.
**Exit criteria:** `uv run pytest -q` passes, with no new ruff findings as in Phase 1. New tests:

- **Requests.** Malformed JSON, a non-object, `null`, a missing or wrong `contract`, unknown keys at
  both levels, wrong types, a blank owner (`invalid_answer`), `NAME` given with `--json`, and a
  relative `--dir`. Each gives its code, state `none`, exit 2, and nothing written. An **omitted**
  owner is not a refusal: the project is created with the git user as owner.
- **Framing.** With a login file that prints text without a final newline, the result is still the
  last line on its own and decodes.
- **One read.** A template changed on disk after the snapshot is taken does not reach the files: the
  verified bytes are rendered. A template changed before the snapshot gives `canon_inconsistent`.
- **Answers.** A bad name (with its `suggestion`), an empty purpose and an unknown scaffold each give
  the right `field`. A version or hash mismatch gives `scaffold_changed`. A template edited after the
  index was built gives `canon_inconsistent`.
- **Destinations.** An existing folder, even an empty one, gives `destination_exists`. A missing
  parent gives `parent_missing`. Two creates of one name started together: exactly one `complete`,
  the other `destination_exists`. A folder made between a check and a create gives
  `destination_exists`.
- **Partial work.** An unwritable parent gives `write_failed`, state `none` and exit 2, and creates
  nothing. A destination that ds-next created, but where the first file fails to write, gives
  `write_failed`, state `partial` and exit 1, and leaves an empty folder. A failing `git commit`
  gives `git_failed` and `partial`; test it with `commit.gpgsign=true` and no key. git missing from
  PATH gives `git_failed`. A hook that fails to install gives `hook_failed` and `committed`.
  Reconcile reporting errors gives `reconcile_failed`. Each returns `path` and `recovery`, and
  nothing is deleted.
- **Complete.** For every scaffold in the test canon: one commit, a clean `git status`, an executable
  `.git/hooks/pre-push`, and `reconcile.check(path).ok`. The files match what the TOML path builds.
- **Text.** Non-ASCII answers (`Café 日本`) in `purpose` and `owner` come back intact in the files and
  in the result. A parent path with spaces, an apostrophe, `$(x)`, `;` and non-ASCII characters works.
- **The plain path** prints an error, not a traceback, for a forced git failure.

**Real-canon smoke**, run on this Mac against `~/Developer/canon`: create every accepted scaffold
with `--json` in a temporary folder. Each must be `complete`, and its own `test_cmd` must pass after
`uv sync`.

As built, the test uses the `smoke` marker and runs only with `DS_SMOKE=1`, following the repo's
`live` and `DS_LIVE=1` convention, because it syncs five projects. It also skips when there is no
canon. Run on 2026-11-23: all five passed.

## Phase 3: the New Project sheet

**Objective:** a person creates a project from the window, including on a teammate's Mac.
**Inputs:**

- ds-next's branch has passed its G3, is merged to ds-next `main`, and is installed on this Mac.
  `ds-next scaffolds --json` returns contract 1.
- The work in progress on the-great-gui's `main` is committed or set aside, and the list in Baseline
  is refreshed just before starting.
- The branch `new-project-sheet` from the-great-gui `main`.

**Scope:**

- **Opening it:** a New Project button at the foot of the sidebar beside New Command, a File menu
  item, and ⇧⌘N.
- **The sheet** is a `SheetFrame`. It shows:
  - the scaffold choice: title, about, outputs, how many standards apply;
  - one `LabeledField` per question;
  - the parent folder, from a new Settings entry that defaults to `~/Developer`;
  - "canon as of …", plus a notice when `dirty`.
- **Create** runs check, then create, through `CanonCLI`. It shows each error under its `field`, or at
  the foot when there is none, and shows the name's `suggestion` as a one-click fix.
- **The states** after a create:
  - `complete`: the path and canon counts, with Open in Finder, and Open in Visual Studio Code only
    when it is installed;
  - `partial` and `committed`: the path, the message and `recovery`;
  - `unknown`: as described under Running ds-next from the window. This includes a create that
    crashed or returned an untrustworthy result;
  - before any create, a missing ds-next, one that is too old, or malformed output from the catalog
    or a check: an `EmptyState` with a message for each.
- **Version.** the-great-gui goes from `0.1.0` to `0.2.0` in the last commit, before G2 and G3.
- No question or scaffold is spelled out in Swift.

**Deliverable:** commits on the branch: `CanonCLI`, the sheet and its model, Settings, tests and
snapshots.
**Exit criteria:** `make check` passes. Every test model uses `Snapshot.inertScheduler(in:)`, a
throwaway `SecretStore` service and `watch: false`. New tests:

- **Decoding.** The catalog, the results, and unknown fields and kinds.
- **The request.** It is encoded correctly, and no answer text ever appears in the process's
  arguments.
- **With a fake ds-next** (a script on a test-controlled PATH and `GREAT_GUI_SHELL`):
  - field errors go to the right field;
  - every state is shown;
  - for the catalog and check, the missing, too-old and malformed cases each get their own message;
  - a create that crashes, prints malformed output, reports an unknown contract, or returns a result
    whose `op`, `ok`, `state`, exit code or `path` disagree gives `unknown`, not an `EmptyState`;
  - a shell that prints before `exec`, with or without a final newline, is handled;
  - a ds-next that hangs is stopped at its deadline and reaped, and gives `unknown` for a create;
  - a ds-next whose child hangs: the group is signalled and the child is gone after the deadline;
  - a descendant that keeps the stdout pipe open does not hold the sheet more than 2 s past the
    leader's exit;
  - Stop during a create gives `unknown`;
  - a late result for an earlier request is ignored;
  - a double Create starts one process.
- **Against the real ds-next**, skipped when it is not on PATH: the catalog decodes, and a check for a
  new name in a temporary folder returns `ok`. This runs with PATH reduced to what a Finder-launched
  app has, so `toolEnvironment` must find ds-next.

`make snapshot` draws the sheet in both themes, light and dark, in the empty, filled, error,
complete and unknown states.

A real interaction on this Mac:

- create a `python-package` project from the window, with the app opened from Finder and a parent
  folder whose name has a space;
- in the new project, `ds-next reconcile` is clean and `uv run pytest -q` passes;
- create the same name again and see `destination_exists` under the name.

## User-visible changes, for approval

- ds-next gains a `scaffolds` command, and `new` gains `--json` and `--check`. Without `--json`, `new`
  changes in one way only: a git or file failure prints an error instead of a traceback.
- The terminal's `/new` changes in one way, introduced in Phase 1 and **approved by the developer on 2026-11-23**: the
  owner field is marked required (`*`). `Answers` always refused a blank owner, but `/new` showed
  that error under the purpose field. The shared questions now mark it required in both places.
  To undo it, set `required=False` on the owner `Question`, and the catalog would then say the same.
- the-great-gui gains the New Project sheet, its button, its menu item, ⇧⌘N, and one Settings entry
  (where new projects go).

## Decisions to record

- ds-next `DECISIONS.md`:
  - the contract, its number, and that it only grows within a number;
  - that the `--json` path creates the destination exclusively;
  - that the result is the last line of stdout.
- the-great-gui `DECISIONS.md`:
  - the window never writes project files, and ds-next builds every project;
  - no answer text is ever placed in a shell line.

## Review gates

The sequence, one branch per repository:

1. **G1** on this plan. Revision 1 returned revise; this revision answers it.
2. **ds-next:** Phase 1, then Phase 2, as commits on `new-project-contract`. **G2** on that diff once
   Phase 2's tests pass. **G3** on the branch delta against `main` before merging. Then the ds-next
   release (see Rollout).
3. **the-great-gui:** Phase 3 on `new-project-sheet`, which starts only after the ds-next release.
   **G2** on its diff once `make check` passes. **G3** on its branch delta before merging. Then the
   window's release.

Each external review is asked for first; a declined one is done internally and noted here. Applying
a reviewer's own prescribed edits needs no new round. A revision that adds scope does.

| Gate | Date | Reviewer | Verdict | Next action |
| --- | --- | --- | --- | --- |
| G1 (revision 1) | 2026-11-23 | Codex CLI 0.162.1, gpt-6.1-sol, high effort (approved by the developer) | revise: 7 high, 4 medium | Specify the request and response protocol, atomic creation and recovery, the subprocess lifecycle, a review sequence that can be followed, and the matching tests, before Phase 1. |
| G1 (revision 2) | 2026-11-23 | same | revise: of the 11 prior findings, 5 resolved and 6 partly; new: 2 high, 5 medium, 1 low | Amend revision 2 to resolve the contradictions and lifecycle gaps before Phase 1. |
| G1 closed | 2026-11-23 | — | the second round's eight fixes applied as prescribed (revision 3) | No third round, per the cadence rule that applying a reviewer's own prescribed edits needs no new review. Phase 1 may start. |
| G2 (ds-next) | 2026-11-23 | Codex CLI 0.162.1, gpt-6.1-sol, xhigh effort (concurrency and file writes), on `git diff main...HEAD` (approved by the developer) | revise: 2 high, 3 medium | Fix the five findings, with regression coverage, before closing G2. |
| G2 closed | 2026-11-23 | — | the five fixes applied as prescribed, in ds-next `25f0db2`; each new test fails on `32145e1` | No new round. G3 reviews the whole branch delta. |
| G3 (ds-next) | 2026-11-24 | Codex CLI 0.162.1, gpt-6.1-sol, xhigh effort, on the full `git diff main...HEAD` (approved by the developer) | revise: 3 medium | Fix the three findings, and check the contract tests on macOS and Windows before merging and releasing 0.3.0. |
| G3 fixes | 2026-11-24 | — | applied as prescribed, in ds-next `62778d0`; each new test fails on `25f0db2`; macOS: 286 passed, 3 skipped, ruff at 40, smoke passed | Still open: the Windows run. CI runs only on a pull request or a push to `main`. |

G3 findings (ds-next), all fixed in `62778d0`:

1. (medium) A hooks folder that could not be read after the commit (`PermissionError` from
   `is_file()`) left the create with no result.
2. (medium) A file error inside `install_hook` (a folder where the hook file goes) came before the
   commit, so it gave `git_failed`/`partial`. The plan says `hook_failed`/`committed`.
3. (medium) A test wrote a Windows path into git config by hand, where backslashes are escapes.
   Every config change now goes through `git config --file`.

Also added: `new --json` prints one result line even for an error nobody foresaw. It has no `state`,
so the window treats it as unknown.

G2 findings (ds-next), all fixed in `25f0db2`:

1. (high) `_git_out` read a failed git call as empty output. A failed `git status` looked clean, and a
   failed HEAD lookup gave `complete` with an empty `commit`.
2. (high) A commit whose post-commit hook timed out was reported `partial`, with "no commit".
3. (medium) `_git_user` and `canon_lib_source` ran git with no timeout.
4. (medium) The plain path ran reconcile outside its error handling.
5. (medium) The process race test was serialized: the second process got its request only after the
   first had finished.

How the review was run: `codex review --base main` does not accept review instructions, so the diff
went to `codex exec` on stdin, with the instructions and read-only access to the repo.

A correction: during G2 I claimed that a hook holding git's pipes would make `subprocess.run` outlive
its timeout. A run against `32145e1` showed this is not so on macOS. Python waits for the pipes after
a kill only on Windows. `run_git` uses temporary files, which covers Windows. Two first drafts of the
regression tests passed on `32145e1` and so proved nothing: one had a `sleep` not on PATH, and one
broke HEAD in a way that also changed `git status`. Both were rewritten until they failed there.

G1 on revision 2, new findings:

1. (high) Stopping signals only ds-next, so git, signing programs or hooks could outlive it. A check
   on 2026-11-23 found that Foundation's `Process` already starts the child as its own process-group
   leader, and that a grandchild started by Python joins that group. The fix is therefore to signal
   the group (`killpg`) explicitly and to stop reading the pipes after a grace period.
2. (high) A create that crashes, or prints output that is malformed or of an unknown contract, must
   show `unknown`, not an `EmptyState`. Reject results whose `op`, `state`, `ok` and exit code
   disagree.
3. (medium) An unwritable parent fails the `mkdir`, so its state is `none`, not `partial`. A folder
   created with no file written yet is `partial`.
4. (medium) `render_scaffold` hashes the templates, then reads them again, so a canon update in
   between could render bytes the hash never covered. Read the bytes once, verify them, and render
   from them.
5. (medium) A login file that prints without a final newline joins its text to the JSON line. Start
   the result on its own line, and test output with no final newline.
6. (medium) The version bumps come after G3, so the shipped delta escapes review. Put them in the last
   commit before G3.
7. (medium) The install smoke test would pass on a catalog-only checkout, and rollback is not
   verified. Record the release SHA, check the installed checkout and build against it, run a check
   after installing, and verify the state after a rollback.
8. (low) Phase 2 lists an omitted owner among the refusals, but the contract says an omitted owner
   defaults to the git user.

G1 findings and where revision 2 answers them:

| # | Severity | Finding | Answered in |
| --- | --- | --- | --- |
| 1 | high | The request is unspecified: `type` versus `scaffold`, the name given twice, and a blank owner. | The request; the `usage` and `unknown_key` codes; Phase 2's request tests |
| 2 | high | Not every operation or failure is covered, and `_err` prints to stdout. | The contract (one result on the last line, stderr, codes, versioning); Running ds-next from the window |
| 3 | high | `written` cannot describe partial creation, and it contradicts an example. | The State table; Phase 2's partial-work tests |
| 4 | high | Check then create is no protection against concurrency, and the destination rules differ. | Creating the destination; Phase 2's race tests |
| 5 | high | No deadline or cancellation. | Running ds-next from the window (deadlines, Stop, the `unknown` state); Phase 3's fake-ds-next tests |
| 6 | high | The login-shell boundary needs safe arguments and PATH handling. | Running ds-next from the window (arguments, paths, environment); the path tests in Phases 2 and 3 |
| 7 | high | The catalog's identity is not enforced. | The request's `scaffold`; `scaffold_changed` and `canon_inconsistent`; `canon.dirty` |
| 8 | medium | Moving the questions loses `/new`'s dynamic behavior. | Phase 1's adapter and its form-construction tests |
| 9 | medium | Success claims more than is verified. | "complete" in the State table; Phase 2's complete tests and real-canon smoke |
| 10 | medium | Merge prerequisites conflict with the gates. | The sequence above: phases as commits on one branch, a G3 per repository |
| 11 | medium | The rollout lacks reproducible install and recovery checks, and the work-in-progress list was incomplete. | Rollout; Phase 3's inputs and its test-model rule; Baseline (corrected) |

## Rollout

Owner: the developer (ckoenigs), for both repositories.

**ds-next release.** Version 0.3.0 was set in Phase 2 and reviewed at G3.

- Merge the reviewed branch to `main` and push. Record the merge commit here as the **release SHA**.
- On this Mac, run `ds-system update`. Bootstrap can carry on after a failed pull, so check the
  install. All three of these must hold:
  - the installed checkout is the release: `git -C ~/Developer/ds-next rev-parse HEAD` prints the
    release SHA, and `git -C ~/Developer/ds-next status --short` prints nothing;
  - the catalog works:

    ```sh
    ds-next scaffolds --json | tail -1 | python3 -c 'import json,sys; d=json.load(sys.stdin); assert d["contract"] == 1 and d["scaffolds"], d; print("catalog ok", len(d["scaffolds"]))'
    ```

  - a check works. Run `ds-next new --json --check --dir /tmp` with a request for an unused name;
    it must return `"op": "check", "ok": true`. This proves check and create shipped, not only the
    catalog.

**Window release.** Version 0.2.0 was set in Phase 3 and reviewed at G3.

- Merge the reviewed branch to `main` and push. Record the merge commit as the window's release SHA.
- On this Mac, use **Update…**. Settings (⌘,) shows the commit the app was built from, and it must be
  the release SHA. Then open the sheet, check that it lists the scaffolds, and run a check by
  pressing Create with a name that is already taken.

**Second-Mac check, before telling the team.** On a teammate's Mac (or a fresh user account):

- run `ds-system update`, then the three ds-next checks above;
- update the window, and create a `python-package` project from it;
- in that project, check `ds-next reconcile` and `uv sync && uv run pytest -q`;
- check that `canon-lib` resolves from the canon's git tag, not a local path (`canon_lib_source`
  falls back to a path that works only on the machine that made the repo);
- check the git identity and, where it is set, commit signing;
- check that Visual Studio Code being absent only hides its button.

**Order and rollback.**

- ds-next first. A window that arrives before ds-next shows the "update ds-next" state instead of a
  broken form.
- **Rolling back ds-next:**
  - `git revert -m 1 <release SHA>` on ds-next `main`, push, then `ds-system update`;
  - check that `git -C ~/Developer/ds-next rev-parse HEAD` prints the revert commit;
  - check that `ds-next scaffolds --json` now fails with "No such command";
  - check that `ds-next new NAME --answers FILE.toml` still builds a project;
  - check that the sheet shows the "update ds-next" state.
- **Rolling back the window:**
  - `git revert -m 1 <window release SHA>` on the-great-gui `main`, push, then **Update…**;
  - check that Settings shows the revert commit, and that the New Project button is gone.
- No Snowflake object, secret or grant is involved.

## Follow-ups, not in this plan

- **Deploying a canon-made project with `ds`.** `ds deploy` needs `ds.yaml` and `.ds/` (Dockerfile and
  specs). The canon's `ml-pipeline` scaffold leaves publishing to "the deploy and promote verbs", so
  it creates neither. A `ds init` that adds them to an existing repository would close the gap.
- **Retiring `ds create` and its templates**, including the `template.yaml` manifests (ds commit
  `cea8bb3`), once projects come from the canon.
- **Richer sample code in the canon.** `ds`'s `ml` template has data, inference, monitoring, job and
  service modules that the canon's `ml-pipeline` lacks. Moving them would be a new scaffold version
  in the canon.
- **Per-scaffold questions** in `SCAFFOLD.md` front matter. The catalog already carries
  `questions`, so the window would not change.
- **The ruff baseline in ds-next**: add ruff to its dev dependencies and clear the 40 findings.

## Baseline runs (2026-11-23, before any change)

- **ds-next** (`main`, clean): `uv run pytest -q` gives 216 passed, 2 skipped. `uv run ruff check .`
  fails to start because ruff is not a dependency of the project. `uvx ruff check .` reports 40
  findings, 11 of them fixable.
- **the-great-gui** (`main`): `make test` gives 101 tests and 0 failures (TerminalDesign 10,
  Secrets 11, Scheduler 8, Runner 6, Registry 45, GreatGUI 21). That run was against the working tree,
  which holds uncommitted work that is not part of this plan:
  - modified: `DECISIONS.md`, `README.md`, `Sources/GreatGUI/CLI.swift`,
    `Sources/GreatGUI/Model/AppModel.swift`, `Sources/GreatGUI/Modern/ModernWindow.swift`,
    `NewCommandSheet.swift`, `SettingsView.swift`, `TerminalPane.swift`,
    `Sources/Secrets/SecretStore.swift`, `Tests/GreatGUITests/GreatGUITests.swift`,
    `Tests/SecretsTests/SecretStoreTests.swift`;
  - new: `Sources/GreatGUI/Model/ScratchSession.swift`, `Sources/GreatGUI/Modern/ScratchScreen.swift`.

  The first version of this list was cut short; G1 caught it.
- **canon** (`main`, at `03b9c51`): five accepted scaffolds: analysis, ml-pipeline, python-cli,
  python-package and streamlit-app.
