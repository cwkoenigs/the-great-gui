#!/bin/sh
# Run the core workflow and its signed native window with the network denied.
set -eu
cd "$(dirname "$0")/.."
profile='(version 1)(allow default)(deny network*)'
if [ "${1-}" != "--window-only" ]; then
    swift test --filter WikiTests
    bundle="$(swift build --show-bin-path)/GreatGUITests.xctest"
    GREAT_GUI_TEST_LOCAL_MODEL=1 /usr/bin/sandbox-exec -p "$profile" xcrun xctest -XCTest GreatGUITests.WikiTests "$bundle"
fi
make app
fixture="$(mktemp -d)"
window_pid=""
cleanup() {
    if [ -n "$window_pid" ]; then
        kill "$window_pid" 2>/dev/null || true
        wait "$window_pid" 2>/dev/null || true
    fi
    python3 - "$fixture" <<'PY'
from pathlib import Path
import shutil
import sys
import tempfile
root = Path(sys.argv[1])
receipt = root / "vault"
if receipt.exists():
    vault = Path(receipt.read_text().splitlines()[0]) if receipt.stat().st_size else None
    if vault and vault.name == "Notes" and vault.parent.name.startswith("the-great-gui-snapshot-") and vault.parent.parent.resolve() == Path(tempfile.gettempdir()).resolve():
        shutil.rmtree(vault.parent, ignore_errors=True)
shutil.rmtree(root)
PY
}
trap cleanup EXIT
xcrun swiftc scripts/wiki-window-replay.swift -o "$fixture/driver"
/usr/bin/sandbox-exec -p "$profile" build/the-great-gui.app/Contents/MacOS/the-great-gui --wiki-window-replay >"$fixture/vault" &
window_pid=$!
"$fixture/driver" "$window_pid" "$fixture/vault"
