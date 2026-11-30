#!/bin/bash
# Double-click to try the terminal after the navigation and interactive-input replay.
set -euo pipefail
cd "$(dirname "$0")/.."
export GREAT_GUI_TERMINAL_REPLAY="${1:-open}"
swift test --filter GreatGUITests/testTerminalOpensFocusedAndKeepsItsShellAcrossNavigation
