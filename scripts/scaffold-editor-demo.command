#!/bin/bash
# Double-click to replay both edits and explore the resulting native preview.
set -euo pipefail
cd "$(dirname "$0")/.."
demo=$(mktemp -d -t great-gui-scaffold-editor)
trap 'rm -rf "$demo"' EXIT
mkdir -p "$demo/skills"
if [[ -x ../ds-next/.venv/bin/python ]]; then
    python_bin=../ds-next/.venv/bin/python
else
    python_bin=python3
fi
# Copy the complete template library so the replay can edit an isolated version.
"$python_bin" - "$demo/canon" <<'PYTHON'
import os, shutil, sys
from pathlib import Path
from ds_next import wiki_workspace
source = wiki_workspace.default_root()
if not wiki_workspace.metadata(source):
    source = Path(os.environ["DS_CANON"]) if os.environ.get("DS_CANON") else wiki_workspace.legacy_root()
if not source or not (source / "scaffolds/python-cli").is_dir():
    raise SystemExit("This replay needs the Python CLI scaffold with its sample source and tests.")
dest = Path(sys.argv[1])
dest.mkdir()
wiki_workspace._import(source.resolve(), dest)
PYTHON
export DS_CANON="$demo/canon" DS_SKILLS="$demo/skills" DS_CANON_PULL=0
export GREAT_GUI_SCAFFOLD_REPLAY="$demo"
mkdir -p build/scaffold-editor-demo
export GREAT_GUI_SCAFFOLD_REPLAY_PNG="$PWD/build/scaffold-editor-demo/replay.png"
if [[ ${1:-} == --snapshot ]]; then
    export GREAT_GUI_SCAFFOLD_REPLAY_SNAPSHOT_ONLY=1
fi
if [[ -x ../ds-next/.venv/bin/ds-next ]]; then
    export PATH="$PWD/../ds-next/.venv/bin:$PATH"
fi
swift build --build-tests
bin=$(swift build --show-bin-path)
if [[ -d "$bin/GreatGUITests.xctest" ]]; then
    xcrun xctest -XCTest GreatGUITests.ScaffoldEditorDemo/testReplay "$bin/GreatGUITests.xctest"
else
    swift test --skip-build --filter ScaffoldEditorDemo/testReplay
fi
