"""Scores a run (bench/run.py) against the expected notes, task by task.

    python3 bench/score.py --data data/v2/test.jsonl --run data/runs/base-q4.jsonl --out data/runs/base-q4.score.json

Writes the scores (overall, by slice, by example) as JSON and prints a Markdown summary.
The five tasks of the spec, and what measures them:
  1. formatting       structure (block types and nesting, in order), title
  2. command/content  commands left in the text, literal command words kept
  3. cleaning         chrF of the text, invented words, dropped words, fillers and Whisper artefacts left
  4. tags             precision / recall of the tags, exact and by their top level (« cuisine » for « cuisine/recette »)
  5. facts            precision / recall, kind and date of the matched facts, sources really in the transcript
"""

import argparse
import json
import re
import statistics
import sys
from collections import Counter, defaultdict
from difflib import SequenceMatcher
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent.parent))
sys.path.insert(0, str(Path(__file__).resolve().parent))
import validate  # noqa: E402
from run import load_examples  # noqa: E402

WORD = re.compile(r"[^\W\d_][\w'’-]*", re.UNICODE)
DATE = re.compile(r" @(\d{4}-\d{2}-\d{2}(?: \d{2}:\d{2})?)$")
COMMANDS = ["titre de la note", "nouvelle puce", "sous-puce", "sous puce", "à la ligne", "titre 1", "titre un",
            "titre 2", "titre deux", "titre 3", "liste numérotée", "numéro suivant", "point suivant", "fin de la liste",
            "fin de liste", "fin de citation", "ouvrez les guillemets", "fermez les guillemets", "efface la dernière phrase",
            "supprime la dernière phrase", "hashtag", "tag ", "tags ", "note title", "new bullet", "bullet point",
            "sub bullet", "numbered list", "next number", "end quote", "close quote", "new paragraph", "new line",
            "scratch that", "affaire", "to do", "todo", "nouveau paragraphe", "tâche faite", "heading"]
FILLERS = {"euh", "heu", "hum", "bah", "uh", "um", "hmm"}
ARTEFACTS = ["[pause", "[blank_audio]", "amara.org", "merci d'avoir regardé", "sous-titrage", "abonnez-vous",
             "thanks for watching"]


def todo_date(text):
    m = DATE.search(text)
    return m.group(1) if m else None


def flat(blocks, depth=0):
    for block in blocks or []:
        if not isinstance(block, dict):
            continue
        yield str(block.get("type")), depth, str(block.get("text", ""))
        yield from flat(block.get("children"), depth + 1)


def body(note):
    return "\n".join(text for _, _, text in flat(note.get("blocks")))


def words(text):
    return [w.lower().replace("’", "'") for w in WORD.findall(text)]


def sim(a, b):
    return SequenceMatcher(None, a.lower(), b.lower()).ratio() if a or b else 1.0


def chrf(hyp, ref, n=6, beta=2.0):
    """chrF (Popović 2015): character n-gram F-score, spaces ignored, recall weighted twice."""
    hyp, ref = hyp.replace(" ", "").replace("\n", ""), ref.replace(" ", "").replace("\n", "")
    if not ref:
        return 1.0 if not hyp else 0.0
    precisions, recalls = [], []
    for k in range(1, n + 1):
        h = Counter(hyp[i:i + k] for i in range(len(hyp) - k + 1))
        r = Counter(ref[i:i + k] for i in range(len(ref) - k + 1))
        if not h or not r:
            continue
        overlap = sum((h & r).values())
        precisions.append(overlap / sum(h.values()))
        recalls.append(overlap / sum(r.values()))
    if not precisions:
        return 0.0
    p, r = statistics.mean(precisions), statistics.mean(recalls)
    return 0.0 if p + r == 0 else (1 + beta ** 2) * p * r / (beta ** 2 * p + r)


def count(phrase, text):
    return len(re.findall(r"(?<![\w])" + re.escape(phrase.strip()) + r"(?![\w])", text.lower()))


def f1(tp, fp, fn):
    p = tp / (tp + fp) if tp + fp else 1.0
    r = tp / (tp + fn) if tp + fn else 1.0
    return p, r, (2 * p * r / (p + r) if p + r else 0.0)


def match(pred, gold, key, threshold):
    """Greedy one-to-one matching by similarity."""
    pairs, used = [], set()
    for gi, g in enumerate(gold):
        best, best_i = threshold, None
        for pi, p in enumerate(pred):
            if pi in used:
                continue
            s = key(p, g)
            if s >= best:
                best, best_i = s, pi
        if best_i is not None:
            used.add(best_i)
            pairs.append((best_i, gi))
    return pairs


def rules(example, inp, pred):
    if not pred:
        return ["no output"]
    as_list = lambda v, kind=dict: [x for x in v if isinstance(x, kind)] if isinstance(v, list) else []
    return validate.check({"id": example["id"], "input": inp, "output": {
        "title": str(pred.get("title", "")), "blocks": as_list(pred.get("blocks")),
        "tags": as_list(pred.get("tags"), str), "facts": as_list(pred.get("facts"))}}, set())


def score_example(example, row):
    gold, inp = example["output"], example["input"]
    transcript = inp["transcript"]
    pred = row.get("parsed") if row else None
    s = {"id": example["id"], "valid_json": float(isinstance(pred, dict))}
    if not isinstance(pred, dict):
        pred = {}
    # Rules: the validator's checks on the predicted note (types, tags, sources in the transcript…).
    try:
        errors = rules(example, inp, pred)
    except (AttributeError, TypeError, KeyError):
        errors = ["malformed"]
    s["schema_ok"] = float(not errors)

    # 1. Formatting
    s["title_sim"] = sim(str(pred.get("title", "")), gold["title"])
    gold_shape = [f"{t}@{d}" for t, d, _ in flat(gold["blocks"])]
    pred_shape = [f"{t}@{d}" for t, d, _ in flat(pred.get("blocks"))]
    s["structure"] = SequenceMatcher(None, pred_shape, gold_shape).ratio() if gold_shape or pred_shape else 1.0
    s["structure_exact"] = float(pred_shape == gold_shape)
    gold_types, pred_types = Counter(t for t, _, _ in flat(gold["blocks"])), Counter(t for t, _, _ in flat(pred.get("blocks")))
    tp = sum((gold_types & pred_types).values())
    s["block_type_f1"] = f1(tp, sum(pred_types.values()) - tp, sum(gold_types.values()) - tp)[2]

    # 2. Commands and literal command words
    gold_text, pred_text = body(gold).lower(), body(pred).lower()
    leaked = kept = literal = 0
    for phrase in COMMANDS:
        g, p = count(phrase, gold_text), count(phrase, pred_text)
        leaked += max(0, p - g)
        literal += g
        kept += min(p, g)
    s["commands_leaked"] = leaked
    s["literal_total"], s["literal_kept"] = literal, kept

    # 3. Cleaning
    s["chrf"] = chrf(body(pred), body(gold))
    known = set(words(transcript)) | set(words(body(gold))) | set(words(gold["title"]))
    pred_words = [w for w in words(body(pred)) if len(w) >= 4]
    gold_words = [w for w in words(body(gold)) if len(w) >= 4]
    s["invented_rate"] = (sum(w not in known for w in pred_words) / len(pred_words)) if pred_words else 0.0
    pred_set = set(words(body(pred)))
    s["dropped_rate"] = (sum(w not in pred_set for w in gold_words) / len(gold_words)) if gold_words else 0.0
    s["fillers_left"] = sum(1 for w in words(body(pred)) if w in FILLERS) - sum(1 for w in words(body(gold)) if w in FILLERS)
    s["fillers_left"] = max(0, s["fillers_left"])
    s["artefacts_left"] = sum(pred_text.count(a) for a in ARTEFACTS)

    # Task dates
    gold_todos = [(t, txt) for t, _, txt in flat(gold["blocks"]) if t in ("todoItem", "todoDone")]
    pred_todos = [(t, txt) for t, _, txt in flat(pred.get("blocks")) if t in ("todoItem", "todoDone")]
    strip = lambda x: DATE.sub("", x)
    pairs = match(pred_todos, gold_todos, lambda p, g: sim(strip(p[1]), strip(g[1])), 0.5)
    dated = [(pi, gi) for pi, gi in pairs if DATE.search(gold_todos[gi][1])]
    s["dates_total"] = sum(1 for _, txt in gold_todos if DATE.search(txt))
    s["dates_ok"] = sum(1 for pi, gi in dated if todo_date(pred_todos[pi][1]) == todo_date(gold_todos[gi][1]))
    s["dates_invented"] = sum(1 for pi, gi in pairs if DATE.search(pred_todos[pi][1]) and not DATE.search(gold_todos[gi][1]))

    # 4. Tags
    gold_tags = set(gold["tags"])
    pred_tags = set()
    for t in pred.get("tags", []) if isinstance(pred.get("tags"), list) else []:
        if isinstance(t, dict):  # the old {"tag": …} shape, from a model prompted with it
            t = t.get("tag")
        if isinstance(t, str):
            pred_tags.add(t.lstrip("#").strip().lower())
    common = gold_tags & pred_tags
    s["tags_tp"], s["tags_fp"], s["tags_fn"] = len(common), len(pred_tags) - len(common), len(gold_tags) - len(common)
    gold_tops, pred_tops = {t.split("/")[0] for t in gold_tags}, {t.split("/")[0] for t in pred_tags}
    s["tags_top_tp"] = len(gold_tops & pred_tops)
    s["tags_top_fp"], s["tags_top_fn"] = len(pred_tops - gold_tops), len(gold_tops - pred_tops)

    # 5. Facts
    gold_facts = gold["facts"]
    pred_facts = [f for f in pred.get("facts", []) if isinstance(f, dict)] if isinstance(pred.get("facts"), list) else []
    pairs = match(pred_facts, gold_facts, lambda p, g: max(sim(str(p.get("source", "")), g["source"]),
                                                          sim(str(p.get("text", "")), g["text"])), 0.6)
    s["facts_tp"], s["facts_fp"], s["facts_fn"] = len(pairs), len(pred_facts) - len(pairs), len(gold_facts) - len(pairs)
    s["facts_kind_ok"] = sum(pred_facts[p].get("kind") == gold_facts[g]["kind"] for p, g in pairs)
    s["facts_date_ok"] = sum(pred_facts[p].get("date") == gold_facts[g].get("date") for p, g in pairs)
    s["facts_source_exact"] = sum(1 for f in pred_facts if str(f.get("source", "")) and str(f["source"]) in transcript)
    s["facts_on_forbidden"] = len(pred_facts) if (not gold_facts and (
        example["meta"].get("theme") in ("politique", "worldbuilding") or "sensible" in example["meta"].get("cases", []))) else 0

    # Speed
    if row:
        s["seconds"] = row.get("seconds", 0.0)
        s["completion_tokens"] = (row.get("usage") or {}).get("completion_tokens")
        s["error"] = row.get("error")
    s["composite"] = composite(s)
    return s


def composite(s):
    """One number per example (0–100), the mean of the tasks that apply to it."""
    parts = [s["valid_json"], s["structure"], s["chrf"], 1 - min(1.0, s["invented_rate"] * 5),
             1.0 if s["commands_leaked"] == 0 else 0.0]
    if s["literal_total"]:
        parts.append(s["literal_kept"] / s["literal_total"])
    if s["dates_total"]:
        parts.append(s["dates_ok"] / s["dates_total"])
    parts.append(f1(s["tags_tp"], s["tags_fp"], s["tags_fn"])[2])
    if s["facts_tp"] + s["facts_fp"] + s["facts_fn"]:
        parts.append(f1(s["facts_tp"], s["facts_fp"], s["facts_fn"])[2])
    return 100 * statistics.mean(parts)


def aggregate(scores):
    if not scores:
        return {}
    mean = lambda k: statistics.mean(s[k] for s in scores)
    total = lambda k: sum(s[k] for s in scores)
    tags = f1(total("tags_tp"), total("tags_fp"), total("tags_fn"))
    facts = f1(total("facts_tp"), total("facts_fp"), total("facts_fn"))
    pred_facts = total("facts_tp") + total("facts_fp")
    seconds = sorted(s.get("seconds", 0.0) for s in scores if s.get("seconds"))
    tokens = [s["completion_tokens"] for s in scores if s.get("completion_tokens")]
    return {
        "n": len(scores),
        "composite": round(mean("composite"), 2),
        "valid_json": round(mean("valid_json"), 4),
        "schema_ok": round(mean("schema_ok"), 4),
        "1_title_sim": round(mean("title_sim"), 4),
        "1_structure": round(mean("structure"), 4),
        "1_structure_exact": round(mean("structure_exact"), 4),
        "1_block_type_f1": round(mean("block_type_f1"), 4),
        "2_notes_with_command_left": round(statistics.mean(s["commands_leaked"] > 0 for s in scores), 4),
        "2_literal_kept": round(total("literal_kept") / total("literal_total"), 4) if total("literal_total") else None,
        "3_chrf": round(mean("chrf"), 4),
        "3_invented_word_rate": round(mean("invented_rate"), 4),
        "3_dropped_word_rate": round(mean("dropped_rate"), 4),
        "3_notes_with_filler_left": round(statistics.mean(s["fillers_left"] > 0 for s in scores), 4),
        "3_notes_with_artefact_left": round(statistics.mean(s["artefacts_left"] > 0 for s in scores), 4),
        "dates_accuracy": round(total("dates_ok") / total("dates_total"), 4) if total("dates_total") else None,
        "dates_invented": total("dates_invented"),
        "4_tags_precision": round(tags[0], 4), "4_tags_recall": round(tags[1], 4), "4_tags_f1": round(tags[2], 4),
        "4_tags_top_level_f1": round(f1(total("tags_top_tp"), total("tags_top_fp"), total("tags_top_fn"))[2], 4),
        "5_facts_precision": round(facts[0], 4), "5_facts_recall": round(facts[1], 4), "5_facts_f1": round(facts[2], 4),
        "5_facts_kind_ok": round(total("facts_kind_ok") / total("facts_tp"), 4) if total("facts_tp") else None,
        "5_facts_date_ok": round(total("facts_date_ok") / total("facts_tp"), 4) if total("facts_tp") else None,
        "5_facts_source_exact": round(total("facts_source_exact") / pred_facts, 4) if pred_facts else None,
        "5_facts_on_forbidden_notes": total("facts_on_forbidden"),
        "seconds_mean": round(statistics.mean(seconds), 2) if seconds else None,
        "seconds_p90": round(seconds[int(0.9 * (len(seconds) - 1))], 2) if seconds else None,
        "completion_tokens_mean": round(statistics.mean(tokens), 1) if tokens else None,
        "errors": sum(1 for s in scores if s.get("error")),
    }


def slices(examples, scores):
    by = defaultdict(list)
    for ex, s in zip(examples, scores):
        meta = ex.get("meta", {})
        by[f"theme={meta.get('theme')}"].append(s)
        by[f"lang={meta.get('lang')}"].append(s)
        if meta.get("asr"):
            by[f"asr={meta['asr']}"].append(s)
        by["literal" if "contre-exemple-littéral" in meta.get("cases", []) else "no-literal"].append(s)
        if "seen_topic" in meta:
            by["topic=seen" if meta["seen_topic"] else "topic=held-out"].append(s)
    return {k: aggregate(v) for k, v in sorted(by.items())}


SUMMARY = ["composite", "valid_json", "schema_ok", "1_structure", "1_structure_exact", "1_title_sim",
           "2_notes_with_command_left", "2_literal_kept", "3_chrf", "3_invented_word_rate", "3_dropped_word_rate",
           "3_notes_with_filler_left", "dates_accuracy", "4_tags_f1", "4_tags_top_level_f1", "5_facts_precision",
           "5_facts_recall", "5_facts_f1", "5_facts_on_forbidden_notes", "seconds_mean", "seconds_p90",
           "completion_tokens_mean", "errors"]


def markdown(label, overall, by_slice):
    lines = [f"## {label}", "", "| metric | value |", "|---|---|"]
    lines += [f"| {k} | {overall.get(k)} |" for k in SUMMARY]
    lines += ["", "| slice | n | composite | structure | chrF | literal kept | tags F1 | facts F1 |",
              "|---|---|---|---|---|---|---|---|"]
    for name, a in by_slice.items():
        lines.append(f"| {name} | {a['n']} | {a['composite']} | {a['1_structure']} | {a['3_chrf']} | "
                     f"{a['2_literal_kept']} | {a['4_tags_f1']} | {a['5_facts_f1']} |")
    return "\n".join(lines)


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--data", default="data/v2/test.jsonl")
    parser.add_argument("--run", required=True)
    parser.add_argument("--out")
    args = parser.parse_args()
    examples = load_examples(args.data)
    rows = {}
    for line in Path(args.run).open(encoding="utf-8"):
        if line.strip():
            row = json.loads(line)
            rows[row["id"]] = row
    examples = [e for e in examples if e["id"] in rows]
    if not examples:
        sys.exit("no example of the data set in this run")
    scores = [score_example(e, rows[e["id"]]) for e in examples]
    label = next(iter(rows.values())).get("label", Path(args.run).stem)
    overall, by_slice = aggregate(scores), slices(examples, scores)
    out = Path(args.out or str(Path(args.run).with_suffix("")) + ".score.json")
    out.write_text(json.dumps({"label": label, "data": args.data, "overall": overall, "slices": by_slice,
                               "examples": scores}, ensure_ascii=False, indent=1), encoding="utf-8")
    report = markdown(label, overall, by_slice)
    out.with_suffix(".md").write_text(report + "\n", encoding="utf-8")
    print(report)


if __name__ == "__main__":
    main()
