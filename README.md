# RLCR Loop — a Claude↔Codex skill for measurement-driven optimization

A reusable, **metric-agnostic** loop where **Claude implements + runs the experiment + profiles** (in the real
environment) and **Codex independently verifies** with full access. A Stop-hook drives it in a single
conversation, archives a verdict-gated best with a rollback-able git timeline, and confirms every win with a
reproducible (median) measurement so **noise spikes don't get banked as wins**.

It is **generic**: no metric is baked in. You define your judge metric, correctness gate, noisy conditions, and
the experiment/profiling commands in `campaign.conf` per campaign.

## Layout
```
SKILL.md                     # the skill (when to use + the loop + how to invoke)
docs/
  METHODOLOGY.md             # full flow, directory layout, results.json schema, verdict logic
  LESSONS.md                 # the hard-won lessons (noise/median, roles, ceilings) — read this
  TASK_TEMPLATE.md           # per-campaign task file template
scripts/
  campaign.conf.example      # the config you fill (metrics, experiment cmd, profiling, noisy cells)
  campaign_hook_start.sh     # start: create dir, register Stop-hook, print round-1 prompt
  campaign_stop_hook.sh      # the hook: Codex-verify → verdict → archive → inject next round
  campaign_hook_stop.sh      # end/cancel
  campaign_status.sh         # read-only status
  campaign_lib.py            # metric-agnostic verdict / best / median helpers
```

## Quick start
```bash
cp scripts/campaign.conf.example campaign.conf      # edit: PROJECT_ROOT, EXPERIMENT_CMD, JUDGE_METRIC, NOISY_*, PROFILE_HINT, CODEX_CMD
cp docs/TASK_TEMPLATE.md task.md                    # edit: goal, allowed surface, hypothesis
bash scripts/campaign_hook_start.sh --conf campaign.conf --task task.md --rounds 6
# open a FRESH agent session (loads the registered hook) and paste the printed round-1 prompt → it self-drives
bash scripts/campaign_status.sh                     # monitor
bash scripts/campaign_hook_stop.sh                  # stop / clean up
```

## The contract your project provides
- `EXPERIMENT_CMD` writes `<round>/results.json` (schema in `docs/METHODOLOGY.md`): per-cell `metric`, optional
  `reps` (for the median/noise rule), optional `reference` (competitor to beat), optional `correct`.
- `PROFILE_HINT` tells the implementer how to profile in your environment.
- `CODEX_CMD` is your Codex CLI (full access recommended for independent spot-checks).

## Why
See `docs/LESSONS.md`. Short version: single-run measurements lie when there's noise; one agent blessing its own
result self-confirms; un-archived experiments are unreproducible. This loop fixes all three.
