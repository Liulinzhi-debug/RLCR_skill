#!/usr/bin/env bash
# campaign_status.sh — one-shot read-only status of the active RLCR campaign.
set -uo pipefail
find_state() { local d="$PWD"; while [ "$d" != / ]; do [ -f "$d/.campaign/state.json" ] && { echo "$d/.campaign/state.json"; return; }; d="$(dirname "$d")"; done; }
STATE="$(find_state)"; [ -n "$STATE" ] || { echo "no active campaign"; exit 0; }
PY="python3"; CAMP="$($PY -c "import json;print(json.load(open('$STATE'))['campaign_dir'])")"
echo "=== campaign: $CAMP ==="
$PY -c "import json;s=json.load(open('$STATE'));print('status=%s round=%s/%s'%(s['status'],s['round'],s['max_rounds']))"
echo "--- git timeline (one commit per archived round) ---"; git -C "$CAMP" log --oneline 2>/dev/null | sed 's/^/  /'
echo "--- per-round artifacts ---"
for d in $(ls -d "$CAMP"/r* 2>/dev/null | sort -V); do
  r=$(basename "$d")
  rj=$([ -f "$d/results.json" ] && echo "✓results" || echo "✗results")
  nt=$([ -s "$d/note.md" ] && echo "✓note" || echo "✗note")
  cx=$([ -s "$d/codex.md" ] && echo "✓codex" || echo "—codex")
  pf=$([ -n "$(ls -A "$d/profile" 2>/dev/null)" ] && echo "✓profile" || echo "✗profile")
  echo "  $r: $rj $nt $cx $pf"
done
echo "--- current best ---"; cat "$CAMP/best/best.json" 2>/dev/null | $PY -c "import json,sys;d=json.load(sys.stdin).get('cells',{});[print('  ',k,v) for k,v in d.items()]" 2>/dev/null
