#!/bin/bash
# Open the installed Codex in Great GUI's helper sheet against a disposable registry.
set -euo pipefail
cd "$(dirname "$0")/.."
export GREAT_GUI_HELPER_REPLAY="${1:-open}"
swift test --filter GreatGUITests/testLiveCodexHelperReplay
