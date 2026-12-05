#!/usr/bin/env python3
"""Checks a file of voice-structuring examples (FORMAT.md) and writes a readable Markdown view.

    python3 validate.py examples/seed_v0.json            # checks, writes examples/seed_v0.md
    python3 validate.py examples/seed_v0.json --no-render

Standard library only. Exit status 1 when an example breaks a rule.
"""

import datetime as dt
import json
import re
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
from gen.content.tags import TAG_UNIVERSE  # noqa: E402

BLOCK_TYPES = {
    "heading1", "heading2", "heading3", "paragraph", "listItem", "numberedItem",
    "todoItem", "todoDone", "quote", "code",
}
FACT_KINDS = {"person", "event", "place", "preference", "commitment"}
PAUSE = re.compile(r"\[pause (\d+\.\d)s\]")
TODO_DATE = re.compile(r" @(\d{4}-\d{2}-\d{2})( \d{2}:\d{2})?$")
TAG = re.compile(r"^[^\s#A-Z]+(/[^\s#A-Z]+)*$")
LEAKS = ("[pause", "[BLANK_AUDIO]", "Amara.org", "Tag ", "Hashtag ")
MAX_TAGS = 3


def check_date(value, errors, where, month_ok=False):
    try:
        if month_ok and re.fullmatch(r"\d{4}-\d{2}", value):
            dt.date.fromisoformat(value + "-01")
        else:
            dt.date.fromisoformat(value)
    except (TypeError, ValueError):
        errors.append(f"{where}: bad date {value!r}")


def walk(blocks, errors, where, depth=0):
    count = 0
    for i, block in enumerate(blocks):
        here = f"{where}[{i}]"
        if block.get("type") not in BLOCK_TYPES:
            errors.append(f"{here}: unknown type {block.get('type')!r}")
        text = block.get("text", "")
        if not isinstance(text, str) or not text.strip():
            errors.append(f"{here}: empty text")
            continue
        if "\n" in text:
            errors.append(f"{here}: text on several lines")
        for leak in LEAKS:
            if leak in text:
                errors.append(f"{here}: {leak!r} left in the text")
        dated = TODO_DATE.search(text)
        if "@" in text and block["type"] in ("todoItem", "todoDone"):
            if not dated:
                errors.append(f"{here}: '@' must end the to-do as ' @YYYY-MM-DD[ HH:MM]'")
            else:
                check_date(dated.group(1), errors, here)
        elif dated:
            errors.append(f"{here}: a date '@…' outside a to-do")
        count += 1
        children = block.get("children")
        if children is not None:
            if not isinstance(children, list) or not children:
                errors.append(f"{here}: children must be a non-empty list")
            else:
                count += walk(children, errors, here + ".children", depth + 1)
    return count


def is_new_tag(name):
    """A tag outside the fixed taxonomy (a world's tag `worldbuilding/<name>` is not new)."""
    return name not in TAG_UNIVERSE and not name.startswith("worldbuilding/")


def check(example, seen):
    errors = []
    ident = example.get("id", "?")
    if ident in seen:
        errors.append("duplicate id")
    seen.add(ident)
    inp, out = example.get("input", {}), example.get("output", {})
    recorded = inp.get("recorded_at", "")
    try:
        dt.datetime.strptime(recorded, "%Y-%m-%dT%H:%M")
    except ValueError:
        errors.append(f"recorded_at: bad value {recorded!r}")
    transcript = inp.get("transcript", "")
    if not transcript:
        errors.append("empty transcript")
    for gap in PAUSE.findall(transcript):
        if float(gap) < 0.8:
            errors.append(f"pause of {gap}s, below the 0.8 s threshold")
    if re.search(r"\[pause(?! \d+\.\ds\])", transcript):
        errors.append("malformed pause marker")
    if "tags" in inp:
        errors.append("input tags: the model deduces the tags, the input has none")

    if not out.get("title", "").strip():
        errors.append("empty title")
    walk(out.get("blocks", []), errors, "blocks")
    if not out.get("blocks"):
        errors.append("no blocks")

    tags = out.get("tags", [])
    if len(tags) > MAX_TAGS:
        errors.append(f"more than {MAX_TAGS} tags")
    new = 0
    for name in tags:
        if not isinstance(name, str) or not TAG.match(name):
            errors.append(f"tag {name!r}: a string, lower case, no space, no '#'")
            continue
        new += is_new_tag(name)
    if len(set(map(str, tags))) != len(tags):
        errors.append("duplicate tag")
    if new > 1:
        errors.append("more than one new tag")

    for i, fact in enumerate(out.get("facts", [])):
        where = f"facts[{i}]"
        if fact.get("kind") not in FACT_KINDS:
            errors.append(f"{where}: unknown kind {fact.get('kind')!r}")
        if not fact.get("text", "").strip():
            errors.append(f"{where}: empty text")
        source = fact.get("source", "")
        if not source or source not in transcript:
            errors.append(f"{where}: source is not an exact part of the transcript: {source!r}")
        if "date" in fact:
            check_date(fact["date"], errors, where, month_ok=True)
    return errors


def render_blocks(blocks, lines, depth=0, number=None):
    number = [0] if number is None else number
    for block in blocks:
        pad = "    " * depth
        kind, text = block["type"], block["text"]
        if kind != "numberedItem":
            number[0] = 0
        if kind.startswith("heading"):
            lines.append(f"\n{'#' * (int(kind[-1]) + 1)} {text}\n")
        elif kind == "listItem":
            lines.append(f"{pad}- {text}")
        elif kind == "numberedItem":
            number[0] += 1
            lines.append(f"{pad}{number[0]}. {text}")
        elif kind in ("todoItem", "todoDone"):
            lines.append(f"{pad}- [{'x' if kind == 'todoDone' else ' '}] {text}")
        elif kind == "quote":
            lines.append(f"{pad}> {text}")
        elif kind == "code":
            lines.append(f"{pad}`{text}`")
        else:
            lines.append(f"{pad}{text}" if depth else f"\n{text}\n")
        if block.get("children"):
            render_blocks(block["children"], lines, depth + 1)


def render(data, path):
    lines = [f"# Exemples {data.get('format', '')} — vue de relecture", ""]
    for ex in data["examples"]:
        inp, out, meta = ex["input"], ex["output"], ex.get("meta", {})
        lines += ["---", "", f"## {ex['id']} · {meta.get('theme', '')} · {meta.get('lang', '')}", "",
                  f"*Cas : {', '.join(meta.get('cases', []))}*  "]
        if meta.get("notes"):
            lines.append(f"*{meta['notes']}*")
        lines += ["",
                  f"**Enregistré le** {inp['recorded_at'].replace('T', ' à ')}"
                  + (f" · bruit {meta['asr']}" if meta.get("asr") else ""), ""]
        lines += [
                  "**Transcript**", "", f"> {inp['transcript']}", "",
                  "**Note produite**", "", f"# {out['title']}", ""]
        render_blocks(out["blocks"], lines)
        tags = [f"#{t}" + (" (nouveau)" if is_new_tag(t) else "") for t in out["tags"]]
        lines += ["", f"**Tags :** {' '.join(tags) or '—'}", ""]
        if out["facts"]:
            lines.append("**Faits**")
            lines.append("")
            for f in out["facts"]:
                date = f" ({f['date']})" if "date" in f else ""
                lines.append(f"- `{f['kind']}` {f['text']}{date} ← « {f['source']} »")
            lines.append("")
        else:
            lines += ["**Faits :** aucun", ""]
    text = "\n".join(lines)
    path.write_text(re.sub(r"\n{3,}", "\n\n", text) + "\n", encoding="utf-8")


def stats(examples):
    ins = [len(e["input"]["transcript"]) for e in examples]
    outs = [len(json.dumps(e["output"], ensure_ascii=False, separators=(",", ":"))) for e in examples]
    cases = {}
    for e in examples:
        for c in e.get("meta", {}).get("cases", []):
            cases[c] = cases.get(c, 0) + 1
    literal = sum("contre-exemple-littéral" in e.get("meta", {}).get("cases", []) for e in examples)
    print(f"{len(examples)} examples · transcript {min(ins)}–{max(ins)} chars (mean {sum(ins) // len(ins)})"
          f" · output JSON {min(outs)}–{max(outs)} chars (mean {sum(outs) // len(outs)})")
    print(f"literal counterexamples: {literal}/{len(examples)} · facts: "
          f"{sum(len(e['output']['facts']) for e in examples)}")
    print("cases: " + ", ".join(f"{k} {v}" for k, v in sorted(cases.items(), key=lambda kv: -kv[1])))


def main(argv):
    path = Path(argv[1])
    if path.suffix == ".jsonl":
        data = {"format": path.stem,
                "examples": [json.loads(line) for line in path.open(encoding="utf-8") if line.strip()]}
    else:
        data = json.loads(path.read_text(encoding="utf-8"))
    failed, seen = False, set()
    for ex in data["examples"]:
        for error in check(ex, seen):
            failed = True
            print(f"{ex.get('id', '?')}: {error}")
    stats(data["examples"])
    if "--no-render" not in argv:
        target = path.with_suffix(".md")
        render(data, target)
        print(f"wrote {target}")
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
