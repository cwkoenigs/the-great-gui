#!/bin/bash
# Show the native Settings controls after a successful update of disposable checkouts.
set -euo pipefail
cd "$(dirname "$0")/.."
export GREAT_GUI_DEPENDENCY_REPLAY="${1:-open}"
python3 -B - <<'PYTHON'
import os
import subprocess
import sys
sys.path.insert(0, "scripts")
from test_update_dependencies import DependencyUpdateTests

fixture = DependencyUpdateTests()
try:
    fixture.setUp()
    fixture.test_url_and_folder_publish_together_and_retry()
    subprocess.run(["swift", "test", "--filter", "GreatGUITests/testDependencySourcesReplay"],
                   env=dict(os.environ, GREAT_GUI_INTERNAL_APPS=str(fixture.store)), check=True)
finally:
    fixture.doCleanups()
PYTHON
