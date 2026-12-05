"""Generates the synthetic examples.

    cd ia/voice_structuring
    python3 -m gen.generate --train 6000 --test 500 --out data/v2

Writes train.jsonl and test.jsonl (one example per line, the format of FORMAT.md, with meta), train_chat.jsonl
(the chat messages for fine-tuning, the prompt of prompt.py) and stats.json. The test set uses held-out
topics, dishes, names and literal sentences (builders.held_out), and its own seed.
"""

import argparse
import datetime as dt
import json
import random
import sys
from collections import Counter
from pathlib import Path

HERE = Path(__file__).resolve().parent.parent
sys.path.insert(0, str(HERE))

import prompt  # noqa: E402
import validate  # noqa: E402
from gen import builders  # noqa: E402
from gen.content.tags import TAG_UNIVERSE  # noqa: E402
from gen import render  # noqa: E402
from gen.content import books, perso, world  # noqa: E402
from gen.noise import TECH_MISHEARD  # noqa: E402
from gen.render import Ctx, Renderer, cap, hear, strip_end, tags_said  # noqa: E402

NAMES = set(perso.PEOPLE + perso.PEOPLE_EN + perso.LAST + perso.CITIES + books.FIRST_NAMES + books.LAST_NAMES
            + world.PEOPLE + list(TECH_MISHEARD) + ["Paris", "Immich", "Whisper", "Git", "Montaigne", "Apple"])

THEMES = {"tech": 19, "politique": 10, "société": 14, "cuisine": 15, "lecture": 12, "worldbuilding": 10, "perso": 20}
EN_SHARE = {"tech": 0.25, "politique": 0.15, "société": 0.25, "cuisine": 0.2, "lecture": 0.25, "worldbuilding": 0.2,
            "perso": 0.2}


def recorded_at(rng):
    day = dt.date(2026, 6, 1) + dt.timedelta(days=rng.randint(0, 400))
    hour = rng.choices(range(7, 24), weights=[3, 5, 5, 4, 4, 5, 4, 3, 3, 4, 5, 6, 6, 6, 5, 4, 2])[0]
    return dt.datetime(day.year, day.month, day.day, hour, rng.randint(0, 59))


def build(rng, split):
    theme = rng.choices(list(THEMES), weights=list(THEMES.values()))[0]
    lang = "en" if rng.random() < EN_SHARE[theme] else "fr"
    recorded = recorded_at(rng)
    if theme in ("tech", "politique", "société"):
        plan = builders.build_topic(rng, recorded, lang, split, theme)
    elif theme == "cuisine":
        plan = builders.build_recipe(rng, recorded, lang, split)
    elif theme == "lecture":
        plan = builders.build_book(rng, recorded, lang, split)
    elif theme == "worldbuilding":
        plan = builders.build_world(rng, recorded, lang, split)
    else:
        plan = builders.build_perso(rng, recorded, lang, split)
    if lang == "en":
        cmd_lang = "fr" if rng.random() < 0.5 else "en"
    else:
        cmd_lang = "en" if rng.random() < 0.04 else "fr"
    render.PROPER_NOUNS.clear()
    render.PROPER_NOUNS.update(NAMES, getattr(plan, "proper", []))
    ctx = Ctx(rng, recorded, lang, cmd_lang, plan)
    renderer = Renderer(ctx)
    title, title_mode = renderer.render(plan)
    tags = tags_said(ctx, plan, renderer)
    transcript, sources = hear(ctx, renderer)
    title = cap(strip_end(title))
    blocks = renderer.blocks
    if plan.world:
        # With no list of the user's tags, a world's name stays as Whisper heard it, unless spelled.
        transcript = transcript.replace("⟦W⟧", plan.world["heard"])
        title = title.replace("⟦W⟧", plan.world["heard"])
    facts = []
    for fact, utt in renderer.facts:
        facts.append(dict(fact, source=sources[id(utt)].strip()))
    mixed = "mélange-fr-en" in ctx.cases
    if lang == cmd_lang:
        label = "fr+en" if mixed else lang
    else:
        label = f"{lang}+commandes-{cmd_lang}"
    if title_mode == "none":
        ctx.cases.add("titre-implicite")
    if not ctx.pauses:
        ctx.cases.add("sans-pause")
    return {
        "meta": {"theme": plan.theme, "lang": label, "topic": plan.topic, "split": split, "asr": ctx.level,
                 "title": title_mode, "cases": sorted(ctx.cases)},
        "input": {"recorded_at": recorded.strftime("%Y-%m-%dT%H:%M"), "transcript": transcript},
        "output": {"title": title, "blocks": blocks, "tags": tags, "facts": facts},
    }


def generate(n, split, seed, start_id):
    rng = random.Random(seed)
    out, seen, rejected = [], set(), Counter()
    ids = set()
    while len(out) < n:
        example = build(rng, split)
        transcript = example["input"]["transcript"]
        if transcript in seen:
            rejected["duplicate"] += 1
            continue
        example["id"] = f"{split}-{start_id + len(out):05d}"
        errors = validate.check(example, ids)
        if errors:
            rejected[errors[0].split(":")[0]] += 1
            if rejected.total() < 20:
                print(f"rejected: {errors} :: {transcript[:120]}", file=sys.stderr)
            continue
        seen.add(transcript)
        out.append(example)
    return out, rejected


def write_jsonl(path, rows):
    with open(path, "w", encoding="utf-8") as f:
        for row in rows:
            f.write(json.dumps(row, ensure_ascii=False) + "\n")


def describe(rows):
    themes = Counter(r["meta"]["theme"] for r in rows)
    langs = Counter(r["meta"]["lang"] for r in rows)
    cases = Counter(c for r in rows for c in r["meta"]["cases"])
    chars_in = [len(r["input"]["transcript"]) for r in rows]
    chars_out = [len(prompt.assistant_message(r["output"])) for r in rows]
    return {
        "n": len(rows), "themes": dict(themes), "langs": dict(langs), "cases": dict(cases.most_common()),
        "literal_share": round(cases["contre-exemple-littéral"] / len(rows), 3),
        "with_facts": sum(bool(r["output"]["facts"]) for r in rows),
        "transcript_chars": {"min": min(chars_in), "mean": sum(chars_in) // len(rows), "max": max(chars_in)},
        "output_chars": {"min": min(chars_out), "mean": sum(chars_out) // len(rows), "max": max(chars_out)},
        "topics": len({r["meta"]["topic"] for r in rows}),
    }


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--train", type=int, default=6000)
    parser.add_argument("--test", type=int, default=500)
    parser.add_argument("--seed", type=int, default=1)
    parser.add_argument("--out", default="data/v2")
    args = parser.parse_args()
    out = Path(args.out)
    out.mkdir(parents=True, exist_ok=True)
    train, rejected_train = generate(args.train, "train", args.seed, 0)
    test, rejected_test = generate(args.test, "test", args.seed + 1000, 0)
    train_transcripts = {r["input"]["transcript"] for r in train}
    test = [r for r in test if r["input"]["transcript"] not in train_transcripts]
    train_topics = {r["meta"]["topic"] for r in train}
    for r in test:
        # Generated notes (perso, world) share a topic label but not their names: only fixed topics count.
        r["meta"]["seen_topic"] = r["meta"]["topic"] in train_topics and not r["meta"]["topic"].startswith(("perso-", "world-"))
    write_jsonl(out / "train.jsonl", train)
    write_jsonl(out / "test.jsonl", test)
    write_jsonl(out / "train_chat.jsonl", [{"messages": prompt.messages(r["input"], r["output"])} for r in train])
    stats = {"train": describe(train), "test": describe(test), "rejected": {"train": dict(rejected_train),
                                                                          "test": dict(rejected_test)}}
    (out / "stats.json").write_text(json.dumps(stats, ensure_ascii=False, indent=2), encoding="utf-8")
    print(json.dumps(stats, ensure_ascii=False, indent=2))


if __name__ == "__main__":
    main()
