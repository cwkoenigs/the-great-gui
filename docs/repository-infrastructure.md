# Infra details for a repository

An environment page tells a maintainer which release people are using, where it runs, and what it connects to.

Save one page per environment under `docs/infra/`, for example `development.md` and `production.md`. Great GUI uses the filename in the environment menu. A repository with one page opens it directly. A `README.md` in that folder can describe the release process and stays in the ordinary Docs list.

In Docs, open the repository overview and click **Infra Details** above the Docs list. When the repository documents several environments, each button includes the environment name.

Start with the fields you can verify for this environment. This example is for a hosted reporting app.

```markdown
# Development

## Build info

| Field | Value |
| --- | --- |
| Repository | [Reporting app](https://example.org/team/reports) |
| App target | Development reporting service |
| Data source | Reporting sandbox |

## Last recorded deployment

| Field | Value |
| --- | --- |
| Branch | main |
| Running commit | `9f21a8b` |
| Deployment ready at | 2026-03-02 18:42 UTC |
| Deployment created by | Release workflow |

## Runtime identity

| Field | Value |
| --- | --- |
| Runtime role | Report reader |

## App configuration

| Setting | Value |
| --- | --- |
| Preview reports | Enabled |
```

Use the deployment provider or release receipt for the deployed revision, version, actor and timestamp. Record the evidence or link to the release. A Snowflake service may also have a compute pool, query warehouse and runtime account. For a database-backed web app, the hosting target and database project often suffice. Include only operational facts appropriate for the repository’s readers and Ask Docs.

### Track a Vercel production deployment

Great GUI offers setup during repository registration when it finds a Vercel
project link, configuration file, Vercel app URL in the README or hostname-bound environment page. For a
checkout with no local Vercel files, select **Review Vercel Infra Details setup**
in the registration sheet. Review the hostname, team and environment filename,
then click **Enable Infra Details**. The first run verifies the production
deployment with your signed-in Vercel CLI. It creates the page or adds a
**Live deployment** section to your existing Markdown: one sentence and a pair
of markers that bind the page to the hostname. Commit that once. **Scheduled**
shows subsequent runs and lets you pause the five-minute check. You can reopen
setup from the repository’s **More** menu.

The five-minute check never edits the checkout. It saves the commit it verified
in Great GUI’s cache on this Mac, and the repository overview reads it from
there. A page in the checkout cannot hold the commit that is live: saving it is
a new commit, and on a branch that deploys, a new deployment. A failed lookup
keeps the last verified record.

A page set up by an earlier version has a table between its markers. Delete the
table and keep the two marker lines; the check says so each time it runs until
you do.

To set the check up by hand, put a hostname-specific pair of markers on
separate lines in the environment page, with nothing between them.

```html
<!-- vercel-deployment: reports.example.org -->
<!-- /vercel-deployment -->
```

Then schedule this in Great GUI with an interval such as `every 5m`, with the
checkout as its folder.

```sh
python3 /path/to/the-great-gui/scripts/refresh_vercel_infra.py docs/infra/production.md reports.example.org --scope example-team --production
```

#### A snapshot you take by hand

Without `--production` the same script writes a table into the page when you
run it, for an environment whose page you want to carry its own snapshot. Use
the plain markers `<!-- vercel-deployment -->` and `<!-- /vercel-deployment -->`
beneath a heading such as **Last recorded deployment**.

```sh
python3 scripts/refresh_vercel_infra.py /path/to/repo/docs/infra/development.md reports.example.org --scope example-team
```

The script uses the signed-in Vercel CLI to look up the ready deployment behind the alias. If the deployed commit is available locally and its root `package.json` has a version, the table includes it. The script replaces the table between the markers and keeps the surrounding Markdown. Nothing runs it for you: the table is as old as your last run, and it is an edit you commit.

In **Docs → Repositories**, open the repository overview to see the live commit
and the local date and time of the last successful production check. Hover over
the short commit to see the full SHA. Click it to open the source in your browser.
**Changes since** identifies the base of the GitHub or GitLab file diff. Great GUI
compares the two Git trees directly, including on rollbacks. It uses the last
revision observed on that hostname and checks recent Vercel history for a more
recent verified assignment. **Single commit** opens the individual commit when
a comparison is unavailable. A new deployment of the same revision is labeled
**Redeployed the same commit**. Each environment has its own check time.

**Latest deploy** shows the number of changed files and up to two highlights from
the verified Git range. For a forward deploy the highlights are commit titles.
For a rollback they describe the commits removed. Shallow or diverged history
shows example changed paths. If the checkout lacks a revision, **Live commit
only** shows the deployed commit’s subject when available. The summary updates
with the production check and uses committed source, so local edits stay out of it.

The open overview checks for new results every 30 seconds and when you return
to the page. Until this Mac has a successful check, it shows the commit recorded
in the environment page if available.

## Resume Project

Open **Repositories**, pick a checkout and click **Resume Project**, or open its overview in **Docs**. Great GUI remembers the last repository selected in Repositories for this canon.

Put the handoff in `docs/HANDOFF.md`. The overview shows the first Markdown block under **Last verified** and **Next step**. Link the check you ran and the plan that names the next task. The full handoff opens in the reader, and saved changes follow the usual Docs refresh.

From the Docs reader’s **Repositories** menu, choose **Review Project Handoff…**. You can edit the current text or paste a proposal from an agent, compare it with the current handoff, and choose **Approve & Save** to write the Markdown to the checkout. Share the change through the repository’s usual Git review.

A test runner can send its executed checks to `ds-next learn-handoff` on this Mac. A pending run adds **Review test handoff** to **Resume Project** automatically. Open it to compare the proposed Markdown with the current handoff, inspect the individual assertions, and choose **Approve & Save**. A failed check keeps the previous verification and adds a dated failure report. Closing the sheet leaves the draft available.

The local learning agent uses Codex to summarize the passing assertions. The test evidence supplies a draft even when Codex is unavailable. The test runner sends the results for the selected checks, so a focused run can document exactly what it exercised.

```markdown
---
deployment_page: docs/infra/development.md
deployment_label: Tablet deployment
---
# Project handoff

## Last verified

The monthly report matched the reviewed totals. [Verification](checks.md#monthly-report)

## Next step

Check a month with missing entries. [Test plan](PLAN.md)
```

The optional deployment fields select one repository-relative environment page and give it a recognizable label. Its production check supplies the live commit and check time. With no page selected, the overview lists the documented environments. The local checkout revision is shown separately.
