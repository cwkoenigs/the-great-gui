"""Run the Settings action against local Git remotes and disposable package managers."""
import json
import os
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[1]
HELPER = ROOT / "Sources/GreatGUI/Resources/checkout_source.py"


class DependencyUpdateTests(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory(prefix="great gui ")
        self.addCleanup(temp.cleanup)
        self.root = Path(temp.name).resolve()
        self.bin = self.root / "bin"
        self.bin.mkdir()
        self.store = self.root / "app data"
        self.env = dict(PATH=str(self.bin) + ":" + os.environ["PATH"], HOME=str(self.root),
                        GIT_CONFIG_NOSYSTEM="1", GIT_CONFIG_GLOBAL=str(self.root / "gitconfig"),
                        GIT_AUTHOR_NAME="Test", GIT_AUTHOR_EMAIL="test@example.invalid",
                        GIT_COMMITTER_NAME="Test", GIT_COMMITTER_EMAIL="test@example.invalid",
                        GREAT_GUI_INTERNAL_APPS=str(self.store), GIT_TERMINAL_PROMPT="0")
        self.app = self.root / "gui"
        scripts = self.app / "scripts"
        scripts.mkdir(parents=True)
        resources = self.app / "Sources/GreatGUI/Resources"
        resources.mkdir(parents=True)
        shutil.copy2(HELPER, resources)
        for name in ("update_dependencies.py", "update_checkout.py"):
            shutil.copy2(ROOT / "scripts" / name, scripts)
        (self.app / "Makefile").write_text("update-dependencies:\n\tpython3 scripts/update_dependencies.py\napp:\n\t@touch built\n")
        self.tools = {}
        for name in ("ds-next", "ds-code"):
            remote = self.root / "remotes" / name
            remote.mkdir(parents=True)
            self.git(remote, "init", "-qb", "main")
            if name == "ds-code":
                (remote / "package.json").write_text('{"name":"ds-code"}')
                (remote / "package-lock.json").write_text("{}")
            else:
                (remote / "pyproject.toml").touch()
                (remote / "uv.lock").touch()
                renderer = remote / "src/ds_next/docs_site"
                renderer.mkdir(parents=True)
                (renderer / "package.json").write_text('{"dependencies":{"@docusaurus/core":"1"}}')
                (renderer / "package-lock.json").write_text("{}")
            self.git(remote, "add", ".")
            self.git(remote, "commit", "-qm", "base")
            clone = self.root / name
            self.git(self.root, "clone", "-q", str(remote), str(clone))
            self.tools[name] = clone
            entry = clone / (".venv/bin/ds-next" if name == "ds-next" else "dist/cli.js")
            entry.parent.mkdir(parents=True)
            self.script(entry, "exit 0")
            (self.bin / name).symlink_to(entry)
            (remote / "new.md").write_text("incoming")
            self.git(remote, "add", "new.md")
            self.git(remote, "commit", "-qm", "incoming")
        self.url = "https://example.invalid/tools/ds-code.git"
        self.git(self.root, "config", "--global", "url." + (self.root / "remotes/ds-code").as_uri() + ".insteadOf", self.url)
        self.script(self.bin / "uv", '[ "$1" = sync ] || exit 9\nmkdir -p .venv/bin\nprintf "#!/bin/sh\\nexit 0\\n" > .venv/bin/ds-next\nchmod +x .venv/bin/ds-next')
        self.script(self.bin / "npm", '''
case "$1:$2" in
  ci:*) test -f package-lock.json ;;
  run:build)
    if [ "${3:-}" = "--" ]; then
      [ -z "${FAIL_RENDERER:-}" ] || exit 7
      touch "$5/index.html"
    else
      mkdir -p dist
      printf '#!/bin/sh\\nexit 0\\n' > dist/cli.js
      chmod +x dist/cli.js
    fi ;;
  *) exit 8 ;;
esac''')
        self.script(self.bin / "swift", '[ "$*" = "package update" ] && touch Package.resolved')

    @staticmethod
    def script(path, body):
        path.write_text("#!/bin/sh\nset -eu\n" + body + "\n")
        path.chmod(0o755)

    def git(self, cwd, *args):
        return subprocess.check_output(["git", *args], cwd=cwd, env=self.env, text=True).strip()

    def update(self, **extra):
        return subprocess.run(["make", "update-dependencies"], cwd=self.app, env=dict(self.env, **extra),
                              capture_output=True, text=True)

    def test_active_tools_and_unpublished_branch(self):
        root = self.tools["ds-next"]
        self.git(root, "pull", "--ff-only")
        self.git(root, "switch", "-qc", "development")
        (root / "new.md").write_text("in progress")
        result = self.update()
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        self.assertIn("no upstream", result.stdout)
        self.assertEqual((root / "new.md").read_text(), "in progress")
        self.assertEqual((self.tools["ds-code"] / "new.md").read_text(), "incoming")
        self.assertTrue((self.app / "built").exists())
        self.assertTrue((self.app / "Package.resolved").exists())

    def test_url_and_folder_publish_together_and_retry(self):
        renderer = self.tools["ds-next"] / "src/ds_next/docs_site"
        sources = {"ds-next": str(self.tools["ds-next"]), "ds-code": self.url, "renderer": str(renderer)}
        result = self.update(GREAT_GUI_DEPENDENCY_SOURCES=json.dumps(sources))
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        active = self.store / "active.json"
        before = active.read_bytes()
        state = json.loads(before)
        self.assertEqual(state["sources"], sources)
        self.assertEqual(state["renderer"], str(renderer))
        bins = Path(state["bin"])
        self.assertEqual((bins / "ds-next").resolve(), self.tools["ds-next"] / ".venv/bin/ds-next")
        self.assertIn("Dependencies", (bins / "ds-code").resolve().parts)
        (self.app / "built").unlink()
        (self.app / "Package.resolved").unlink()
        result = self.update(FAIL_RENDERER="yes")
        self.assertNotEqual(result.returncode, 0)
        self.assertEqual(before, active.read_bytes())
        self.assertFalse((self.app / "built").exists())
        self.assertFalse((self.app / "Package.resolved").exists())
        self.assertEqual(self.update().returncode, 0)

    def test_failed_signing_preserves_previous_bundle(self):
        shutil.copy2(ROOT / "scripts/bundle.sh", self.app / "scripts")
        shutil.copytree(ROOT / "assets", self.app / "assets")
        sources = self.app / "Sources/GreatGUI"
        shutil.copy2(ROOT / "Sources/GreatGUI/Version.swift", sources)
        shutil.copy2(ROOT / "Package.swift", self.app)
        binary = self.app / ".build/release/GreatGUI"
        binary.parent.mkdir(parents=True)
        shutil.copyfile("/bin/echo", binary)
        binary.chmod(0o755)
        self.script(self.bin / "swift", "exit 0")
        bundle = self.app / "build/the-great-gui.app"
        def build():
            return subprocess.run(["sh", "scripts/bundle.sh"], cwd=self.app, env=dict(self.env, SIGN_IDENTITY="-"),
                                  capture_output=True, text=True)
        first = build()
        self.assertEqual(first.returncode, 0, first.stderr)
        old = bundle / "previous-build"
        old.touch()
        self.script(self.bin / "codesign", "exit 1")
        self.assertNotEqual(build().returncode, 0)
        self.assertTrue(old.is_file())
        (self.bin / "codesign").unlink()
        second = build()
        self.assertEqual(second.returncode, 0, second.stderr)
        self.assertFalse(old.exists())
        self.assertTrue((bundle / "Contents/MacOS/the-great-gui").is_file())

    def test_project_clone_is_reused_and_failed_inputs_leave_no_checkout(self):
        def resolve(source):
            return subprocess.run([sys.executable, "-I", HELPER], input=source, env=self.env, capture_output=True, text=True)
        project = resolve(self.url)
        self.assertEqual(project.returncode, 0, project.stderr)
        path = Path(project.stdout.strip())
        self.assertEqual(path.name, "ds-code")
        (path / "notes").write_text("my edits")
        self.assertEqual(resolve(self.url).stdout, project.stdout)
        self.assertTrue((path / "notes").is_file())
        self.assertEqual(resolve(str(path)).stdout.strip(), str(path))
        self.assertEqual(resolve(path.as_uri()).stdout.strip(), str(path))
        result = resolve("https://user:example-password@example.invalid/project.git")
        self.assertNotEqual(result.returncode, 0)
        self.assertNotIn("example-password", result.stderr)
        self.assertNotEqual(resolve("missing relative path").returncode, 0)


if __name__ == "__main__":
    unittest.main()
