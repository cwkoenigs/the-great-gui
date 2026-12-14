# local-069: Compare source revisions served on the same production hostname

## Status

accepted

- **Date:** 2026-11-29
- **Decision:** Link the live SHA to the Git host using the repository identified by the deployment. For a comparison, use two immutable Git revisions verified on the same production hostname and identify the base in the overview.
- **Consequences:** Multi-commit releases and rollbacks open a direct tree comparison on GitHub and GitLab. The overview identifies single-commit views and same-revision redeployments separately.
