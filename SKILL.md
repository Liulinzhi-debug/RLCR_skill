---
name: rlcr-loop
description: >
  Set up and run an RLCR (Reproduce–Loop–Critique–Refine) loop where Claude implements + runs the
  experiment + profiles (in the real environment), and Codex independently verifies with full access.
  A Stop-hook drives the loop in one conversation: Claude stops → hook runs Codex verification →
  archives a verdict-gated best (git timeline) → injects the next round. Use for iterative,
  measurement-driven optimization (kernels, configs, algorithms) where each change must be confirmed by
  a reproducible metric, not a single noisy run. The judge metric, correctness gate, and noisy conditions
  are DEFINED PER CAMPAIGN in campaign.conf — the framework itself is metric-agnostic.
---

# RLCR Loop — Claude implements + profiles, Codex verifies, hook-driven

A lean, deterministic loop for **measurement-driven optimization**. It replaces ad-hoc "try a change, eyeball
the number" with a disciplined cycle that **confirms every win with a reproducible metric** and **catches noise
spikes that look like wins**.

## When to use
- You're iterating on something whose effect is measured by a number (throughput, latency, accuracy, memory…)
  and the measurement has **run-to-run noise** that can be mistaken for a real change.
- You want a second, independent reviewer (Codex) to **verify** the implementer's (Claude's) analysis rather
  than trusting a single agent.
- You want each round archived (what changed, the data, the bottleneck) with a **rollback-able git timeline**.

Do NOT use for one-off changes with an obvious, stable result.

## You define the metrics — the loop is metric-agnostic
**Before launching, fill `campaign.conf`** (see `scripts/campaign.conf.example`):
- `EXPERIMENT_CMD` — a command that runs your experiment and writes `<round>/results.json` (schema below).
- `JUDGE_METRIC` + `JUDGE_DIRECTION` (higher/lower is better) — the single number that decides approve.
- `CORRECTNESS_GATE` (optional) — a hard pass/fail (e.g., output unchanged / tests pass). Fail ⇒ revert.
- `NOISY_DEFAULT_REPS` and `NOISY_CELLS` — which measurements are noisy and need an **N-rep median** to count.
- `PROFILE_HINT` — how Claude profiles in YOUR project (the real tools/skills it should invoke).
- `CODEX_MODEL`, `SOURCE_REPOS` (for the per-round SHA manifest).

The framework reads `results.json`, applies your judge + noise rules, and drives the loop. It never assumes a
specific metric (no "tok/s" baked in).

## The loop (one round)
```
Claude (implementer, real env):
  change code → run EXPERIMENT_CMD → results.json
  → PROFILE the worst/relevant cell with the real tools (PROFILE_HINT)
  → write a short round note (what changed + RAW data + its own profiling read) → STOP
    ↓ Stop-hook fires:
Codex (reviewer, FULL ACCESS):
  independently VERIFY Claude's analysis (read its artifacts; re-run / spot-check profiling if it doubts a claim)
  → write the bottleneck verdict + next direction
    ↓ hook archives:
  verdict-gated best update (ONLY on approve) + per-round SHA manifest + git commit (rollback-able timeline)
  → inject "round N+1: attack <bottleneck>" back into the conversation
    ↓ Claude continues the next round … until max rounds.
```

## How to run (set up once, then it self-drives)
```bash
# 0) fill campaign.conf for your project, and write a task file (docs/TASK_TEMPLATE.md)
# 1) start the campaign (creates the time-named dir, registers the Stop-hook, prints round-1 prompt)
bash scripts/campaign_hook_start.sh --conf campaign.conf --task <task_file.md> --rounds N
# 2) open a FRESH agent session (so it loads the just-registered hook) and paste the printed round-1 prompt
# 3) it self-drives N rounds. Monitor: bash scripts/campaign_status.sh
# 4) stop early / clean up: bash scripts/campaign_hook_stop.sh
```

## Non-negotiable principles (see docs/LESSONS.md for the why)
1. **Roles are split.** Claude implements + runs the experiment + profiles (real environment). Codex
   independently **verifies** Claude's analysis (full access to re-run/spot-check). Don't let one agent both
   produce and bless its own result.
2. **Confirm wins with an N-rep median for noisy measurements.** A single high run is noise, not a win — and a
   single low run is noise, not a regression. Noisy cells need ≥N reps (median) before approve OR revert.
3. **Correctness is a hard gate, the metric is the judge.** If you have a correctness check, it gates first
   (fail ⇒ revert); among correct changes, the configured JUDGE_METRIC decides. Secondary metrics are recorded,
   not judged.
4. **Best only moves on approve.** revise/revert never update the cumulative best, so noise can't pollute it.
5. **Archive everything, rollback-able.** Each round = one git commit + a 3-source SHA manifest.
6. **Honest ceilings.** When the bottleneck is outside the editable surface, report it and stop — don't grind
   rounds re-confirming a locked negative result.

Read `docs/METHODOLOGY.md` for the full flow and `docs/LESSONS.md` for the hard-won lessons.
