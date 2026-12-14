# local-014: Edit, delete and reorder rewrite one block, not the file

## Status

accepted

- **Date:** 2026-11-10
- **Context:** Clark found no way to edit a command in the window and the + easy to miss. He chose, when
  asked: the same form as New, filled in; Delete (asked first) and reordering by drag, not Duplicate; both
  looks; `great-gui edit` and `remove` for the skill; a New Command button at the foot of the sidebar.
- **Options considered:** regenerating the file from the model through TOMLKit's encoder (drops comments,
  hand formatting and order); editing in place in the detail pane (more native, more work, two looks
  diverge); rewriting only the block named (chosen).
- **Decision:** `RegistryWriter` reads the file as a preamble and `[[command]]` blocks, each block the
  comment lines directly above its header through the line before the next block, named by the TOML
  parser. `replace` renders the new command between the old block's comments and trailing blank lines;
  `remove` drops the block and its comments; `reorder` takes every name once and puts the blocks in that
  order with one blank line between. All three re-parse the whole file before an atomic write, as `append`
  does, and auto-commit `edit NAME`, `rename A to B`, `remove NAME` or `reorder commands`. The form's text
  fields are filled by the inverses of the spec parsers (`paramSpec`, `envSpec`). In the window: ⌘E and
  an Edit toolbar button open the form filled; a row's context menu has Run, Edit…, Delete…; ⌘⌫ asks in
  a confirmation dialog (modern) or an approval frame (terminal); drag reorders the modern list while no
  filter hides rows, ⌥↑↓ move the selected command within its group in the terminal look. Edit Registry
  File moved to ⌥⌘E. `great-gui edit` overlays the flags given on the command as it is.
- **Consequences:** A parameter description containing `=` or `;` does not round-trip through the form's
  text notation; the CLI and the file do. History stays under the old name after a rename. Reordering
  normalises the blank lines between blocks to one. A block the splitter cannot name (unusual shape) is
  refused with a pointer to the file, never guessed at.
- **Validation:** `RegistryEditTests` (split keeps every byte; replace keeps comments, spacing and the rest
  of the file and refuses unknown or duplicate names; remove takes the comment too and leaves one trailing
  newline; reorder keeps blocks whole and needs every name once; spec round trips). Both looks driven live
  on a test instance with its own registry, history and Keychain service.
