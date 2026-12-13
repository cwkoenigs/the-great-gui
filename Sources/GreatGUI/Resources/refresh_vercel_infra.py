#!/usr/bin/env python3
"""Record the deployment behind a Vercel alias for a repo's Infra Details.

A production check saves what it verified in Great GUI's cache on this Mac. It never edits the
page: a file in the checkout cannot hold the commit that is live, because saving it there is a
new commit. Setup writes the page once, to bind it to the hostname. Without --production the
command is the manual snapshot: it writes a table between plain markers when a person runs it.
"""
import argparse
from datetime import datetime, timezone
import fcntl
import hashlib
from html import escape
import json
import os
from pathlib import Path
import re
import subprocess
import sys
import tempfile
from urllib.parse import urlencode

START = "<!-- vercel-deployment -->"
END = "<!-- /vercel-deployment -->"
COMMIT = re.compile(r"(?:[0-9a-f]{40}|[0-9a-f]{64})")


def cell(value):
    # Keep Git subjects and provider values in a single literal Markdown table cell.
    value = escape(" ".join(str(value).split()), quote=False)
    return re.sub(r"([\\|`*_\[\]~])", r"\\\1", value)


def package_version(folder, sha):
    if not isinstance(sha, str) or not COMMIT.fullmatch(sha):
        return None
    result = subprocess.run(["git", "-C", str(folder), "show", f"{sha}:package.json"],
                            capture_output=True, timeout=10, check=False)
    if result.returncode:
        return None
    try:
        package = json.loads(result.stdout)
    except ValueError:
        return None
    version = package.get("version") if isinstance(package, dict) else None
    return version if isinstance(version, str) else None


def git_commit(data):
    git = data.get("gitSource") or {}
    meta = data.get("meta") or {}
    return git.get("sha") or next((meta[p + "CommitSha"] for p in ("github", "gitlab", "bitbucket")
                                   if meta.get(p + "CommitSha")), None)


def commit_subject(data):
    meta = data.get("meta") or {}
    for provider in ("github", "gitlab", "bitbucket"):
        message = meta.get(provider + "CommitMessage")
        if isinstance(message, str) and message.strip():
            return message.strip().splitlines()[0]
    return ""


def short_line(text):
    line = " ".join(text.split())
    return line if len(line) <= 120 else line[:119].rstrip() + "…"


def local_history(folder, *args):
    # Production checks only inspect local Git objects, including in a partial clone.
    env = dict(os.environ, GIT_NO_LAZY_FETCH="1", GIT_TERMINAL_PROMPT="0", LC_ALL="C")
    try:
        result = subprocess.run(["git", "--no-replace-objects", "-C", str(folder), *args],
                                env=env, capture_output=True, timeout=8, check=False)
    except (OSError, subprocess.TimeoutExpired):
        return None
    return result.stdout.decode("utf-8", errors="replace") if result.returncode == 0 else None


def range_summary(folder, base, head):
    if base == head:
        return {"basis": "range", "detail": "No source files changed.", "highlights": []}
    names = local_history(folder, "diff", "--name-only", "-z", "--no-ext-diff", "--no-textconv", "--no-relative",
                          "--ignore-submodules=none", "--find-renames", base, head, "--")
    if names is None:
        return None
    files = names.rstrip("\0").split("\0") if names else []
    if not files:
        return {"basis": "range", "detail": "No net file changes.", "highlights": []}
    file_count = f"{len(files)} file{'s' if len(files) != 1 else ''} changed"
    # File names describe the exact tree diff even for diverged or shallow histories.
    summary = {"basis": "range", "detail": file_count, "highlights": [short_line(f) for f in files[:2]]}
    if (local_history(folder, "rev-parse", "--is-shallow-repository") or "").strip() != "false":
        return summary
    counts = local_history(folder, "rev-list", "--left-right", "--count", f"{base}...{head}", "--")
    if not counts or not re.fullmatch(r"\d+\s+\d+", counts.strip()):
        return summary
    removed, added = map(int, counts.split())
    if removed and added:
        return summary
    total = removed or added
    commits = f"{total} commit{'s' if total != 1 else ''}"
    summary["detail"] = ("Rolled back " if removed else "") + commits + " · " + file_count
    revisions = f"{head}..{base}" if removed else f"{base}..{head}"
    titles = local_history(folder, "log", "--no-show-signature", "--no-notes", "--no-decorate", "--no-color",
                           "--no-merges", "-4", "--format=%s", revisions, "--")
    if titles:
        subjects = list(dict.fromkeys(short_line(t) for t in titles.splitlines() if t.strip()))
        if subjects:
            summary["highlights"] = subjects[:2]
    return summary


def deployment_summary(folder, receipt, prior, live):
    head, base = receipt["commit"], receipt.get("previousCommit")
    if isinstance(base, str) and COMMIT.fullmatch(base):
        saved = prior.get("summary")
        if (isinstance(saved, dict) and saved.get("basis") == "range" and prior.get("commit") == head
                and prior.get("previousCommit") == base and prior.get("repository") == receipt.get("repository")):
            return saved
        summary = range_summary(folder, base, head)
        if summary:
            return summary
    subject = commit_subject(live)
    if not subject:
        subject = local_history(folder, "show", "-s", "--no-show-signature", "--no-notes", "--format=%s", head, "--")
    return {"basis": "commit", "detail": "Live commit only" if subject else "Source summary unavailable",
            "highlights": [short_line(subject)] if subject else []}


def git_repository(data):
    meta = data.get("meta") or {}
    provider = (data.get("gitSource") or {}).get("type")
    fields = {"github": ("github.com", "githubCommitOrg", "githubCommitRepo"),
              "gitlab": ("gitlab.com", "gitlabProjectNamespace", "gitlabProjectName"),
              "bitbucket": ("bitbucket.org", "bitbucketRepoOwner", "bitbucketRepoSlug")}
    if not provider:
        provider = next((p for p in fields if meta.get(p + "CommitSha") == git_commit(data)
                         and meta.get(fields[p][1]) and meta.get(fields[p][2])), None)
    if not isinstance(provider, str) or provider not in fields:
        return None
    domain, owner, name = fields[provider]
    host = meta.get(provider + "Host") or domain
    owner, name = meta.get(owner), meta.get(name)
    if not all(isinstance(v, str) for v in (host, owner, name)):
        return None
    if not re.fullmatch(r"(?i)(?:[a-z0-9](?:[a-z0-9-]*[a-z0-9])?\.)+[a-z][a-z0-9-]*", host):
        return None
    if not all(re.fullmatch(r"[\w.-]+", part) and part not in (".", "..") for part in [*owner.split("/"), name]):
        return None
    return provider, f"https://{host.lower()}/{owner}/{name}"


def vercel_get(path, scope, cwd):
    args = ["vercel", "api", path, "--method", "GET", "--raw"]
    if scope:
        args.extend(["--scope", scope])
    result = subprocess.run(args, cwd=cwd, capture_output=True, timeout=30, check=False)
    if result.returncode:
        raise ValueError("Could not read the deployment. Check your Vercel CLI sign-in, alias and scope.")
    return json.loads(result.stdout)


def prior_alias_commit(live, host, scope, observed_at):
    """Look for a later alias assignment than our last observation (or bootstrap a new receipt)."""
    assigned = live.get("aliasAssignedAt")
    project = live.get("projectId")
    if not project or type(assigned) is not int or assigned <= observed_at or host not in (live.get("alias") or []):
        return None
    query = urlencode({"projectId": project, "target": "production", "state": "READY", "limit": 20})
    cwd = tempfile.gettempdir()
    rows = vercel_get("/v6/deployments?" + query, scope, cwd).get("deployments", [])
    candidates = [r for r in rows if r.get("projectId") == project and r.get("uid") != live.get("id")
                  and r.get("isRollbackCandidate") is True and type(r.get("aliasAssigned")) is int
                  and observed_at < r["aliasAssigned"] < assigned]
    for row in sorted(candidates, key=lambda r: r["aliasAssigned"], reverse=True)[:3]:
        if not re.fullmatch(r"dpl_[A-Za-z0-9]+", row.get("uid") or ""):
            continue
        previous = vercel_get("/v13/deployments/" + row["uid"], scope, cwd)
        sha = git_commit(previous)
        if (previous.get("id") == row["uid"] and previous.get("projectId") == project
                and previous.get("readyState") == "READY" and previous.get("target") == "production"
                and previous.get("aliasAssignedAt") == row["aliasAssigned"] and host in (previous.get("alias") or [])
                and git_repository(previous) == git_repository(live) and isinstance(sha, str) and COMMIT.fullmatch(sha)):
            return sha
    return None


def change_link(receipt, prior, live, host, scope):
    source = git_repository(live)
    if not source:
        return
    provider, repo = source
    head = receipt["commit"]
    deployment = live.get("id")
    assignment = live.get("aliasAssignedAt")
    receipt.update(repository=repo, deploymentId=deployment, assignedAt=assignment)
    base, observed_at = None, 0
    same_repo = prior.get("repository") == repo
    same_deploy = (deployment and prior.get("deploymentId") == deployment and prior.get("commit") == head
                   and prior.get("assignedAt") == assignment)
    if same_repo and same_deploy and not prior.get("retryHistory"):
        base = prior.get("previousCommit")
    else:
        old = prior.get("commit")
        if (same_repo and isinstance(old, str) and COMMIT.fullmatch(old)
                and (old != head or (prior.get("deploymentId") and prior["deploymentId"] != deployment))):
            base = old
            try:
                observed_at = int(datetime.fromisoformat(prior["checkedAt"]).timestamp() * 1000)
            except (KeyError, ValueError, TypeError, OverflowError):
                pass
        try:
            base = prior_alias_commit(live, host, scope, observed_at) or base
        except (OSError, ValueError, subprocess.TimeoutExpired):
            if not base:
                receipt["retryHistory"] = True
    if isinstance(base, str) and COMMIT.fullmatch(base):
        receipt["previousCommit"] = base
    if base and base != head and "previousCommit" in receipt and provider in ("github", "gitlab"):
        compare = (f"/compare/{base}..{head}" if provider == "github"
                   else f"/-/compare/{base}...{head}?straight=true")
        receipt.update(changeView="compare", changeUrl=repo + compare)
    else:
        path = {"github": "/commit/", "gitlab": "/-/commit/", "bitbucket": "/commits/"}[provider]
        receipt.update(changeView="unchanged" if base == head else "commit", changeUrl=repo + path + head)


def check_deployment(data, production=False):
    if data.get("readyState") != "READY":
        raise ValueError("The alias must resolve to a ready deployment.")
    sha = git_commit(data)
    if production and (data.get("target") != "production" or not isinstance(sha, str) or not COMMIT.fullmatch(sha)):
        raise ValueError("Vercel must confirm a production deployment with a full Git commit.")


def deployment_table(data, folder):
    check_deployment(data)
    git = data.get("gitSource") or {}
    sha = git_commit(data)
    ready = data.get("ready")
    rows = [
        ("Vercel project", data.get("name")), ("Vercel target", data.get("target")),
        ("Deployment ID", data.get("id")), ("Branch", git.get("ref")), ("Commit", sha),
        ("Repository package version", package_version(folder, sha)),
        ("Commit message", commit_subject(data)),
        ("Deployment ready at", datetime.fromtimestamp(ready / 1000, timezone.utc).strftime("%Y-%m-%d %H:%M:%S UTC") if ready else None),
        ("Deployment created by", (data.get("creator") or {}).get("username")),
    ]
    return "\n".join(["| Field | Value |", "| --- | --- |",
                      *(f"| {key} | {cell(value)} |" for key, value in rows if value)])


def update(page, host, scope, production=False, *, setup=False, project_id=None, git_project=None):
    if not production:
        refresh_page(page, host, scope, production, setup, project_id, git_project)
        return
    cache = os.environ.get("GREAT_GUI_DOCS_CACHE") or "~/Library/Caches/com.cwkoenigs.the-great-gui/Docs"
    checks = Path(cache).expanduser() / "infra-checks"
    checks.mkdir(mode=0o700, parents=True, exist_ok=True)
    # Shared with the Docs renderer. A different checkout or alias has its own observation.
    key = hashlib.sha256(f"{page.resolve()}\0{host.lower()}".encode()).hexdigest()
    with (checks / (key + ".lock")).open("a") as lock:
        fcntl.flock(lock, fcntl.LOCK_EX)
        live = refresh_page(page, host, scope, production, setup, project_id, git_project)
        receipt = {"commit": git_commit(live), "checkedAt": datetime.now(timezone.utc).isoformat(timespec="milliseconds")}
        destination = checks / (key + ".json")
        try:
            prior = json.loads(destination.read_bytes())
        except (FileNotFoundError, ValueError):
            prior = {}
        if not isinstance(prior, dict):
            prior = {}
        change_link(receipt, prior, live, host, scope)
        receipt["summary"] = deployment_summary(page.parent, receipt, prior, live)
        with tempfile.NamedTemporaryFile(mode="w", dir=checks, delete=False) as handle:
            tmp = Path(handle.name)
            try:
                json.dump(receipt, handle)
                handle.flush()
                os.replace(tmp, destination)
            finally:
                tmp.unlink(missing_ok=True)


def refresh_page(page, host, scope, production, setup, project_id, git_project):
    if not re.fullmatch(r"[a-zA-Z0-9.-]+", host) or "." not in host or host.startswith((".", "-")):
        raise ValueError("Supply the deployment alias as a hostname.")
    if setup or project_id or git_project:
        if (page.parent != Path("docs/infra") or page.name.startswith(".") or page.name.lower() == "readme.md"
                or page.absolute() != page.resolve()):
            raise ValueError("Choose a Markdown page directly inside the checkout’s docs/infra folder.")
        if not production or not (project_id or git_project):
            raise ValueError("Setup requires the production alias and its Vercel project or Git repository.")
    if page.is_symlink() or page.suffix.lower() != ".md" or (not page.is_file() and (not setup or page.exists())):
        raise ValueError("Choose an existing Markdown file.")
    original = page.read_text(encoding="utf-8") if page.exists() else None
    body = original if original is not None else f"# Infra Details for {cell(page.stem)}\n\nDeployment at [`{host}`](https://{host}).\n"
    bound = f"<!-- vercel-deployment: {host} -->"
    if setup and "<!-- vercel-deployment" not in body and END not in body:
        note = (f"Great GUI shows the commit behind `{host}` on this repository’s overview in Docs. "
                "The record stays on the Mac that checks it, not in this file.")
        body = body.rstrip("\n") + f"\n\n## Live deployment\n\n{note}\n\n{bound}\n{END}\n"
    elif setup and body.count(START) == 1:
        body = body.replace(START, bound)
    start = bound if production or bound in body else START
    if (body.count("<!-- vercel-deployment") != 1 or body.count(start) != 1 or body.count(END) != 1
            or body.index(END) < body.index(start)):
        raise ValueError(f"The page needs one ordered pair of {start} and {END} markers.")
    cwd = tempfile.gettempdir() if project_id or git_project else page.parent
    data = vercel_get("/v13/deployments/" + host, scope, cwd)
    if project_id or git_project:
        if host not in (data.get("alias") or []):
            raise ValueError("Enter a production domain assigned to this deployment.")
        if project_id and data.get("projectId") != project_id:
            raise ValueError("That hostname belongs to a different Vercel project.")
        if not project_id:
            meta = data.get("meta") or {}
            projects = [str(meta.get(owner, "")) + "/" + str(meta.get(repo, "")) for owner, repo in (
                ("githubCommitOrg", "githubCommitRepo"), ("gitlabProjectNamespace", "gitlabProjectName"),
                ("bitbucketRepoOwner", "bitbucketRepoSlug"))]
            if git_project.casefold() not in [p.casefold() for p in projects]:
                raise ValueError("Vercel could not match the deployment to this Git repository. Check the hostname or link the checkout with vercel link.")
    before = body.partition(start)[0]
    after = body.partition(END)[2]
    if production:
        check_deployment(data, production=True)
        # The markers bind the page to the hostname and hold nothing: the record is in the cache.
        updated = before + start + "\n" + END + after
    else:
        table = deployment_table(data, page.parent if page.parent.is_dir() else Path.cwd())
        updated = before + start + "\n\n" + table + "\n\n" + END + after
    if original == updated:
        return data
    if production and not setup:
        # A scheduled check never edits the checkout, so the page cannot be left changed after a deploy.
        print(f"{page} has lines between its deployment markers. A production check no longer updates "
              "the page: delete those lines. The live commit is on the repository overview.", file=sys.stderr)
        return data
    page.parent.mkdir(parents=True, exist_ok=True)
    with tempfile.NamedTemporaryFile(dir=page.parent, delete=False) as handle:
        tmp = Path(handle.name)
    try:
        tmp.write_text(updated, encoding="utf-8")
        if original is None:
            os.link(tmp, page)
        else:
            tmp.chmod(page.stat().st_mode & 0o777)
            if page.read_text(encoding="utf-8") != original:
                raise ValueError("The page changed during the update. Run the command again.")
            os.replace(tmp, page)
    finally:
        tmp.unlink(missing_ok=True)
    return data


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("page", type=Path)
    parser.add_argument("host")
    parser.add_argument("--scope")
    parser.add_argument("--setup", action="store_true", help="Create the page or add the deployment section, and clear a table an earlier version left.")
    identity = parser.add_mutually_exclusive_group()
    identity.add_argument("--project-id")
    identity.add_argument("--git-project")
    parser.add_argument("--production", action="store_true",
                        help="Require a matching hostname marker, a ready production deployment and a full Git SHA. "
                             "The record is saved on this Mac; the page is left as it is.")
    args = parser.parse_args()
    try:
        update(args.page, args.host, args.scope, args.production, setup=args.setup,
               project_id=args.project_id, git_project=args.git_project)
    except (ValueError, OSError, subprocess.TimeoutExpired) as exc:
        parser.exit(1, f"{exc}\n")
