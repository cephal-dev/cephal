"""Builds the app's semantic model: granite-embedding-107m-multilingual with a
vocabulary cut to the pieces French and English use.

Why: the model knows 250 002 pieces of 100 languages; its table of piece
vectors is 90 % of its weights (192 MB in bfloat16). French and English use a
small part of it. A piece that is kept keeps its vector, and the tokenizer
picks the most likely split among the pieces it has: when every piece of the
best split of a text is kept, the split, and so the vector, are the same as
the full model's. Other texts (another script, a rare word) get another split
from the pieces left, single characters at worst, never an error.

What is kept:
  - the special pieces (<s>, <pad>, </s>, <unk>, <mask>);
  - every piece seen at least --min-count times in the corpus (French and
    English Wikipedia, one shard each, held out of the measure sets);
  - every one-character piece (with or without the leading "▁") below the
    CJK blocks (U+2E80) and the emoji, so that accents, symbols, Greek,
    Cyrillic and emoji keep a piece of their own.

Weights stay in bfloat16, as IBM published them; the pooler is dropped (the
model's sentence vector is the first token's, normalized).

The output folder is both a sentence-transformers model (for the reference
vectors and the measure) and what the app downloads (`model.safetensors`,
`tokenizer.json`).

Usage (the venv of multilingual_bench.py):
  python -I granite_fr_en.py --out <folder> [--min-count 3] [--articles 60000]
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

REPO = "ibm-granite/granite-embedding-107m-multilingual"
REVISION = "d6cffd338414d6a1c1f5decfad5fec62eebc90d5"
WIKI = "wikimedia/wikipedia"
SHARDS = [
    "20231101.fr/train-00008-of-00017.parquet",
    "20231101.en/train-00009-of-00041.parquet",
]
SPECIAL = {"<s>", "<pad>", "</s>", "<unk>", "<mask>"}


def _file(name: str) -> str:
    return hf_hub_download(REPO, name, revision=REVISION)


def corpus(articles: int, chars: int = 4000):
    for shard in SHARDS:
        table = pq.read_table(hf_hub_download(WIKI, shard, repo_type="dataset"), columns=["text"])
        texts = table.column("text").to_pylist()[:articles]
        print(f"{shard}: {len(texts)} articles", flush=True)
        for t in texts:
            yield t[:chars]


def single_char(piece: str) -> bool:
    body = piece[1:] if piece.startswith("▁") and len(piece) > 1 else piece
    if len(body) != 1:
        return False
    c = ord(body)
    return c < 0x2E80 or 0x1F000 <= c <= 0x1FAFF


def count(tok: Tokenizer, articles: int) -> collections.Counter:
    counts: collections.Counter = collections.Counter()
    batch: list[str] = []
    for text in corpus(articles):
        batch.append(text)
        if len(batch) == 2000:
            for e in tok.encode_batch(batch, add_special_tokens=False):
                counts.update(e.ids)
            batch = []
    for e in tok.encode_batch(batch, add_special_tokens=False):
        counts.update(e.ids)
    return counts


def build(out: str, min_count: int, articles: int) -> None:
    original = json.load(open(_file("tokenizer.json")))
    vocab = original["model"]["vocab"]
    tok = Tokenizer.from_file(_file("tokenizer.json"))
    counts = count(tok, articles)

    keep = [
        i
        for i, (piece, _) in enumerate(vocab)
        if piece in SPECIAL or counts[i] >= min_count or single_char(piece)
    ]
    print(f"kept {len(keep)} of {len(vocab)} pieces (min count {min_count})", flush=True)

    os.makedirs(out, exist_ok=True)

    # The tokenizer: the same pipeline, the kept pieces in their old order.
    cut = dict(original)
    cut["model"] = dict(original["model"])
    cut["model"]["vocab"] = [vocab[i] for i in keep]
    new_id = {old: new for new, old in enumerate(keep)}
    cut["model"]["unk_id"] = new_id[original["model"]["unk_id"]]
    cut["added_tokens"] = [dict(t, id=new_id[t["id"]]) for t in original["added_tokens"]]
    post = json.loads(json.dumps(original["post_processor"]))
    for special in post.get("special_tokens", {}).values():
        special["ids"] = [new_id[i] for i in special["ids"]]
    cut["post_processor"] = post
    with open(os.path.join(out, "tokenizer.json"), "w", encoding="utf-8") as f:
        json.dump(cut, f, ensure_ascii=False, separators=(",", ":"))

    # The weights: the kept rows of the piece table, no pooler.
    import torch

    tensors = {}
    with safe_open(_file("model.safetensors"), "pt") as f:
        for name in f.keys():
            if name.startswith("pooler."):
                continue
            t = f.get_tensor(name)
            if name == "embeddings.word_embeddings.weight":
                t = t[torch.tensor(keep)].contiguous()
            tensors[name] = t
    save_file(tensors, os.path.join(out, "model.safetensors"), metadata={"format": "pt"})

    config = json.load(open(_file("config.json")))
    config["vocab_size"] = len(keep)
    config["pad_token_id"] = new_id[config["pad_token_id"]]
    config["bos_token_id"] = new_id[config["bos_token_id"]]
    config["eos_token_id"] = new_id[config["eos_token_id"]]
    config["_name_or_path"] = "cephal granite-embedding-107m-multilingual, French and English pieces"
    with open(os.path.join(out, "config.json"), "w") as f:
        json.dump(config, f, indent=2)

    for name in ["modules.json", "sentence_bert_config.json", "special_tokens_map.json", "tokenizer_config.json"]:
        shutil.copy(_file(name), os.path.join(out, name))
    os.makedirs(os.path.join(out, "1_Pooling"), exist_ok=True)
    shutil.copy(_file("1_Pooling/config.json"), os.path.join(out, "1_Pooling", "config.json"))

    with open(os.path.join(out, "README.md"), "w") as f:
        f.write(
            f"# granite-embedding-107m-multilingual, French and English pieces\n\n"
            f"Made by Cephal from [{REPO}](https://huggingface.co/{REPO}) at commit `{REVISION}` "
            f"(IBM, Apache License 2.0), by `ia/embeddings/granite_fr_en.py` of "
            f"https://github.com/cephal-dev/cephal.\n\n"
            f"Change: the vocabulary is cut to {len(keep)} of its {len(vocab)} pieces (the pieces seen "
            f"at least {min_count} times in a shard of French and of English Wikipedia, every "
            f"one-character piece below U+2E80 and the emoji, the special pieces), and the piece "
            f"table to the same rows; the pooler is removed. Every other weight is unchanged.\n\n"
            f"Licensed under the Apache License 2.0, as the original model.\n"
        )


def compare(out: str, texts: list[str]) -> float:
    """The share of [texts] split the same way by the cut and the full tokenizer."""
    full = Tokenizer.from_file(_file("tokenizer.json"))
    cut = Tokenizer.from_file(os.path.join(out, "tokenizer.json"))
    full_vocab = [p for p, _ in json.load(open(_file("tokenizer.json")))["model"]["vocab"]]
    cut_vocab = [p for p, _ in json.load(open(os.path.join(out, "tokenizer.json")))["model"]["vocab"]]
    same = 0
    for a, b in zip(full.encode_batch(texts), cut.encode_batch(texts)):
        same += [full_vocab[i] for i in a.ids] == [cut_vocab[i] for i in b.ids]
    return same / len(texts)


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
    print(f"model.safetensors: {os.path.getsize(os.path.join(args.out, 'model.safetensors'))} bytes")
    print(f"tokenizer.json: {os.path.getsize(os.path.join(args.out, 'tokenizer.json'))} bytes")


if __name__ == "__main__":
    main()
