#!/usr/bin/env bash
# Check the loop's plumbing with tiny prompts in place of the real missions.
# Nine loops run side by side with real Claude and Codex sessions at low effort.
# Nothing is filed (--no-issue). Takes a few minutes.
#
#   bash tests/plumbing.sh
#
# Prints one line per case and exits with the number of failed cases.

set -u
here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
home="$(dirname "$here")"
out="$home/runs/selftest/$(date +%Y%m%d-%H%M%S)"
mkdir -p "$out"

# name, hunt prompt, review prompt, then any further loop options
start() {
    local name=$1 hunt=$2 review=$3
    shift 3
    python3 "$home/loop.py" --rounds 1 --no-issue --hunt-effort low --review-effort low \
        --runs-dir "$out/$name" --hunt-prompt "$here/prompts/$hunt.md" \
        --review-prompt "$here/prompts/$review.md" "$@" > "$out/$name.log" 2>&1 &
}
start confirm hunt_finding review_confirm   # finding, confirmed, issue kept as a draft; no --hunt-model
start edit    hunt_finding review_edit      # confirmed, and the reviewer corrected the report
start resume  hunt_late    review_confirm   # no finding at first, the session is resumed
start reject  hunt_finding review_reject    # finding, rejected, only recorded
start leak    hunt_leak    review_confirm   # confirmed, but the text names a local path
start editleak hunt_finding review_edit_leak   # the same, in the reviewer's corrected text
start budget  hunt_never   review_confirm --hunt-hours 0.03   # the time budget ends the resumes
start leftover hunt_leftover review_confirm   # the hunter leaves a background job behind
# no round limit: the time limit of the run ends the loop (after one round, or two when the
# sessions answer within seconds); the hunt runs on the model named here
start limit   hunt_finding review_confirm --rounds 0 --hours 0.09 --hunt-model "${FBH_TEST_HUNT_MODEL:-claude-opus-5-5}"
wait

failed=0
# name, expected state, python expression that must hold over the round's status (s),
# its folder (d), the issue text it produced (body), the loop's output (log) and the
# number of processes still working in the round's folder (left)
check() {
    if python3 - "$out/$1" "$2" "$3" <<'PY'
import json, os, sys
from pathlib import Path
runs, state, extra = Path(sys.argv[1]), sys.argv[2], sys.argv[3]
d = next((runs / "rounds").iterdir())
s = json.loads((d / "status.json").read_text())
body = (d / "issue_body.md").read_text() if (d / "issue_body.md").exists() else ""
log = Path(str(runs) + ".log").read_text()
left = 0
for p in Path("/proc").iterdir():
    try:
        left += p.name.isdigit() and (os.readlink(p / "cwd") + "/").startswith(str(d) + "/")
    except OSError:
        pass
print(f"     state={s['state']} hunt_runs={len(s.get('hunt', {}).get('runs', []))} "
      f"model={s.get('hunt', {}).get('model')} "
      f"verdict={s.get('review', {}).get('verdict')} issue={s.get('issue')}")
sys.exit(0 if s["state"] == state and eval(extra) else 1)
PY
    then echo "PASS $1"; else echo "FAIL $1 (see $out/$1.log)"; failed=$((failed + 1)); fi
}
check confirm confirmed_draft   's["issue"]["text"] == "finding/ISSUE.md" and "Independent review" in body and "corrected the wording" not in body and s["hunt"]["model"] == os.environ.get("FBH_TEST_DEFAULT_MODEL", "claude-opus-5-5")'
check edit    confirmed_draft   's["issue"]["text"] == "review/ISSUE.md" and "narrowed" in s["issue"]["title"] and "corrected by the reviewer" in body and "corrected the wording" in body and "not a bug report" not in body and "not a bug report" in (d / "finding" / "ISSUE.md").read_text()'
check resume  confirmed_draft   'len(s["hunt"]["runs"]) == 2'
check reject  rejected          'not (d / "issue_body.md").exists()'
check leak    confirmed_blocked 's["issue"]["text"] == "finding/ISSUE.md" and "home folder" in s["issue"]["reason"]'
check editleak confirmed_blocked 's["issue"]["text"] == "review/ISSUE.md" and "home folder" in s["issue"]["reason"]'
check budget  no_finding        'len(s["hunt"]["runs"]) == 1'
check leftover confirmed_draft  '"left behind" in log and left == 0'
check limit   confirmed_draft   'len(list((runs / "rounds").iterdir())) >= 1 and "no new round" in log and "loop ended" in log and s["hunt"]["model"] == os.environ.get("FBH_TEST_HUNT_MODEL", "claude-opus-5-5")'
echo "logs and rounds: $out"
exit $failed
