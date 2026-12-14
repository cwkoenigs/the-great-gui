# local-053: Add and remove files in the scaffold preview

## Status

accepted

- **Date:** 2026-11-26
- **Context:** A person tailoring a scaffold needs to change which files it creates.
- **Decision:** Both file trees offer Add File and Remove File with an explicit project or reusable scaffold scope. Project additions and removals belong to the current draft. Reusable changes go through ds-next and update the local scaffold version and file index. Each removal shows its destination before confirmation.
- **Consequences:** The preview selects a new file immediately and falls back to a visible file after removal. ds-next checks new paths and refuses conflicting destinations. The manifest and interview stay under generator control.
- **Validation:** Tests compare the reviewed tree to a created repository, exercise stale and conflicting paths, and check which changes appear in a subsequent project.
