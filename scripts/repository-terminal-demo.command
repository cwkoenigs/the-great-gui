#!/bin/bash
# Double-click for a disposable checkout. Pass "check <registered-name>" for a live smoke test.
set -euo pipefail
cd "$(dirname "$0")/.."
export GREAT_GUI_REPOSITORY_TERMINAL_REPLAY="${1:-open}"
if [[ -n "${2:-}" ]]; then export GREAT_GUI_LIVE_TERMINAL_REPO="$2"; fi
swift test --filter GreatGUITests/testRepositoryTerminalStartsInTheSelectedCheckout
