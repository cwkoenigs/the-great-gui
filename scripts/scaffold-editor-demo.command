#!/bin/bash
# Double-click to replay both edits and explore the resulting native preview.
set -euo pipefail
cd "$(dirname "$0")/.."
canon=${DS_CANON:-"$PWD/../canon"}
if [[ ! -f "$canon/index.json" || ! -d "$canon/scaffolds/python-cli" ]]; then
    echo "Set DS_CANON to the canon checkout containing the Python CLI scaffold." >&2
    exit 1
fi
demo=$(mktemp -d -t great-gui-scaffold-editor)
trap 'rm -rf "$demo"' EXIT
mkdir -p "$demo/canon" "$demo/skills"
cp -RL "$canon/scaffolds" "$canon/index.json" "$demo/canon/"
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
