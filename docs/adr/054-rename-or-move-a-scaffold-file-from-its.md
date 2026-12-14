# local-054: Rename or move a scaffold file from its preview

## Status

accepted

- **Date:** 2026-11-26
- **Context:** Renaming a file and moving it to another folder both change its relative path. A person may have already edited its contents in the preview.
- **Decision:** Both viewers offer one path editor with a project or reusable scaffold scope. A project move retains the original file identity and any edited text until creation. A reusable move takes the raw template and updates canon’s file index. The preview keeps an existing project override attached to its source after a reusable move.
- **Consequences:** The new path appears in the tree and keyboard picker. ds-next validates the destination tree before writing. Other files can be edited separately when they refer to a moved file.
- **Validation:** Model and creation tests cover repeated moves, stale files, path collisions, working edits and placeholder rendering in the next project.
