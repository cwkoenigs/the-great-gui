#!/bin/bash
# Register two disposable checkouts and open the native repository browser.
set -euo pipefail
cd "$(dirname "$0")/.."
compiler="${DS_CANON:-$PWD/../canon}/scripts/build_repos.py"
demo=$(mktemp -d -t great-gui-repositories)
trap 'rm -rf "$demo"' EXIT
mkdir -p "$demo"/canon/{repos,captures,scripts} "$demo/tools/.ds" "$demo/projects/reports"/{docs,.ds/captures/flushed}
cp "$compiler" "$demo/canon/scripts/"
echo '{"standards":[]}' > "$demo/canon/index.json"
cat > "$demo/canon/repos/tools.toml" <<'TOML'
[repo]
name = "tools"
path = "example/tools"
TOML
reports="$demo/projects/reports"
echo '# Report tools' > "$demo/tools/README.md"
echo -e '[provides]\ncommands = ["render-report"]' > "$demo/tools/.ds/manifest.toml"
echo -e '[uses]\ntools = ["render-report"]' > "$reports/.ds/manifest.toml"
echo -e '# Reports\n\nUse render-report to build the monthly report.' > "$reports/README.md"
{
    printf '# Operations\n\n## Preparing a report\n'
    for i in {1..24}; do printf '\nReview worksheet %s.\n' "$i"; done
    printf '\n## Publishing\n\nPublish the reviewed monthly report.\n'
    for i in {1..18}; do printf '\nArchive worksheet %s.\n' "$i"; done
} > "$reports/docs/operations.md"
cat > "$reports/reports.py" <<'PYTHON'
def build_report():
    return "monthly"

def publish():
    return build_report()


def ready_to_publish(reviewers):
    return len(reviewers) >= 2


def submit_review(reviewers):
    return ready_to_publish(reviewers)


def process_review(reviewers):
    return submit_review(reviewers)
PYTHON
for repo in "$demo/tools" "$reports"; do
    git init -q "$repo"
    git -C "$repo" remote add origin "https://example.invalid/example/$(basename "$repo").git"
    git -C "$repo" add README.md .ds/manifest.toml
    git -C "$repo" -c user.name=Demo -c user.email=demo@example.invalid -c commit.gpgsign=false -c core.hooksPath=/dev/null commit -qm 'Demo checkout'
done
python_bin=python3
if [[ -x ../ds-next/.venv/bin/python ]]; then python_bin=../ds-next/.venv/bin/python; fi
# Mirror the configured capture location inside the disposable workspace.
capture_dir=$("$python_bin" - "$demo" <<'PYTHON'
from pathlib import Path
import sys
from ds_next.repositories import capture_directory
root = Path(sys.argv[1]).resolve()
target = capture_directory(root / "canon").resolve()
target.relative_to(root)
target.mkdir(parents=True, exist_ok=True)
print(target)
PYTHON
)
for spec in 'Draft reports' 'Flushed reports' 'Canon reports' 'Unrelated tools'; do
    read -r title repo <<< "$spec"
    case $title in
        Draft) path="$reports/.ds/captures" ;;
        Flushed) path="$reports/.ds/captures/flushed" ;;
        *) path="$capture_dir" ;;
    esac
    printf '%s\n' '---' "title: $title record" "repo: $repo" '---' '' "Evidence for the $title record." > "$path/$title.md"
done
export DS_CANON="$demo/canon" DS_CANON_PULL=0 GREAT_GUI_REPOSITORY_REPLAY="$demo"
export GREAT_GUI_DOCS_CACHE="$demo/docs-cache" GREAT_GUI_INTERNAL_APPS="$demo/internal-apps"
mkdir -p build/repository-demo
export GREAT_GUI_REPOSITORY_REPLAY_PNG="$PWD/build/repository-demo/connections.png"
for option in "$@"; do
    case "$option" in
        --git-url)
            git -C "$reports" add -f docs/operations.md reports.py .ds/captures
            git -C "$reports" -c user.name=Demo -c user.email=demo@example.invalid -c commit.gpgsign=false -c core.hooksPath=/dev/null commit -qm 'Demo documents'
            cat > "$demo/demo-ssh" <<'SSH'
#!/bin/sh
exec git-upload-pack "$GREAT_GUI_REPOSITORY_REPLAY/projects/reports"
SSH
            chmod +x "$demo/demo-ssh"
            export GIT_SSH_COMMAND="'$demo/demo-ssh'" GIT_SSH_VARIANT=ssh
            export GREAT_GUI_REPLAY_SOURCE="git@example.invalid:example/reports.git"
            ;;
        --vercel-setup)
            mkdir -p "$reports/.vercel" "$demo/bin"
            echo '{"projectId":"prj_reports","orgId":"team_demo","projectName":"reports"}' > "$reports/.vercel/project.json"
            cat > "$demo/bin/vercel" <<'VERCEL'
#!/bin/sh
case "$2" in
    */domains\?*) echo '{"domains":[{"name":"reports.example.org","verified":true}]}' ;;
    *) echo '{"name":"reports","projectId":"prj_reports","alias":["reports.example.org"],"target":"production","readyState":"READY","gitSource":{"ref":"main","sha":"1234567890123456789012345678901234567890"}}' ;;
esac
VERCEL
            chmod +x "$demo/bin/vercel"
            export PATH="$demo/bin:$PATH" GREAT_GUI_REPLAY_VERCEL_SETUP=1 GREAT_GUI_REPOSITORY_REPLAY_PNG="$PWD/build/repository-demo/vercel-setup.png"
            ;;
        --navigation) export GREAT_GUI_REPOSITORY_SHOW_DOCS=1 GREAT_GUI_REPLAY_NAVIGATION=1 GREAT_GUI_REPOSITORY_REPLAY_PNG="$PWD/build/repository-demo/navigation.png" ;;
        --infra) export GREAT_GUI_REPLAY_INFRA=1 GREAT_GUI_REPOSITORY_REPLAY_PNG="$PWD/build/repository-demo/infra.png" ;;
        --overview-infra) export GREAT_GUI_REPOSITORY_SHOW_DOCS=1 GREAT_GUI_REPLAY_INFRA=1 GREAT_GUI_REPOSITORY_REPLAY_PNG="$PWD/build/repository-demo/overview-infra.png" ;;
        --test-handoff)
            export GREAT_GUI_REPOSITORY_SHOW_DOCS=1 GREAT_GUI_REPLAY_TEST_HANDOFF=1
            export DS_HANDOFF_STATE="$demo/handoffs" GREAT_GUI_REPOSITORY_REPLAY_PNG="$PWD/build/repository-demo/test-handoff.png"
            mkdir -p "$demo/bin"
            cat > "$demo/bin/codex" <<'CODEX'
#!/bin/sh
cat >/dev/null
echo '{"type":"item.completed","item":{"type":"agent_message","text":"The monthly report reconciled across both fixtures."}}'
CODEX
            chmod +x "$demo/bin/codex"
            export PATH="$demo/bin:$PATH"
            echo -e '# Reports handoff\n\n## Last verified\n\nReviewed last month.\n\n## Next step\n\nCheck another month.' > "$demo/handoff.md"
            "$python_bin" - "$reports" > "$demo/test-run.json" <<'PYTHON'
import datetime, json, sys, uuid
from pathlib import Path
from ds_next.repositories import checkout_revision, git
repo = Path(sys.argv[1])
print(json.dumps({"id": str(uuid.uuid4()), "head": git(repo, "rev-parse", "HEAD"), "checkout": checkout_revision(repo),
                  "finishedAt": datetime.datetime.now(datetime.timezone.utc).isoformat(), "suite": "Monthly report tests",
                  "tests": [{"name": "Reconcile totals", "status": "passed", "fact": "Both monthly fixtures reconciled."}]}))
PYTHON
            ;;
        --resume) export GREAT_GUI_REPOSITORY_SHOW_DOCS=1 GREAT_GUI_REPLAY_INFRA=1 GREAT_GUI_REPLAY_RESUME=1 GREAT_GUI_REPOSITORY_REPLAY_PNG="$PWD/build/repository-demo/resume-project.png" ;;
        --curation) export GREAT_GUI_REPLAY_CURATION=1 GREAT_GUI_REPOSITORY_REPLAY_PNG="$PWD/build/repository-demo/curation.png" ;;
        --snapshot) export GREAT_GUI_REPOSITORY_SNAPSHOT_ONLY=1 ;;
        --docs) export GREAT_GUI_REPOSITORY_SHOW_DOCS=1 GREAT_GUI_REPOSITORY_REPLAY_PNG="$PWD/build/repository-demo/docs.png" ;;
        --docs-home) export GREAT_GUI_REPOSITORY_SHOW_DOCS=1 GREAT_GUI_REPLAY_DOCS_HOME=1 GREAT_GUI_REPOSITORY_REPLAY_PNG="$PWD/build/repository-demo/docs-home.png" ;;
        --live-markdown) export GREAT_GUI_REPOSITORY_SHOW_DOCS=1 GREAT_GUI_REPLAY_LIVE_MARKDOWN=1 GREAT_GUI_REPOSITORY_REPLAY_PNG="$PWD/build/repository-demo/live-markdown.png" ;;
        --repo-reader) export GREAT_GUI_REPLAY_REPO_READER=1 GREAT_GUI_REPOSITORY_REPLAY_PNG="$PWD/build/repository-demo/repository-article.png" ;;
        --behavior) export GREAT_GUI_REPOSITORY_SHOW_DOCS=1 GREAT_GUI_REPLAY_BEHAVIOR=1 GREAT_GUI_REPOSITORY_REPLAY_PNG="$PWD/build/repository-demo/behavior.png" ;;
        --callers) export GREAT_GUI_REPOSITORY_SHOW_DOCS=1 GREAT_GUI_REPLAY_CALLERS=1 GREAT_GUI_REPOSITORY_REPLAY_PNG="$PWD/build/repository-demo/callers.png" ;;
        --recent) export GREAT_GUI_REPOSITORY_SHOW_DOCS=1 GREAT_GUI_REPLAY_RECENT=1 GREAT_GUI_REPOSITORY_REPLAY_PNG="$PWD/build/repository-demo/recent.png" ;;
    esac
done
if [[ -x ../ds-next/.venv/bin/ds-next ]]; then export PATH="$PWD/../ds-next/.venv/bin:$PATH"; fi
swift build --build-tests
bin=$(swift build --show-bin-path)
if [[ -d "$bin/GreatGUITests.xctest" ]]; then
    xcrun xctest -XCTest GreatGUITests.RepositoryLibraryTests/testRegistrationReplay "$bin/GreatGUITests.xctest"
else
    swift test --skip-build --filter RepositoryLibraryTests/testRegistrationReplay
fi
