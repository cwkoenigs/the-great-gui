import contextlib
import hashlib
import io
import json
import os
from datetime import datetime
from pathlib import Path
import subprocess
import tempfile
import unittest
from unittest.mock import patch

from refresh_vercel_infra import END, START, change_link, deployment_summary, package_version, update


class DeploymentRecordTests(unittest.TestCase):
    def setUp(self):
        cache = tempfile.TemporaryDirectory()
        self.addCleanup(cache.cleanup)
        self.cache = Path(cache.name)
        override = patch.dict(os.environ, GREAT_GUI_DOCS_CACHE=cache.name)
        override.start()
        self.addCleanup(override.stop)

    def test_commit_link_compares_alias_assignments_and_keeps_the_baseline_between_polls(self):
        host = "reports.example.org"
        base, head = "a" * 40, "b" * 40
        meta = {"githubCommitOrg": "demo", "githubCommitRepo": "reports"}
        def deployment(uid, sha, stamp, alias=host):
            return {"id": uid, "projectId": "prj_reports", "target": "production", "readyState": "READY",
                    "aliasAssignedAt": stamp, "alias": [alias], "gitSource": {"sha": sha, "type": "github"}, "meta": meta}
        prior = deployment("dpl_prior", base, 1000)
        other = deployment("dpl_other", "c" * 40, 2000, "different.example.org")
        live = deployment("dpl_live", head, 3000)
        def history(path, *_):
            if path.startswith("/v6/"):
                return {"deployments": [{"projectId": "prj_reports", "uid": d["id"], "isRollbackCandidate": True,
                                         "aliasAssigned": d["aliasAssignedAt"]} for d in (other, prior)]}
            return {d["id"]: d for d in (other, prior)}[path.rsplit("/", 1)[1]]
        def observe(data, previous):
            result = {"commit": data["gitSource"]["sha"], "checkedAt": "2026-11-29T00:00:00+00:00"}
            change_link(result, previous, data, host, None)
            return result
        with patch("refresh_vercel_infra.vercel_get", side_effect=history) as api:
            first = observe(live, {"commit": head})  # Existing receipt from before comparison support.
            self.assertEqual(first["changeUrl"], f"https://github.com/demo/reports/compare/{base}..{head}")
            api.reset_mock()
            self.assertEqual(observe(live, first), first)
            api.assert_not_called()
            rollback = observe(prior, first)
            self.assertEqual(rollback["changeUrl"], f"https://github.com/demo/reports/compare/{head}..{base}")
            redeploy = observe(dict(prior, id="dpl_rebuild"), rollback)
            self.assertEqual(redeploy["changeView"], "unchanged")
            self.assertEqual(redeploy["changeUrl"], f"https://github.com/demo/reports/commit/{base}")
        with patch("refresh_vercel_infra.vercel_get", side_effect=ValueError("unavailable")):
            single = observe(live, {})
            self.assertEqual(single["changeView"], "commit")
            self.assertEqual(single["changeUrl"], f"https://github.com/demo/reports/commit/{head}")
        with patch("refresh_vercel_infra.vercel_get", side_effect=history):
            self.assertEqual(observe(live, single)["changeUrl"], first["changeUrl"])

    def test_commit_links_respect_git_provider_and_reject_invalid_repository_metadata(self):
        base, head = "a" * 40, "b" * 40
        meta = {"gitlabProjectNamespace": "demo/team", "gitlabProjectName": "reports", "gitlabHost": "git.example.org"}
        live = {"id": "dpl_live", "gitSource": {"type": "gitlab", "sha": head}, "meta": meta}
        repo = "https://git.example.org/demo/team/reports"
        result = {"commit": head}
        change_link(result, {"commit": base, "repository": repo}, live, "reports.example.org", None)
        self.assertEqual(result["changeUrl"], f"{repo}/-/compare/{base}...{head}?straight=true")
        for field, value in [("gitlabProjectNamespace", "../team"), ("gitlabHost", "example.org@other.example.org")]:
            result = {"commit": head}
            change_link(result, {}, dict(live, meta={**meta, field: value}), "reports.example.org", None)
            self.assertNotIn("changeUrl", result)

    def test_deploy_summary_uses_exact_git_trees_in_both_directions(self):
        with tempfile.TemporaryDirectory() as tmp:
            repo = Path(tmp)
            folder = repo / "docs/infra"
            folder.mkdir(parents=True)
            def git(*args):
                return subprocess.check_output(["git", "-C", tmp, "-c", "core.hooksPath=/dev/null",
                                                "-c", "commit.gpgsign=false", "-c", "user.name=Demo",
                                                "-c", "user.email=demo@example.invalid", *args], text=True).strip()
            def snapshot(subject, filename):
                (repo / filename).write_text(subject)
                git("add", "--", filename)
                git("commit", "-qm", subject)
                return git("rev-parse", "HEAD")
            def summary(base, head, prior=None):
                return deployment_summary(folder, {"commit": head, "previousCommit": base}, prior or {}, {})
            git("init", "-q")
            first = snapshot("Start the report", "README.md")
            second = snapshot("Add monthly totals", "totals.py")
            third = snapshot("Export monthly reports", "export.py")
            (repo / "unrelated.txt").write_text("local only")
            forward = summary(first, third)
            self.assertEqual(forward, {"basis": "range", "detail": "2 commits · 2 files changed",
                                       "highlights": ["Export monthly reports", "Add monthly totals"]})
            prior = {"commit": third, "previousCommit": first, "summary": forward}
            with patch("refresh_vercel_infra.local_history", side_effect=AssertionError("unexpected Git read")):
                self.assertEqual(summary(first, third, prior), forward)
            rollback = summary(third, second, prior)
            self.assertEqual(rollback["detail"], "Rolled back 1 commit · 1 file changed")
            self.assertEqual(rollback["highlights"], ["Export monthly reports"])
            self.assertEqual(summary(third, third)["detail"], "No source files changed.")
            git("commit", "--allow-empty", "-qm", "Rebuild")
            self.assertEqual(summary(third, git("rev-parse", "HEAD"))["detail"], "No net file changes.")
            git("checkout", "-qb", "alternative", second)
            divergent = snapshot("Add a different view", "view.py")
            self.assertEqual(summary(third, divergent)["highlights"], ["export.py", "view.py"])

    def test_missing_git_range_reports_only_the_live_commit(self):
        receipt = {"commit": "a" * 40, "previousCommit": "b" * 40}
        prior = {"commit": "c" * 40, "previousCommit": "b" * 40,
                 "summary": {"basis": "range", "detail": "Old deployment", "highlights": []}}
        live = {"meta": {"githubCommitMessage": "Restore report export\n\nPrivate body"}}
        with patch("refresh_vercel_infra.local_history", return_value=None):
            summary = deployment_summary(self.cache, receipt, prior, live)
        self.assertEqual(summary, {"basis": "commit", "detail": "Live commit only", "highlights": ["Restore report export"]})

    def test_registration_creates_and_adopts_pages_after_verifying_the_deployment(self):
        with tempfile.TemporaryDirectory() as tmp:
            previous = Path.cwd()
            os.chdir(tmp)
            self.addCleanup(os.chdir, previous)
            page = Path("docs/infra/development.md")
            host = "reports.example.org"
            data = {"target": "production", "readyState": "READY", "alias": [host], "projectId": "prj_reports",
                    "meta": {"githubCommitOrg": "team", "githubCommitRepo": "reports", "githubCommitSha": "a" * 40}}
            def configure(**identity):
                with patch("refresh_vercel_infra.subprocess.run",
                           return_value=subprocess.CompletedProcess([], 0, json.dumps(data).encode())), \
                        patch("refresh_vercel_infra.package_version", return_value=None):
                    update(page, host, "team", True, setup=True, **identity)
            with self.assertRaisesRegex(ValueError, "different Vercel project"):
                configure(project_id="prj_other")
            self.assertFalse(page.parent.exists())
            with self.assertRaisesRegex(ValueError, "match the deployment"):
                configure(git_project="other/reports")
            configure(git_project="team/reports")
            # Setup binds the page to the hostname. The commit goes to the cache, never into the file.
            self.assertTrue(page.read_text().endswith(f"<!-- vercel-deployment: {host} -->\n{END}\n"))
            self.assertNotIn("a" * 40, page.read_text())
            key = hashlib.sha256(f"{page.resolve()}\0{host}".encode()).hexdigest()
            self.assertEqual(json.loads((self.cache / "infra-checks" / (key + ".json")).read_text())["commit"], "a" * 40)
            stamp = page.stat().st_mtime_ns
            configure(project_id="prj_reports")
            self.assertEqual(page.stat().st_mtime_ns, stamp)
            for original in ["# Runbook\n\nExisting notes\n", f"# Runbook\n\nExisting notes\n{START}\nold\n{END}"]:
                page.write_text(original)
                configure(project_id="prj_reports")
                self.assertTrue(page.read_text().startswith("# Runbook\n\nExisting notes\n"))
                self.assertEqual(page.read_text().count(f"<!-- vercel-deployment: {host} -->"), 1)
                # Setup also clears what an earlier version wrote between the markers.
                self.assertNotIn("old", page.read_text())
            before = page.read_bytes()
            data["alias"] = ["another.example.org"]
            with self.assertRaisesRegex(ValueError, "production domain"):
                configure(project_id="prj_reports")
            self.assertEqual(page.read_bytes(), before)
            page.parent.rename("inside")
            page.parent.symlink_to(Path("inside").resolve(), target_is_directory=True)
            with self.assertRaisesRegex(ValueError, "inside the checkout"):
                configure(project_id="prj_reports")

    def test_package_version_comes_from_the_deployed_commit(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            subprocess.run(["git", "init", "-q", tmp], check=True)
            package = root / "package.json"
            package.write_text('{"version":"1.2.0"}')
            subprocess.run(["git", "add", "package.json"], cwd=root, check=True)
            subprocess.run(["git", "-c", "core.hooksPath=/dev/null", "-c", "commit.gpgsign=false",
                            "-c", "user.name=Demo", "-c", "user.email=demo@example.invalid",
                            "commit", "-qm", "Test release"], cwd=root, check=True)
            sha = subprocess.check_output(["git", "rev-parse", "HEAD"], cwd=root, text=True).strip()
            package.write_text('{"version":"2.0.0"}')
            self.assertEqual(package_version(root, sha), "1.2.0")
            self.assertIsNone(package_version(root, "HEAD"))

    def test_updates_only_release_rows_and_keeps_provider_fields_literal(self):
        with tempfile.TemporaryDirectory() as tmp:
            page = Path(tmp) / "development.md"
            page.write_text(f"# Development\n\n{START}\nold\n{END}\n\n## Identity\n")
            data = {"readyState": "READY", "id": "deployment-one", "ready": 1000,
                    "gitSource": {"ref": "stable", "sha": "123abcd"},
                    "creator": {"username": "publisher"},
                    "meta": {"githubCommitMessage": "Change | [link](target) <b>\nmore lines",
                             "extra": "excluded-field"}}
            with patch("refresh_vercel_infra.subprocess.run",
                       return_value=subprocess.CompletedProcess([], 0, json.dumps(data).encode())) as api:
                update(page, "reports.example.org", "team")
                self.assertEqual(api.call_args.args[0],
                                 ["vercel", "api", "/v13/deployments/reports.example.org", "--method", "GET",
                                  "--raw", "--scope", "team"])
                content = page.read_text()
                self.assertTrue(content.startswith(f"# Development\n\n{START}\n"))
                self.assertTrue(content.endswith(f"\n{END}\n\n## Identity\n"))
                self.assertIn(r"Change \| \[link\](target) &lt;b&gt;", content)
                self.assertIn("| Deployment created by | publisher |", content)
                self.assertNotIn("excluded-field", content)
                self.assertNotIn("more lines", content)
                stamp = page.stat().st_mtime_ns
                update(page, "reports.example.org", "team")
                self.assertEqual(stamp, page.stat().st_mtime_ns)

    def test_failed_lookup_keeps_previous_snapshot(self):
        with tempfile.TemporaryDirectory() as tmp:
            page = Path(tmp) / "production.md"
            original = f"{START}\nlast release\n{END}"
            page.write_text(original)
            with patch("refresh_vercel_infra.subprocess.run", return_value=subprocess.CompletedProcess([], 1)):
                with self.assertRaises(ValueError):
                    update(page, "reports.example.org", None)
            self.assertEqual(page.read_text(), original)

    def test_scheduled_record_tracks_live_production_including_rollback(self):
        host = "reports.example.org"
        marker = f"<!-- vercel-deployment: {host} -->"
        with tempfile.TemporaryDirectory() as tmp:
            page = Path(tmp) / "production.md"
            page.write_text(f"# Reports\n{marker}\n{END}\n\nLocal notes\n")
            def sync(sha, state="READY", target="production"):
                data = {"readyState": state, "target": target, "meta": {"githubCommitSha": sha}}
                with patch("refresh_vercel_infra.subprocess.run",
                           return_value=subprocess.CompletedProcess([], 0, json.dumps(data).encode())), \
                        patch("refresh_vercel_infra.package_version", return_value=None), \
                        contextlib.redirect_stderr(io.StringIO()) as said:
                    update(page, host, "team", production=True)
                return said.getvalue()

            # A scheduled check leaves the checkout exactly as it found it, whatever is deployed.
            committed = page.read_bytes()
            first_stamp = page.stat().st_mtime_ns
            key = hashlib.sha256(f"{page.resolve()}\0{host}".encode()).hexdigest()
            receipt = self.cache / "infra-checks" / (key + ".json")
            for sha in ["a" * 40, "b" * 40, "a" * 40]:
                self.assertEqual(sync(sha), "")
                self.assertEqual(json.loads(receipt.read_text())["commit"], sha)
                self.assertEqual(page.read_bytes(), committed)
                self.assertEqual(page.stat().st_mtime_ns, first_stamp)
            verified = json.loads(receipt.read_text())
            self.assertEqual(verified["commit"], "a" * 40)
            self.assertIsNotNone(datetime.fromisoformat(verified["checkedAt"]).tzinfo)
            # Stand in for the previous interval without sleeping on the test clock.
            verified["checkedAt"] = "2020-01-01T00:00:00+00:00"
            receipt.write_text(json.dumps(verified))
            saved = page.read_bytes()
            stamp = page.stat().st_mtime_ns
            for sha, state, target in [("c" * 40, "BUILDING", "production"), ("c" * 40, "READY", "preview"),
                                       ("unknown", "READY", "production")]:
                with self.assertRaises(ValueError):
                    sync(sha, state, target)
                self.assertEqual(json.loads(receipt.read_text()), verified)
            sync("a" * 40)
            latest = json.loads(receipt.read_text())
            self.assertGreater(datetime.fromisoformat(latest["checkedAt"]), datetime.fromisoformat(verified["checkedAt"]))
            self.assertEqual(latest["commit"], verified["commit"])
            self.assertEqual(page.read_bytes(), saved)
            self.assertEqual(page.stat().st_mtime_ns, stamp)
            with patch("refresh_vercel_infra.subprocess.run") as cli, self.assertRaises(ValueError):
                update(page, "other.example.org", "team", production=True)
            cli.assert_not_called()

    def test_scheduled_check_leaves_a_table_from_an_earlier_version_and_says_so(self):
        host = "reports.example.org"
        with tempfile.TemporaryDirectory() as tmp:
            page = Path(tmp) / "production.md"
            earlier = f"# Reports\n<!-- vercel-deployment: {host} -->\n\n| Commit | {'a' * 40} |\n\n{END}\n"
            page.write_text(earlier)
            data = {"readyState": "READY", "target": "production", "meta": {"githubCommitSha": "b" * 40}}
            with patch("refresh_vercel_infra.subprocess.run",
                       return_value=subprocess.CompletedProcess([], 0, json.dumps(data).encode())), \
                    contextlib.redirect_stderr(io.StringIO()) as said:
                update(page, host, "team", production=True)
            self.assertEqual(page.read_text(), earlier)
            self.assertIn("delete those lines", said.getvalue())
            key = hashlib.sha256(f"{page.resolve()}\0{host}".encode()).hexdigest()
            self.assertEqual(json.loads((self.cache / "infra-checks" / (key + ".json")).read_text())["commit"], "b" * 40)


if __name__ == "__main__":
    unittest.main()
