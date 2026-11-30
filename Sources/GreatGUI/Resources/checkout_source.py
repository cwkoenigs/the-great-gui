"""Resolve a pasted folder or Git address to a local working checkout."""
import hashlib
import os
from pathlib import Path
import re
import subprocess
import sys
import tempfile
from subprocess import TimeoutExpired
from urllib.parse import unquote, urlsplit


def storage():
    return Path(os.environ.get("GREAT_GUI_INTERNAL_APPS") or
                "~/Library/Application Support/the-great-gui/Internal Apps").expanduser().resolve()


def resolve(source, base):
    source = source.strip()
    if not source or any(ord(c) < 32 for c in source):
        raise ValueError("Enter a folder path or Git URL on one line.")
    url = urlsplit(source)
    if source.startswith(("/", "~/")):
        folder = Path(source).expanduser()
    elif url.scheme == "file" and url.netloc in ("", "localhost") and not (url.query or url.fragment):
        folder = Path(unquote(url.path))
    else:
        folder = None
    if folder is not None:
        if not folder.is_absolute() or not folder.is_dir():
            raise ValueError("The folder could not be found. Check the path and try again.")
        return folder.resolve()

    if url.scheme in ("https", "ssh") and url.hostname and not (url.query or url.fragment or url.password):
        if url.scheme == "https" and url.username is not None:
            raise ValueError("Use the repository URL without embedded credentials.")
        path = url.path
    elif re.fullmatch(r"[\w.-]+@[\w.-]+:[\w./-]+", source):
        path = source.split(":", 1)[1]
    else:
        raise ValueError("Use a local folder, HTTPS Git URL, or SSH Git URL without credentials in the address.")
    name = path.rstrip("/").split("/")[-1].removesuffix(".git")
    if not re.fullmatch(r"[\w-][\w.-]*", name):
        raise ValueError("Enter the Git clone URL for a repository.")

    # Preserve the repository name for registration, while separating identical names on different hosts.
    parent = base / hashlib.sha256(source.encode()).hexdigest()[:24]
    parent.mkdir(mode=0o700, parents=True, exist_ok=True)
    target = parent / name
    if not target.exists():
        with tempfile.TemporaryDirectory(dir=parent) as tmp:
            clone = Path(tmp) / name
            result = subprocess.run(["git", "clone", "--quiet", "--", source, clone],
                                    env=dict(os.environ, GIT_TERMINAL_PROMPT="0",
                                             GIT_SSH_COMMAND=os.environ.get("GIT_SSH_COMMAND", "ssh -o BatchMode=yes")),
                                    stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, timeout=300)
            if result.returncode:
                raise ValueError("Could not clone the repository. Check the URL and this Mac's Git access.")
            try:
                clone.rename(target)
            except OSError:
                if not target.exists():
                    raise
    origin = subprocess.run(["git", "-C", target, "config", "--local", "--get", "remote.origin.url"],
                            capture_output=True, text=True)
    if target.is_symlink() or not (target / ".git").is_dir() or origin.stdout.strip() != source:
        raise ValueError(f"The managed checkout at {target} no longer matches this URL.")
    return target


if __name__ == "__main__":
    try:
        print(resolve(sys.stdin.read(), storage() / "Projects"))
    except TimeoutExpired:
        sys.exit("Git timed out cloning the repository. Check the network and retry.")
    except (ValueError, OSError) as error:
        sys.exit(str(error))
