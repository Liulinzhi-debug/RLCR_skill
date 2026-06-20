# METHODOLOGY — the full RLCR loop

## Roles
| Role | Does | Produces |
|---|---|---|
| **Human (you)** | Define task + judge metric + correctness gate + noisy conditions (campaign.conf + task file). Pick rounds N. | the contract |
| **Claude (implementer)** | Change code → run experiment → **profile in the real environment** → write a round note (what changed + raw data + own read) → STOP | `<round>/results.json`, `<round>/note.md`, `<round>/profile/` |
| **Stop-hook (driver)** | On Claude stop: run Codex verification → archive verdict-gated best + manifest + git → inject next round | git timeline, `best/`, `<round>/codex.md` |
| **Codex (reviewer)** | **Full access.** Independently verify Claude's analysis (re-run / spot-check profiling). Write bottleneck verdict + next direction | `<round>/codex.md` |

## Directory layout (created by campaign_hook_start.sh)
```
campaigns/<YYYYMMDD-HHMMSS>[_name]/
  task.md                       # frozen task (the human contract)
  campaign.json                 # metadata
  best/                         # cumulative best (monotonic, updated ONLY on approve)
    best.json                   # per-cell best metric + provenance (round, source)
    baseline.json               # the reference/competitor to beat (seeded from your data)
    approved.json               # accumulated approved config (auto-applied to every run)
  r1/
    results.json                # this round's per-cell metric (+ raw reps)
    note.md                     # Claude: what changed + raw data + its own read
    codex.md                    # Codex: independent verification + bottleneck + next direction
    profile/                    # real profiling artifacts (Claude's; Codex may add spot-checks)
    round_manifest.json         # SHA of each source repo + verdict (for exact rollback)
  r2/ … rN/
  .git/                         # one commit per round, tagged with verdict — rollback-able timeline
.campaign/state.json            # active-campaign state (round, max, status)
```

## results.json schema (your EXPERIMENT_CMD must emit this)
```json
{
  "cells": {
    "<cell_key>": {
      "metric": <number>,         // the JUDGE_METRIC value (median if you ran reps yourself)
      "reps": [<n1>, <n2>, ...],  // optional: raw repeats (lets the framework apply the median/noise rule)
      "reference": <number>,      // optional: the baseline/competitor to beat on this cell
      "correct": true,            // optional: correctness gate result (false ⇒ revert)
      "secondary": { "...": ... } // optional: recorded-not-judged diagnostics
    }
  }
}
```
`cell_key` is any stable id for a measurement condition (e.g. "configA/size8", "datasetX/bs4"). Cells you list in
`NOISY_CELLS` need `reps` of length ≥ `NOISY_DEFAULT_REPS` for the framework to call them improved/regressed.

## Verdict logic (campaign_lib.py, metric-agnostic)
For each cell, given the configured judge direction and band:
- **correctness fail** (any cell `correct=false`) ⇒ **revert**.
- **improved** = median(reps) beats prev-best by > band — but for a NOISY cell, only if it has ≥N reps.
- **regressed** = median(reps) worse than prev-best by > band — for a NOISY cell, only if ≥N reps
  (so a single low draw can't false-revert).
- **noisy cell with < N reps** = "can't tell" → neither improved nor regressed → revise + "re-run with ≥N reps".
- Round verdict: revert if correctness/guard fails or any cell regressed; approve if the primary cell improved
  (confirmed); else revise.
- **best/approved update only on approve.**

## Per round (what actually happens)
1. **Claude** reads the injected task (round goal + last round's Codex bottleneck + current best), makes ONE
   change in the allowed surface, runs `EXPERIMENT_CMD` → `results.json`, **profiles** the relevant cell with
   the real tools (`PROFILE_HINT`), writes `note.md` (changed + raw data + its read), and STOPS.
2. **Hook** (on stop): if `results.json`/`profile/` missing → block with a reminder (don't archive a half round).
   Else call **Codex (full access)** to verify Claude's note + artifacts (re-run/spot-check if it doubts a claim)
   → `codex.md`. Then compute the verdict, update `best/` only on approve, write `round_manifest.json`, commit.
3. **Hook** injects round N+1 (Codex's bottleneck + the current best + the metric reminder) and Claude continues.
4. After N rounds (or `campaign_hook_stop.sh`), the loop ends; the git timeline + best/ are the deliverable.

## Controls
- `--rounds N` — max rounds. Edit `.campaign/state.json` `max_rounds` mid-run to change.
- A **checkpoint** every K rounds can run a broader/expensive validation (configurable) to guard against a
  change that helps the target cell but regresses others. Keep exploratory rounds cheap; checkpoint occasionally.
- Stop early any time: `campaign_hook_stop.sh` (unregisters the hook; nothing lost — artifacts are on disk).
