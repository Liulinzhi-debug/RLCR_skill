#!/usr/bin/env bash
# campaign_hook_start.sh — start a hook-driven RLCR campaign. Sources campaign.conf (no hardcoded paths).
# Creates a time-named campaign dir, seeds best/, registers the Stop-hook, prints the round-1 prompt.
#
#   bash campaign_hook_start.sh --conf campaign.conf --task task.md --rounds 6 [--name X]
set -uo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
CONF=""; TASK=""; ROUNDS=6; NAME=""
while [ $# -gt 0 ]; do case "$1" in
  --conf) CONF="$2"; shift 2;; --task) TASK="$2"; shift 2;;
  --rounds) ROUNDS="$2"; shift 2;; --name) NAME="$2"; shift 2;;
  *) echo "unknown arg: $1"; exit 2;; esac; done
[ -f "$CONF" ] || { echo "usage: --conf campaign.conf --task task.md --rounds N"; exit 2; }
# shellcheck disable=SC1090
source "$CONF"
[ -f "$TASK" ] || { echo "missing task file: $TASK"; exit 2; }
PY="${PYTHON:-python3}"; LIB="$HERE/campaign_lib.py"; HOOK="$HERE/campaign_stop_hook.sh"
SETTINGS="$PROJECT_ROOT/.claude/settings.local.json"
STATE="$PROJECT_ROOT/.campaign/state.json"

# refuse if a campaign is already active
if [ -f "$STATE" ] && [ "$($PY -c "import json;print(json.load(open('$STATE')).get('status',''))" 2>/dev/null)" = active ]; then
  echo "a campaign is already active — run campaign_hook_stop.sh first"; exit 3
fi

TS=$($PY -c "import time;print(time.strftime('%Y%m%d-%H%M%S'))")
CAMP="$PROJECT_ROOT/campaigns/${TS}${NAME:+_$NAME}"
mkdir -p "$CAMP/best" "$PROJECT_ROOT/.campaign" "$CAMP/r1/tmp"
cp "$TASK" "$CAMP/task.md"
$PY "$LIB" seed-best "$CAMP/best/best.json" - "$JUDGE_METRIC" >/dev/null 2>&1 || echo '{"cells":{}}' > "$CAMP/best/best.json"
echo '{"cells":{}}' > "$CAMP/best/baseline.json"
echo '{}' > "$CAMP/best/approved.json"
cat > "$CAMP/campaign.json" <<EOF
{ "launched": "$TS", "task": "$TASK", "rounds": $ROUNDS, "judge_metric": "$JUDGE_METRIC",
  "judge_direction": "$JUDGE_DIRECTION", "noisy_cells": "${NOISY_CELLS:-}", "noisy_reps": "${NOISY_DEFAULT_REPS:-3}" }
EOF
git -C "$CAMP" init -q 2>/dev/null
git -C "$CAMP" add -A 2>/dev/null
git -C "$CAMP" -c user.email=rlcr@local -c user.name=rlcr commit -q -m "r0: seed" 2>/dev/null

# state (the hook reads this)
cat > "$STATE" <<EOF
{ "status": "active", "campaign_dir": "$CAMP", "conf": "$(cd "$(dirname "$CONF")" && pwd)/$(basename "$CONF")",
  "round": 1, "max_rounds": $ROUNDS, "hook": "$HOOK" }
EOF

# register the Stop-hook in the project's settings (merge, don't clobber)
mkdir -p "$PROJECT_ROOT/.claude"
$PY - "$SETTINGS" "$HOOK" <<'PYEOF'
import json, os, sys
p, hook = sys.argv[1], sys.argv[2]
s = json.load(open(p)) if os.path.exists(p) else {}
s.setdefault("hooks", {})["Stop"] = [{"hooks": [{"type": "command", "command": hook, "timeout": 3600}]}]
json.dump(s, open(p, "w"), indent=2)
print("registered Stop-hook")
PYEOF

# round-1 prompt
PROMPT_FILE="$CAMP/r1/tmp/_prompt_r1.txt"
cat > "$PROMPT_FILE" <<EOF
You are the IMPLEMENTER in a hook-driven RLCR campaign (round 1/$ROUNDS). Each round: change code, run the
experiment, PROFILE in the real environment, write a short note, then STOP. When you stop, a Stop-hook runs Codex
to independently verify your analysis and injects the next round. Do not start/stop the loop yourself.

## Task
$(cat "$CAMP/task.md")

## Judge (records everything else, judges only this)
metric = "$JUDGE_METRIC" ($JUDGE_DIRECTION is better). Correctness gate: ${CORRECTNESS_REQUIRED:-0}.
NOISY cells (need >= ${NOISY_DEFAULT_REPS:-3}-rep median to count as a win/regression): ${NOISY_CELLS:-none}.

## This round
1. Make ONE change in the allowed surface.
2. Run the experiment -> it must write $CAMP/r1/results.json (schema in the skill's METHODOLOGY).
   For any NOISY cell that looks like a win, run >= ${NOISY_DEFAULT_REPS:-3} reps and report the MEDIAN.
3. PROFILE the relevant cell in the real environment ($PROFILE_HINT). Artifacts in $CAMP/r1/profile/ (non-empty).
4. Write $CAMP/r1/note.md: what you changed + RAW per-cell data + your own profiling read. Then STOP.
Single high runs are noise, not wins. Do not claim a win without the median.
EOF
echo "============================================================"
echo "campaign: $CAMP   (rounds=$ROUNDS, judge=$JUDGE_METRIC/$JUDGE_DIRECTION)"
echo "Stop-hook registered. Next: open a FRESH agent session and paste the round-1 prompt:"
echo "  cat $PROMPT_FILE"
echo "Stop/cancel: bash $HERE/campaign_hook_stop.sh"
echo "============================================================"
cat "$PROMPT_FILE"
