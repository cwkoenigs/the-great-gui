# local-050: Create a project from its current scaffold preview

## Status

accepted

- **Date:** 2026-11-24
- **Context:** A person has inspected a scaffold and wants to build the project using the same answers.
- **Decision:** Enable **Create Project…** after a successful preview. The person chooses a parent directory in the native folder picker. Send the previewed scaffold ID, version, hash and answers to the existing ds-next JSON create operation. Only ds-next writes the repository.
- **Consequences:** The destination is a new folder under the chosen parent. The screen reports the initial commit on success and surfaces ds-next’s recovery message when creation stops partway. An interrupted or inconsistent reply asks the person to inspect the intended destination.
- **Validation:** The integration test creates a repository from a preview, compares each previewed file with its contents on disk and checks that another create preserves a local edit.
