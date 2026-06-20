#!/usr/bin/env bash
# campaign_hook_stop.sh — end/cancel the active RLCR campaign: mark done + unregister the Stop-hook.
set -uo pipefail
find_state() { local d="$PWD"; while [ "$d" != / ]; do [ -f "$d/.campaign/state.json" ] && { echo "$d/.campaign/state.json"; return; }; d="$(dirname "$d")"; done; }
STATE="${1:-$(find_state)}"; [ -n "$STATE" ] || { echo "no active campaign"; exit 0; }
PROOT="$(dirname "$(dirname "$STATE")")"; PY="python3"
$PY -c "import json;s=json.load(open('$STATE'));s['status']='done';json.dump(s,open('$STATE','w'))" 2>/dev/null && echo "campaign marked done"
S="$PROOT/.claude/settings.local.json"
[ -f "$S" ] && $PY - "$S" <<'PYEOF'
import json,sys
p=sys.argv[1]; s=json.load(open(p))
if s.get("hooks",{}).pop("Stop",None) is not None:
    if not s["hooks"]: del s["hooks"]
    json.dump(s,open(p,"w"),indent=2); print("Stop-hook unregistered (next fresh session is normal)")
else: print("no Stop-hook registered")
PYEOF
