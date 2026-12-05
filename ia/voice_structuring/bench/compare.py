"""Compares scored runs (bench/score.py), the first one being the reference.

    python3 bench/compare.py data/runs/base-q4.score.json data/runs/finetuned-q4.score.json

Prints a Markdown table with every metric side by side, and for each other run the difference of the composite
score with a 95 % interval from a paired bootstrap over the examples both runs answered.
"""

import argparse
import json
import random
import statistics
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
from score import SUMMARY  # noqa: E402

LOWER_IS_BETTER = {"2_notes_with_command_left", "3_invented_word_rate", "3_dropped_word_rate",
                   "3_notes_with_filler_left", "5_facts_on_forbidden_notes", "seconds_mean", "seconds_p90",
                   "completion_tokens_mean", "errors"}


def bootstrap(a, b, rounds=2000, seed=0):
    rng = random.Random(seed)
    diffs = [y - x for x, y in zip(a, b)]
    means = sorted(statistics.mean(rng.choices(diffs, k=len(diffs))) for _ in range(rounds))
    return statistics.mean(diffs), means[int(0.025 * rounds)], means[int(0.975 * rounds)]


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("scores", nargs="+")
    parser.add_argument("--out")
    args = parser.parse_args()
    runs = [json.loads(Path(p).read_text(encoding="utf-8")) for p in args.scores]
    labels = [r["label"] for r in runs]
    lines = ["| metric | " + " | ".join(labels) + " |", "|---|" + "---|" * len(runs)]
    for key in SUMMARY:
        values = [r["overall"].get(key) for r in runs]
        cells = []
        for i, v in enumerate(values):
            cell = "—" if v is None else str(v)
            if i and v is not None and values[0] is not None and isinstance(v, (int, float)):
                delta = v - values[0]
                better = (delta < 0) if key in LOWER_IS_BETTER else (delta > 0)
                cell += f" ({'+' if delta >= 0 else ''}{round(delta, 4)}{' ✓' if better and delta else ''})"
            cells.append(cell)
        lines.append(f"| {key} | " + " | ".join(cells) + " |")
    ref = {s["id"]: s["composite"] for s in runs[0]["examples"]}
    lines.append("")
    for run in runs[1:]:
        other = {s["id"]: s["composite"] for s in run["examples"]}
        common = sorted(set(ref) & set(other))
        if len(common) < 2:
            continue
        mean, low, high = bootstrap([ref[i] for i in common], [other[i] for i in common])
        verdict = "better" if low > 0 else ("worse" if high < 0 else "no clear difference")
        lines.append(f"- {run['label']} vs {runs[0]['label']}: composite {mean:+.2f} points "
                     f"(95 % interval {low:+.2f} to {high:+.2f}, {len(common)} examples): {verdict}")
    # Slices where the difference is largest.
    if len(runs) == 2:
        rows = []
        for name, a in runs[0]["slices"].items():
            b = runs[1]["slices"].get(name)
            if b and a.get("composite") is not None and b.get("composite") is not None:
                rows.append((b["composite"] - a["composite"], name, a["n"], a["composite"], b["composite"]))
        rows.sort()
        lines += ["", "| slice | n | " + labels[0] + " | " + labels[1] + " | Δ |", "|---|---|---|---|---|"]
        lines += [f"| {name} | {n} | {x} | {y} | {d:+.2f} |" for d, name, n, x, y in rows]
    report = "\n".join(lines)
    if args.out:
        Path(args.out).write_text(report + "\n", encoding="utf-8")
    print(report)


if __name__ == "__main__":
    main()
