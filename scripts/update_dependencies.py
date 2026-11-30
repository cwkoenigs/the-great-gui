"""Update the checkouts behind Great GUI's active tools, then rebuild its app."""
import fcntl
import hashlib
import json
import os
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile
import time


ROOT = Path(__file__).resolve().parents[1]
sys.dont_write_bytecode = True
sys.path.insert(0, str(ROOT / "Sources/GreatGUI/Resources"))
from checkout_source import resolve, storage


def step(message):
    print(f"› {message}", flush=True)


def output(cwd, *args):
    return subprocess.check_output(args, cwd=cwd, text=True).strip()


def run(cwd, *args, **kwargs):
    try:
        subprocess.run(args, cwd=cwd, check=True, **kwargs)
    except subprocess.CalledProcessError as error:
        raise SystemExit(f"Stopped in {cwd}: {' '.join(map(str, args))} (exit {error.returncode}).") from error


def checkout(tool, entry):
    binary = shutil.which(tool)
    if not binary:
        raise SystemExit(f"{tool} is missing from PATH. Install its linked checkout and retry.")
    executable = Path(binary).resolve()
    if executable.parts[-len(entry.parts):] != entry.parts:
        raise SystemExit(f"Set the {tool} source in Settings to its folder or Git URL.")
    root = executable.parents[len(entry.parts) - 1]
    if (not (root / ".git").exists()
            or Path(output(root, "git", "rev-parse", "--show-toplevel")) != root):
        raise SystemExit(f"{tool} at {binary} must point to {entry} in its Git checkout.")
    return root


def sync_repo(root):
    branch = output(root, "git", "branch", "--show-current")
    if not branch:
        raise SystemExit(f"{root} has a detached HEAD. Select the branch to update and retry.")
    step(f"Update {root} ({branch})")
    tracked = subprocess.run(["git", "config", "--get", f"branch.{branch}.merge"], cwd=root,
                             stdout=subprocess.DEVNULL)
    if tracked.returncode == 0:
        run(root, "git", "fetch")
        run(root, sys.executable, str(ROOT / "scripts/update_checkout.py"))
    else:
        # Development branches may deliberately be unpublished. Keep their edits and
        # reinstall them only when they already include the fetched default branch.
        remotes = output(root, "git", "remote").splitlines()
        if not remotes:
            print(f"  {branch} is local only. Building the files in this checkout.", flush=True)
            return
        if len(remotes) == 1:
            remote = remotes[0]
            run(root, "git", "fetch", remote)
            includes_default = subprocess.run(["git", "merge-base", "--is-ancestor",
                                               f"refs/remotes/{remote}/HEAD", "HEAD"], cwd=root)
            if includes_default.returncode == 0:
                print(f"  {branch} has no upstream and includes the remote default. Using the local checkout.", flush=True)
                return
        raise SystemExit(f"{branch} in {root} has no upstream. Set its tracking branch or integrate the remote default and retry.")


def install_ds_next(ds_next):
    step("Install ds-next from its lockfile")
    python = ds_next / ".venv/bin/python"
    # Team installs can source canon-lib locally. Preserve that choice when
    # syncing ds-next so uv does not replace it with the lockfile's Git source.
    metadata = output(ds_next, python, "-c", """
from importlib.metadata import distribution, PackageNotFoundError
try:
    print(distribution('canon-lib').read_text('direct_url.json') or '{}')
except PackageNotFoundError:
    print('{}')
""") if python.exists() else "{}"
    keep_canon = ["--no-install-package", "canon-lib"] if json.loads(metadata).get("url", "").startswith("file:") else []
    run(ds_next, "uv", "sync", "--locked", "--inexact", "--reinstall-package", "ds-next", *keep_canon,
        env=dict(os.environ, UV_PROJECT_ENVIRONMENT=str(ds_next / ".venv")))
    run(ds_next, str(ds_next / ".venv/bin/ds-next"), "--help", stdout=subprocess.DEVNULL)


def publish_selection(active, sources, ds_next, ds_code, renderer):
    # Publish one complete selection only after the signed build succeeds.
    # Only explicitly selected tools take precedence over the user's normal PATH.
    links = {key: path for key, path in (("ds-next", ds_next / ".venv/bin/ds-next"),
                                         ("ds-code", ds_code / "dist/cli.js")) if key in sources}
    bins = None
    if links:
        identity = json.dumps({k: str(v) for k, v in links.items()}, sort_keys=True)
        bins = storage() / "bin" / hashlib.sha256(identity.encode()).hexdigest()[:24]
        bins.mkdir(parents=True, exist_ok=True)
        for name, target in links.items():
            link = bins / name
            if not link.is_symlink():
                link.symlink_to(target)
            if link.resolve() != target.resolve():
                raise ValueError(f"The tool link at {link} points to another installation.")
    selection = dict(sources=sources, bin=str(bins) if bins else None,
                     renderer=str(renderer) if "renderer" in sources else None, updatedAt=time.time())
    with tempfile.NamedTemporaryFile(mode="w", dir=storage(), delete=False) as tmp:
        json.dump(selection, tmp)
    os.replace(tmp.name, active)


def update():
    for tool in ("git", "uv", "node", "npm", "swift", "make"):
        if not shutil.which(tool):
            raise SystemExit(f"{tool} is missing from PATH. Install it and retry.")
    active = storage() / "active.json"
    requested = os.environ.pop("GREAT_GUI_DEPENDENCY_SOURCES", None)
    sources = {}
    if requested is not None:
        sources = json.loads(requested)
    elif active.exists():
        sources = json.loads(active.read_text()).get("sources", {})
    if not isinstance(sources, dict) or sources.keys() - {"ds-next", "ds-code", "renderer"}:
        raise ValueError("Unknown dependency source. Check the sources in Settings.")
    if not all(isinstance(value, str) for value in sources.values()):
        raise ValueError("Each dependency source must be a folder path or Git URL.")
    sources = {key: value.strip() for key, value in sources.items() if value.strip()}
    clones = storage() / "Dependencies"
    step("Locate dependency checkouts")
    ds_next = (resolve(sources["ds-next"], clones) if "ds-next" in sources
               else checkout("ds-next", Path(".venv/bin/ds-next")))
    ds_code = (resolve(sources["ds-code"], clones) if "ds-code" in sources
               else checkout("ds-code", Path("dist/cli.js")))
    renderer_source = (resolve(sources["renderer"], clones) if "renderer" in sources else
                       Path(os.environ.get("DS_DOCS_SHELL") or ds_next).expanduser().resolve())
    if not (ds_next / "src/ds_next").is_dir() or not (ds_next / "pyproject.toml").is_file():
        raise ValueError("Choose the ds-next repository root.")
    if (not (ds_code / "package.json").is_file()
            or json.loads((ds_code / "package.json").read_text()).get("name") != "ds-code"):
        raise ValueError("Choose the ds-code repository root.")
    roots = []
    protected = Path(os.environ.get("GREAT_GUI_TEAM") or "~/.great-gui-team").expanduser().resolve()
    for folder in (ds_next, ds_code, renderer_source):
        root = Path(output(folder, "git", "rev-parse", "--show-toplevel")).resolve()
        if root == protected or protected in root.parents or root in protected.parents:
            raise ValueError("Choose a checkout outside the read-only team registry.")
        if folder in (ds_next, ds_code) and root != folder:
            raise ValueError(f"Choose the repository root for {folder}.")
        if root not in roots:
            roots.append(root)
    for root in roots:
        sync_repo(root)
    # A renderer URL may point at ds-next itself, or a standalone renderer project.
    bundled = renderer_source / "src/ds_next/docs_site"
    renderer = bundled if bundled.is_dir() else renderer_source
    if (not (renderer / "package.json").is_file()
            or "@docusaurus/core" not in json.loads((renderer / "package.json").read_text()).get("dependencies", {})):
        raise ValueError("Choose the Docusaurus renderer folder or its Git URL.")
    for file in (ds_next / "uv.lock", ds_code / "package-lock.json", renderer / "package-lock.json"):
        if not file.is_file():
            raise SystemExit(f"Missing dependency lockfile at {file}. Check the installation and retry.")

    install_ds_next(ds_next)
    step("Install and build ds-code")
    npm_ci = ("npm", "ci", "--ignore-scripts", "--no-audit", "--no-fund", "--engine-strict")
    run(ds_code, *npm_ci)
    run(ds_code, "npm", "run", "build")
    run(ds_code, ds_code / "dist/cli.js", "--version")

    step("Install and build the Docs renderer")
    run(renderer, *npm_ci)
    with tempfile.TemporaryDirectory(prefix="great-gui-renderer-") as site:
        run(renderer, "npm", "run", "build", "--", "--out-dir", site)
        if not (Path(site) / "index.html").is_file():
            raise SystemExit("The Docs renderer build did not produce index.html.")

    step("Update Swift packages within Package.swift version requirements")
    run(ROOT, "swift", "package", "update")
    step("Rebuild Great GUI")
    run(ROOT, "make", "app")
    publish_selection(active, sources, ds_next, ds_code, renderer)
    print("✓ Dependencies updated and Great GUI rebuilt.", flush=True)


if __name__ == "__main__":
    try:
        storage().mkdir(parents=True, mode=0o700, exist_ok=True)
        with (storage() / "update.lock").open("a") as lock:
            try:
                fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
            except BlockingIOError:
                sys.exit("A dependency update is already running.")
            update()
    except subprocess.TimeoutExpired:
        sys.exit("Git timed out cloning the repository. Check the network and retry.")
    except (OSError, ValueError, subprocess.CalledProcessError) as error:
        sys.exit(f"Dependency update stopped: {error}")
