# LESSONS — hard-won, the reason every rule exists

These are generic principles distilled from running the loop on a real optimization campaign. Internalize them;
they are the difference between "iterating productively" and "chasing noise for days".

## 1. Measurement noise can be bigger than the signal — median, or you're fooling yourself
Many measurements (anything with concurrent batching, dynamic scheduling, JIT warmup, thermal drift) are
**non-deterministic run-to-run** even at fixed inputs. Observed spread of **±10-15%** is common.

- A single high run that "beats the baseline" is very often **a noise spike, not a real win**.
- Symmetrically, a single low run is **noise, not a regression** — it will trigger a false revert.
- **Fix: for noisy conditions, require an N-rep median (N≥3) before you call EITHER improved or regressed.**
  Below N reps, a noisy cell is "can't tell" — neither approve nor revert.
- **How to know it's noise vs real**: pin the deterministic baseline. (In our case: batch size 1, a single
  request, gave bit-identical results across reps; batch>1 drifted — proving the noise was the *scheduler*, not
  the kernel.) Find your project's deterministic floor and measure the spread above it.

> Real example of the trap: a change was APPROVED on a single run showing "+12%, ties the competitor". An
> independent 3-rep median reproduction showed the true value was ~11% lower — it **lost**. The "win" was one
> high draw. The whole approve pipeline was silently corrupted by n=1.

## 2. Independent reproduction catches fake wins
The implementer is motivated to see its change work. **A second agent (Codex) with full access, re-running the
measurement independently, catches inflated/empty claims** — including "I profiled it" when the profiling
artifacts are actually empty. Verification is not optional politeness; it's how you avoid banking noise.

## 3. Split the roles cleanly
- **Implementer (Claude)**: changes code, runs the experiment, **and profiles in the REAL environment** (its
  own session has real GPU/tool access — no sandbox). Reports *what it changed + raw data + its own read*.
- **Reviewer (Codex)**: has **full access** to independently verify — re-run the experiment, re-profile, check
  the artifacts are real. Writes the final bottleneck verdict + next direction.
- Why: a single agent that both produces and blesses its result self-confirms. Two roles + adversarial
  verification is the cheapest insurance against wishful results.
- Pitfall: a reviewer running heavy work inside a **restricted sandbox** can deadlock (e.g., GPU/network
  isolation prevents a server from starting, and it waits forever). Either give the reviewer full access for
  spot-checks, or have the implementer (real env) do the heavy run and the reviewer only analyze the artifacts.

## 4. One judge metric; everything else is recorded, not judged
Pick ONE metric as the judge (the thing you're optimizing). Record the rest (secondary throughput, a proxy like
"acceptance rate", memory, latency) for *diagnosis* — they explain *why* the judge moved — but **never let a
secondary metric override the judge**. Classic failure: optimizing a proxy (e.g., raising "acceptance") while
the real metric (throughput) drops. If the proxy rises but the judge falls, the change failed.

## 5. The best only moves on approve; noise can't pollute it
revise/revert rounds must NOT update the cumulative best or the approved-config set. Otherwise a noisy high draw
gets banked as "best" and every later round compares against an unreachable number. Best is monotonic and only
advances on a *confirmed* (median, correct) win.

## 6. Cumulative gains must actually stack
If you approve win A then win B, B must be measured **with A still on**. Persist the approved set (a flags/config
file) and auto-apply it to every run, so gains compound and the baseline reflects the real accumulated best —
not the implementer remembering to re-enable things.

## 7. Archive for rollback: each round = one commit + a source manifest
Keep a git timeline of the campaign (one commit per round, tagged with the verdict) AND a per-round manifest
locking the SHA of every source repo involved. Then "go back to round 4's state" is exact — both the docs/best
AND the code. Single-run, un-archived experiments are unreproducible by next week.

## 8. Don't fight the harness mid-loop
If your loop tooling tracks a "plan/spec file" and forbids editing it mid-run, **don't edit it mid-run** — it
will block or revert you. Put evolving rules/contracts in a *mutable* layer, keep the tracked plan stable.

## 9. Honest ceilings beat infinite grinding
When repeated rounds + independent profiling **converge** on "the bottleneck is outside the editable surface"
(e.g., it's a library/model kernel you're not allowed to touch, or it's structural/mathematical), that is a
**result**: report it and stop. Burning more rounds re-confirming a locked negative — especially on a contended
machine — is waste. A rigorous negative ("X is verified-impossible under constraint Y, here's the evidence") is
a deliverable.

## 10. Small/biased samples ≠ noise — different fix
Two distinct problems, two fixes:
- **Variance (run-to-run jitter)** → average it down with **repeats/median** (and/or a longer measurement
  window so more steps are averaged).
- **Bias (the few test inputs aren't representative)** → use **more/rotated inputs**. Repeats with the *same*
  inputs do NOT fix bias.
Note: a *paired ratio* (your change vs a baseline on the *same* inputs) is robust to input bias — the bias
cancels. Absolute numbers are not. Judge ratios when you can.
