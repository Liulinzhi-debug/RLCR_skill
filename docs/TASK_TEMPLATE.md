# Task (fill this — the human contract for one campaign)

> Copy/rename, fill in, pass via `--task`. This is frozen at campaign start. Metrics/judge live in campaign.conf,
> NOT here — keep this about the goal, the allowed change surface, and the per-round hypothesis.

## Goal (one line)
<what you want to improve, and against what reference. e.g. "reduce X on configs A/B without breaking correctness">

## Allowed change surface (single surface per campaign)
- files/modules the implementer may edit: <...>
- forbidden: <skill files, baselines, anything out of the surface, cross-surface mixing>

## Per-round hypothesis (optional; or let the implementer choose from the bottleneck)
- round 1: <a concrete first lever>
- later: read the previous round's Codex bottleneck and attack it.

## Notes
- Judge metric / correctness gate / noisy cells are in campaign.conf (the framework reads them).
- Profiling is done by the implementer in the real environment; Codex verifies.
- If profiling converges on "the bottleneck is outside this surface", say so and stop — that's a valid result.
