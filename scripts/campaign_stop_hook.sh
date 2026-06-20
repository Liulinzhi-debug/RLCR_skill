#!/usr/bin/env bash
# campaign_stop_hook.sh — the RLCR Stop-hook. Registered by campaign_hook_start.sh; fires when the agent stops.
# On stop: ensure the round produced results.json + profiling -> run Codex (full access) to VERIFY ->
# verdict-gated best update -> per-round SHA manifest + git commit -> inject the next round (decision:block).
# Sources campaign.conf via state. No hardcoded paths. Silent no-op when no campaign is active.
set -uo pipefail
cat >/dev/null 2>&1 || true   # drain hook stdin (we use on-disk state)

# locate state: the hook lives next to campaign_lib.py; state path is project-local, found via env or a marker.
HERE="$(cd "$(dirname "$0")" && pwd)"
# the project root is wherever .campaign/state.json is reachable from cwd up; fall back to $PWD
find_state() { local d="$PWD"; while [ "$d" != / ]; do [ -f "$d/.campaign/state.json" ] && { echo "$d/.campaign/state.json"; return; }; d="$(dirname "$d")"; done; }
STATE="$(find_state)"; [ -n "$STATE" ] || exit 0
PROOT="$(dirname "$(dirname "$STATE")")"
PY="python3"
jget() { $PY -c "import json;print(json.load(open('$STATE')).get('$1',''))" 2>/dev/null; }
[ "$(jget status)" = active ] || exit 0
CONF="$(jget conf)"; [ -f "$CONF" ] && source "$CONF"; PY="${PYTHON:-python3}"
LIB="$HERE/campaign_lib.py"
CAMP="$(jget campaign_dir)"; R="$(jget round)"; MAX="$(jget max_rounds)"
RD="$CAMP/r$R"; mkdir -p "$RD/profile"
emit_block() { $PY -c "import json,sys;print(json.dumps({'decision':'block','reason':sys.argv[1],'systemMessage':sys.argv[2]}))" "$1" "$2"; exit 0; }
jset() { $PY -c "import json;s=json.load(open('$STATE'));s['$1']=$2;json.dump(s,open('$STATE','w'))" 2>/dev/null; }

# ---- guard: the round must have produced results.json (+ profiling). Else remind (capped) and don't archive. ----
if [ ! -f "$RD/results.json" ]; then
  RC="$(jget remind)"; RC="${RC:-0}"
  [ "$RC" -ge 3 ] && exit 0
  jset remind "$((RC+1))"
  emit_block "Round $R not finished: $RD/results.json missing. Make a change -> run the experiment (writes results.json) -> profile into $RD/profile/ -> write $RD/note.md, then stop. Noisy cells need >=${NOISY_DEFAULT_REPS:-3}-rep median." "RLCR r$R: waiting for results"
fi
jset remind 0
if [ -z "$(ls -A "$RD/profile" 2>/dev/null)" ]; then
  RP="$(jget remind_prof)"; RP="${RP:-0}"
  if [ "$RP" -lt 2 ]; then jset remind_prof "$((RP+1))"
    emit_block "Round $R: no profiling artifacts in $RD/profile/. Profile the relevant cell in the real environment ($PROFILE_HINT) and confirm non-empty before stopping. Don't skip/fake it." "RLCR r$R: profile missing"
  fi
fi
jset remind_prof 0

# ---- Codex (full access) independently verifies Claude's analysis ----
if [ -n "${CODEX_CMD:-}" ]; then
  CODEX_Q="You are the REVIEWER. The implementer changed code, ran the experiment, and profiled. INDEPENDENTLY
verify its analysis — re-run / spot-check the profiling if you doubt any claim (you have full access). Judge ONLY
the metric '$JUDGE_METRIC' ($JUDGE_DIRECTION better); secondary metrics are diagnostic. A single high run is
noise — a real win on a NOISY cell needs a >=${NOISY_DEFAULT_REPS:-3}-rep median; reject n=1 wins.
- implementer note + raw data: $RD/note.md
- results: $RD/results.json    profiling artifacts: $RD/profile/    current best: $CAMP/best/best.json
Write your verdict + per-cell bottleneck (with evidence) + 1-2 concrete next directions to $RD/codex.md."
  ACCESS=""; [ "${CODEX_FULL_ACCESS:-1}" = 1 ] && ACCESS="(full access granted for independent re-run)"
  ( eval "$CODEX_CMD ${CODEX_MODEL:+-m $CODEX_MODEL}" <<<"$CODEX_Q" ) > "$RD/codex.md" 2>"$RD/codex_err.log" \
    || echo "(codex review failed/absent — see codex_err.log) $ACCESS" > "$RD/codex.md"
fi

# ---- verdict (metric-agnostic) ----
V=$($PY "$LIB" verdict "$RD/results.json" "$CAMP/best/baseline.json" "$JUDGE_METRIC" "$JUDGE_DIRECTION" \
      "${BAND:-0.02}" "${PRIMARY_CELL:-}" "${CORRECTNESS_REQUIRED:-0}" "${NOISY_DEFAULT_REPS:-3}" "${NOISY_CELLS:-}" \
      2>/dev/null | $PY -c "import json,sys;print(json.load(sys.stdin)['verdict'])" 2>/dev/null)
V="${V:-revise}"
# ---- archive: best ONLY on approve + SHA manifest + git ----
if [ "$V" = approve ]; then
  $PY "$LIB" merge-best "$RD/results.json" "$CAMP/best/best.json" "$JUDGE_METRIC" "$JUDGE_DIRECTION" "$R" "${NOISY_CELLS:-}" "${NOISY_DEFAULT_REPS:-3}" >/dev/null 2>&1 || true
fi
MAN="$RD/round_manifest.json"; { echo "{ \"verdict\": \"$V\", \"repos\": {"; first=1
  for repo in ${SOURCE_REPOS:-$PROOT}; do sha=$(git -C "$repo" rev-parse HEAD 2>/dev/null); [ $first = 1 ] || echo ","; printf '  "%s": "%s"' "$repo" "${sha:-n/a}"; first=0; done
  echo ""; echo "} }"; } > "$MAN"
git -C "$CAMP" add -A 2>/dev/null
git -C "$CAMP" -c user.email=rlcr@local -c user.name=rlcr commit -q -m "r$R [$V]: $($PY "$LIB" summary "$RD/results.json" "$JUDGE_METRIC" 2>/dev/null)" 2>/dev/null

# ---- advance / finish ----
R2=$((R+1))
if [ "$R2" -gt "$MAX" ]; then jset status "'done'"; exit 0; fi
jset round "$R2"; mkdir -p "$CAMP/r$R2/tmp" "$CAMP/r$R2/profile"
PROF=$(sed -n '1,40p' "$RD/codex.md" 2>/dev/null); BEST=$(cat "$CAMP/best/best.json" 2>/dev/null)
emit_block "r$R archived (verdict=$V). Round $R2/$MAX.

## Codex verification + bottleneck (attack this)
$PROF

## Current best (build on it)
$BEST

## This round
1. ONE change targeting the bottleneck above.
2. Run the experiment -> $CAMP/r$R2/results.json. Judge = '$JUDGE_METRIC' ($JUDGE_DIRECTION). NOISY cells (${NOISY_CELLS:-none}) that look like a win: run >=${NOISY_DEFAULT_REPS:-3} reps, report MEDIAN.
3. PROFILE the relevant cell (real env) -> $CAMP/r$R2/profile/ (non-empty).
4. Write $CAMP/r$R2/note.md (changed + raw data + your read). Then STOP. Single high runs are noise, not wins." "RLCR r$R2/$MAX (prev=$V)"
