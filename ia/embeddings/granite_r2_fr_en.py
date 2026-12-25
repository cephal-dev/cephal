"""Builds the app's semantic model: granite-embedding-97m-multilingual-r2 with
a vocabulary cut to the pieces French and English use.

Why: the model knows 180 000 pieces of 200 languages; their table is 71 % of
its weights (138 MB of 195 in bfloat16). A piece that is kept keeps its vector.

The tokenizer is a byte-level BPE (from GPT-OSS). A merge makes a piece, and
the merges come in the order of the ids of the pieces they make: the vocabulary
alone says how a word is split. So a word is split as by the full model when
its pieces are kept, **and every piece they were merged from**: these are kept
too. Taking other merges away changes nothing for that word, since they never
happened in it. Any other text is split into smaller pieces, single bytes at
worst (control characters have no piece and are left out, as in the full model).

What is kept:
  - the bytes, and the start, end and padding pieces;
  - every piece seen at least --min-count times in the corpus (French and
    English Wikipedia, one shard each, held out of the measure sets), and the
    same word in small letters, in capitals, with a capital, after a space or
    not: an encyclopedia never says "bonjour", nor writes "iphone";
  - the pieces of ASCII signs alone (code, formulas);
  - every piece that is one character, with or without a space before, below
    the CJK blocks (U+2E80), and the emoji;
  - what all these are merged from.

Every table of weights is then rounded to 8 bits, one scale per row, which
halves the download. The output folder holds two models with the same values:
  - `app/`, what the app downloads: `model.safetensors`, where a table `x` is
    signed bytes and `x.scale` a float32 per row, and `tokenizer.json`;
  - the folder itself, a sentence-transformers model with these values in
    float32, for the reference vectors and the measure.

Usage (the venv of multilingual_bench.py):
  python -I granite_r2_fr_en.py --out <folder> [--min-count 3] [--articles 60000]
"""

from __future__ import annotations

import argparse
import collections
import json
import os
import shutil

import pyarrow.parquet as pq
from huggingface_hub import hf_hub_download
from safetensors import safe_open
from safetensors.torch import save_file
from tokenizers import Tokenizer

REPO = "ibm-granite/granite-embedding-97m-multilingual-r2"
REVISION = "d0638e6c9b1f30388df3fd3187951b547c422883"
WIKI = "wikimedia/wikipedia"
SHARDS = [
    "20231101.fr/train-00008-of-00017.parquet",
    "20231101.en/train-00009-of-00041.parquet",
]
START, PAD, END = "<|startoftext|>", "<|endoftext|>", "<|return|>"


def _file(name: str) -> str:
    return hf_hub_download(REPO, name, revision=REVISION)


def corpus(articles: int, chars: int = 4000):
    for shard in SHARDS:
        table = pq.read_table(hf_hub_download(WIKI, shard, repo_type="dataset"), columns=["text"])
        texts = table.column("text").to_pylist()[:articles]
        print(f"{shard}: {len(texts)} articles", flush=True)
        for t in texts:
            yield t[:chars]


def byte_of_char() -> dict[str, int]:
    """GPT-2's printable character for each byte, as the vocabulary writes them."""
    shown = [*range(33, 127), *range(161, 173), *range(174, 256)]
    chars = {chr(b): b for b in shown}
    hidden = [b for b in range(256) if b not in set(shown)]
    return chars | {chr(256 + i): b for i, b in enumerate(hidden)}


def single_char(piece: str, byte_of: dict[str, int]) -> bool:
    try:
        text = bytes(byte_of[c] for c in piece).decode("utf-8")
    except (KeyError, UnicodeDecodeError):
        return False
    body = text[1:] if text.startswith(" ") and len(text) > 1 else text
    return len(body) == 1 and (ord(body) < 0x2E80 or 0x1F000 <= ord(body) <= 0x1FAFF)


def variants(piece: str, byte_of: dict[str, int], char_of: dict[int, str]) -> set[str]:
    """[piece] in the other cases, after a space or not, when it is a word."""
    try:
        text = bytes(byte_of[c] for c in piece).decode("utf-8").removeprefix(" ")
    except (KeyError, UnicodeDecodeError):
        return set()
    if not text.isalpha():
        return set()
    forms = {text, text.lower(), text.upper(), text.capitalize()}
    return {"".join(char_of[b] for b in (space + f).encode("utf-8")) for f in forms for space in ("", " ")}


def ascii_signs(piece: str) -> bool:
    body = piece.replace("Ġ", "")
    return all(33 <= ord(c) < 127 and not c.isalnum() for c in body)


def quantize(t):
    """[t] in signed bytes, and the scale of each row."""
    import torch

    t = t.float()
    scale = t.abs().amax(dim=1).clamp(min=1e-12) / 127
    return torch.round(t / scale[:, None]).to(torch.int8), scale


def merged_from(piece: str, vocab: dict[str, int]) -> set[str]:
    """Every piece made on the way to [piece], from its bytes."""
    parts, made = list(piece), set(piece)
    while len(parts) > 1:
        best = min(
            (
                (vocab[a + b], vocab[a], i)
                for i, (a, b) in enumerate(zip(parts, parts[1:]))
                if a + b in vocab
            ),
            default=None,
        )
        if best is None:
            break
        i = best[2]
        parts[i : i + 2] = [parts[i] + parts[i + 1]]
        made.add(parts[i])
    return made


def count(tok: Tokenizer, articles: int) -> collections.Counter:
    counts: collections.Counter = collections.Counter()
    batch: list[str] = []

    def flush():
        for e in tok.encode_batch(batch, add_special_tokens=False):
            counts.update(e.ids)
        batch.clear()

    for text in corpus(articles):
        batch.append(text)
        if len(batch) == 2000:
            flush()
    flush()
    return counts


def build(out: str, min_count: int, articles: int) -> None:
    original = json.load(open(_file("tokenizer.json"), encoding="utf-8"))
    vocab: dict[str, int] = original["model"]["vocab"]
    merges = original["model"]["merges"]
    made = [vocab[a + b] for a, b in merges]
    if made != sorted(made):
        raise SystemExit("the merges are not in the order of the pieces they make")

    tok = Tokenizer.from_file(_file("tokenizer.json"))
    tok.no_truncation()
    tok.no_padding()
    counts = count(tok, articles)

    byte_of = byte_of_char()
    char_of = {b: c for c, b in byte_of.items()}
    keep = set(byte_of)
    for piece, i in vocab.items():
        if counts[i] >= min_count:
            keep.add(piece)
            keep |= variants(piece, byte_of, char_of) & vocab.keys()
        elif single_char(piece, byte_of) or ascii_signs(piece):
            keep.add(piece)
    seen = len(keep)
    for piece in list(keep):
        keep |= merged_from(piece, vocab)
    pieces = sorted((p for p in keep if p in vocab), key=vocab.get)
    added = {t["content"]: t for t in original["added_tokens"]}
    specials = [START, PAD, END]
    rows = [vocab[p] for p in pieces] + [added[s]["id"] for s in specials]
    print(f"kept {len(rows)} of 180000 pieces ({len(keep) - seen} only merged on the way)", flush=True)

    app = os.path.join(out, "app")
    os.makedirs(app, exist_ok=True)

    # The tokenizer: the same pipeline, the kept pieces in their old order.
    new_id = {s: len(pieces) + i for i, s in enumerate(specials)}
    cut = dict(original)
    cut["model"] = dict(original["model"])
    cut["model"]["vocab"] = {p: i for i, p in enumerate(pieces)}
    cut["model"]["merges"] = [m for m in merges if m[0] in keep and m[1] in keep and m[0] + m[1] in keep]
    cut["added_tokens"] = [dict(added[s], id=new_id[s]) for s in specials]
    cut["truncation"] = None
    cut["padding"] = dict(original["padding"], pad_id=new_id[PAD])
    post = json.loads(json.dumps(original["post_processor"]))
    for name, special in post["special_tokens"].items():
        special["ids"] = [new_id[name]]
    cut["post_processor"] = post
    with open(os.path.join(out, "tokenizer.json"), "w", encoding="utf-8") as f:
        json.dump(cut, f, ensure_ascii=False, separators=(",", ":"))
    shutil.copy(os.path.join(out, "tokenizer.json"), app)

    # The weights: the kept rows of the piece table, rounded to 8 bits.
    import torch

    tensors, packed = {}, {}
    with safe_open(_file("model.safetensors"), "pt") as f:
        for name in f.keys():
            t = f.get_tensor(name)
            if name == "embeddings.tok_embeddings.weight":
                t = t[torch.tensor(rows)].contiguous()
            if t.dim() == 2:
                q, scale = quantize(t)
                packed[name], packed[f"{name}.scale"] = q, scale
                t = q.float() * scale[:, None]
            else:
                packed[name] = t
            tensors[name] = t.float().contiguous()
    save_file(tensors, os.path.join(out, "model.safetensors"), metadata={"format": "pt"})
    save_file(packed, os.path.join(app, "model.safetensors"), metadata={"format": "pt"})

    config = json.load(open(_file("config.json")))
    config["vocab_size"] = len(rows)
    config["bos_token_id"] = config["cls_token_id"] = new_id[START]
    config["eos_token_id"] = config["sep_token_id"] = new_id[END]
    config["pad_token_id"] = new_id[PAD]
    config["dtype"] = "float32"
    with open(os.path.join(out, "config.json"), "w") as f:
        json.dump(config, f, indent=2)

    settings = json.load(open(_file("tokenizer_config.json")))
    settings["added_tokens_decoder"] = {
        str(new_id[s]): settings["added_tokens_decoder"][str(added[s]["id"])] for s in specials
    }
    with open(os.path.join(out, "tokenizer_config.json"), "w") as f:
        json.dump(settings, f, indent=2)
    for name in ["modules.json", "sentence_bert_config.json", "special_tokens_map.json"]:
        shutil.copy(_file(name), os.path.join(out, name))
    os.makedirs(os.path.join(out, "1_Pooling"), exist_ok=True)
    shutil.copy(_file("1_Pooling/config.json"), os.path.join(out, "1_Pooling", "config.json"))

    with open(os.path.join(app, "README.md"), "w") as f:
        f.write(
            "---\nlicense: apache-2.0\nlanguage:\n  - fr\n  - en\n"
            f"base_model: {REPO}\npipeline_tag: feature-extraction\n---\n\n"
            "# granite-embedding-97m-multilingual-r2, French and English pieces\n\n"
            f"Made by Cephal from [{REPO}](https://huggingface.co/{REPO}) at commit `{REVISION}` "
            "(IBM, Apache License 2.0), by `ia/embeddings/granite_r2_fr_en.py` of "
            "https://github.com/cephal-dev/cephal.\n\n"
            "Changes:\n\n"
            f"- the vocabulary is cut to {len(rows)} of its 180000 pieces (the pieces seen at least "
            f"{min_count} times in a shard of French and of English Wikipedia and the same words in "
            "other cases, the pieces of one character below U+2E80 and the emoji, those of ASCII "
            "signs, the bytes, what these are merged from, and the start, end and padding "
            "pieces), and the piece table to the same rows;\n"
            "- every table of weights is rounded to signed bytes, with one scale per row "
            "(`<name>.scale`): libraries that expect the original layout do not read this file.\n\n"
            "The tokenizer is derived from the GPT-OSS tokenizer (OpenAI, Apache License 2.0), "
            "as in the original model.\n\n"
            "Licensed under the Apache License 2.0, as the original model.\n"
        )


def compare(out: str, texts: list[str]) -> float:
    """The share of [texts] split the same way by the cut and the full tokenizer."""
    full = Tokenizer.from_file(_file("tokenizer.json"))
    cut = Tokenizer.from_file(os.path.join(out, "tokenizer.json"))
    for t in (full, cut):
        t.no_truncation()
        t.no_padding()
    pairs = zip(full.encode_batch(texts), cut.encode_batch(texts))
    return sum(a.tokens == b.tokens for a, b in pairs) / len(texts)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--out", required=True)
    ap.add_argument("--min-count", type=int, default=3)
    ap.add_argument("--articles", type=int, default=60000)
    args = ap.parse_args()
    build(args.out, args.min_count, args.articles)

    import sys

    sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
    import multilingual_bench as bench

    texts = []
    for name in bench.SETS:
        s = bench.load_set(name)
        texts += list(s.corpus.values()) + list(s.queries.values())
    print(f"measure sets split as by the full model: {compare(args.out, texts):.4f}", flush=True)
    for name in ["model.safetensors", "tokenizer.json"]:
        print(f"app/{name}: {os.path.getsize(os.path.join(args.out, 'app', name))} bytes")


if __name__ == "__main__":
    main()
