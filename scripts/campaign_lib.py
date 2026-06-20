#!/usr/bin/env python3
"""campaign_lib.py — metric-agnostic verdict/best/median helpers for the RLCR loop.

Operates on a round's results.json (schema in docs/METHODOLOGY.md). Knows nothing about any specific metric —
the judge field/direction/band and the noisy-cell rule are passed in. No hardcoded paths.

Usage:
  campaign_lib.py verdict   <results.json> <baseline.json> <judge_metric> <higher|lower> <band> <primary_cell> <corr_req> <noisy_reps> "<noisy_cells>"
  campaign_lib.py merge-best <results.json> <best.json> <judge_metric> <higher|lower> <round> "<noisy_cells>" <noisy_reps>
  campaign_lib.py summary   <results.json> <judge_metric>
  campaign_lib.py seed-best <best.json> <baseline_json_or_-> <judge_metric>   # init best/baseline from prior data
"""
import json, sys, statistics


def _load(p, d=None):
    try:
        with open(p) as f:
            return json.load(f)
    except Exception:
        return {} if d is None else d


def _median(reps, fallback=None):
    v = [x for x in (reps or []) if isinstance(x, (int, float))]
    return round(statistics.median(v), 6) if v else fallback


def _cell_metric(cell, metric):
    """Median of reps if present (and a 'metric' field for the recorded value), else the metric field."""
    if "reps" in cell and cell["reps"]:
        m = _median([r.get(metric, r) if isinstance(r, dict) else r for r in cell["reps"]])
        if m is not None:
            return m, len([r for r in cell["reps"] if r is not None])
    return cell.get(metric), 1


def _better(a, b, direction, band):
    """Is a better than b by more than band? direction: higher|lower."""
    if a is None or b is None:
        return False
    if direction == "higher":
        return a >= b * (1 + band)
    return a <= b * (1 - band)


def _worse(a, b, direction, band):
    if a is None or b is None:
        return False
    if direction == "higher":
        return a < b * (1 - band)
    return a > b * (1 + band)


def verdict(results_p, baseline_p, metric, direction, band, primary, corr_req, noisy_reps, noisy_cells):
    band = float(band); noisy_reps = int(noisy_reps); corr_req = corr_req in ("1", "true", "True")
    noisy = set((noisy_cells or "").split())
    res = _load(results_p); base = _load(baseline_p).get("cells", {})
    cells = res.get("cells", {})
    out = {"cells": {}, "verdict": "revise", "reasons": []}
    any_regressed = corr_fail = False
    for key, cell in cells.items():
        m, n = _cell_metric(cell, metric)
        prev = base.get(key, {}).get(metric)
        ref = cell.get("reference")
        needs_conf = (key in noisy) and (n < noisy_reps)
        improved = _better(m, prev, direction, band) and not needs_conf
        regressed = _worse(m, prev, direction, band) and not needs_conf
        beats_ref = _better(m, ref, direction, band) if ref is not None else None
        if corr_req and cell.get("correct") is False:
            corr_fail = True
        any_regressed = any_regressed or regressed
        out["cells"][key] = {"metric": m, "n": n, "prev": prev, "reference": ref,
                             "improved": improved, "regressed": regressed, "beats_reference": beats_ref,
                             "needs_confirm": needs_conf}
    prim = out["cells"].get(primary) if primary else None
    prim_improved = prim["improved"] if prim else any(c["improved"] for c in out["cells"].values())
    prim_needs = prim["needs_confirm"] if prim else any(c["needs_confirm"] for c in out["cells"].values())
    has_prev = any(c["prev"] is not None for c in out["cells"].values())
    if corr_fail:
        out["verdict"] = "revert"; out["reasons"].append("correctness gate FAILED")
    elif any_regressed:
        out["verdict"] = "revert"
        out["reasons"].append("regressed (median, confirmed): " +
                              ", ".join(k for k, c in out["cells"].items() if c["regressed"]))
    elif not has_prev:
        out["verdict"] = "approve" if prim_improved else "revise"
        out["reasons"].append("baseline established")
    elif prim_improved:
        out["verdict"] = "approve"; out["reasons"].append("primary improved (confirmed) vs prev")
    elif prim_needs:
        out["verdict"] = "revise"
        out["reasons"].append("looks like a win but a NOISY cell has <reps; re-run with >=%d reps median" % noisy_reps)
    else:
        out["verdict"] = "revise"; out["reasons"].append("within band / no confirmed improvement")
    print(json.dumps(out, ensure_ascii=False))


def merge_best(results_p, best_p, metric, direction, rnd, noisy_cells, noisy_reps):
    """Called ONLY on approve. Monotonic per-cell best update; noisy cells need >=reps."""
    noisy_reps = int(noisy_reps); noisy = set((noisy_cells or "").split())
    res = _load(results_p); best = _load(best_p, {"cells": {}}); cells = best.setdefault("cells", {})
    changed = []
    for key, cell in res.get("cells", {}).items():
        m, n = _cell_metric(cell, metric)
        if m is None:
            continue
        if key in noisy and n < noisy_reps:
            continue
        cur = cells.get(key, {}).get(metric)
        if cur is None or _better(m, cur, direction, 0.0):
            cells[key] = {metric: m, "n": n, "round": rnd, "source": f"round{rnd}"}
            changed.append(key)
    with open(best_p, "w") as f:
        json.dump(best, f, indent=2, ensure_ascii=False)
    print("best updated: " + (", ".join(changed) if changed else "(none)"))


def summary(results_p, metric):
    res = _load(results_p)
    parts = []
    for k, c in res.get("cells", {}).items():
        m, n = _cell_metric(c, metric)
        parts.append(f"{k}={m}(n{n})")
    print(", ".join(parts) if parts else "no cells")


def seed_best(best_p, baseline_src, metric):
    """Initialize best.json (empty) and optionally a baseline.json from prior data (JSON with cells)."""
    with open(best_p, "w") as f:
        json.dump({"cells": {}, "_note": "monotonic; updated only on approve"}, f, indent=2)
    print("seeded empty best.json")


if __name__ == "__main__":
    cmd = sys.argv[1]
    if cmd == "verdict":
        verdict(*sys.argv[2:11])
    elif cmd == "merge-best":
        merge_best(*sys.argv[2:9])
    elif cmd == "summary":
        summary(sys.argv[2], sys.argv[3])
    elif cmd == "seed-best":
        seed_best(sys.argv[2], sys.argv[3], sys.argv[4])
    else:
        sys.exit(f"unknown cmd: {cmd}")
