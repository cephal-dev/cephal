"""How the text of a note is cut before it is embedded, measured.

The app embeds each block alone, cut at 128 tokens, and ranks a note by its
best block among the notes whose mean vector is closest
(`SemanticIndex._matches`). This script compares that with chunks: blocks
packed up to a size, consecutive chunks overlapping, the note's title in
front, and late chunking (the whole text through the model, the tokens of
each chunk averaged).

Public sets with long documents, read as notes: the title, then one block per
sentence (Syntec: per line, then sentence). A long text kept as one block
(a PDF's text, a long dictation) is the `doc128` row.

    python chunking_bench.py --sets alloprof,syntec,scifact --out chunking.json
    python chunking_bench.py --notes notes.json --query "liste de course" \
        --target "Title of the expected note"

`--notes` reads an export of notes (a list of {note, title, text} in document
order), on this machine only.
"""

from __future__ import annotations

import argparse
import json
import math
import random
import re
import time

import numpy as np
import torch
from transformers import AutoModel, AutoTokenizer

import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from multilingual_bench import QUERY_SAMPLE, _jsonl, _parquet

MODEL = "ibm-granite/granite-embedding-107m-multilingual"
MAX = 128  # tokens read per text by the app (`LocalEmbedder.maxTokens`)

tok = AutoTokenizer.from_pretrained(MODEL)
model = AutoModel.from_pretrained(MODEL, torch_dtype=torch.float32).eval()
_ntok: dict[str, int] = {}


def ntok(text: str) -> int:
    n = _ntok.get(text)
    if n is None:
        n = _ntok[text] = len(tok(text, add_special_tokens=False)["input_ids"])
    return n


@torch.inference_mode()
def embed(texts: list[str], max_len: int = MAX, batch: int = 32) -> np.ndarray:
    """First-token vectors, as granite and the app pool."""
    order = sorted(range(len(texts)), key=lambda i: len(texts[i]))
    out = np.zeros((len(texts), model.config.hidden_size), dtype=np.float32)
    for s in range(0, len(order), batch):
        idx = order[s : s + batch]
        enc = tok([texts[i] for i in idx], padding=True, truncation=True,
                  max_length=max_len, return_tensors="pt")
        v = model(**enc).last_hidden_state[:, 0]
        v = torch.nn.functional.normalize(v, dim=-1)
        out[idx] = v.numpy()
    return out


@torch.inference_mode()
def late(units: list[str], groups: list[tuple[int, int]]) -> np.ndarray:
    """Late chunking: the units go through the model together, in windows
    of 510 tokens, and each group of units is the mean of its tokens."""
    ids, starts = [], []
    for u in units:
        starts.append(len(ids))
        ids += tok(u, add_special_tokens=False)["input_ids"]
    starts.append(len(ids))
    hidden = np.zeros((len(ids), model.config.hidden_size), dtype=np.float32)
    for a in range(0, len(ids), 510):
        window = [tok.cls_token_id] + ids[a : a + 510] + [tok.sep_token_id]
        h = model(input_ids=torch.tensor([window])).last_hidden_state[0, 1:-1]
        hidden[a : a + 510] = h.numpy()
    out = []
    for i, j in groups:
        v = hidden[starts[i] : starts[j]].mean(0)
        out.append(v / (np.linalg.norm(v) or 1))
    return np.array(out)


_sentence = re.compile(r"(?<=[.!?…])\s+(?=[A-ZÀ-ÖØ-Ý0-9«\"(\[])")
_letters = re.compile(r"\w")


def blocks_of(text: str) -> list[str]:
    """Lines, then sentences: the blocks of a note."""
    out: list[str] = []
    for line in text.split("\n"):
        for s in _sentence.split(line.strip()):
            s = s.strip()
            if not s:
                continue
            if out and len(_letters.findall(s)) < 3:
                out[-1] += " " + s
            else:
                out.append(s)
    return out


def split_long(text: str, budget: int, overlap: float) -> list[str]:
    """A unit longer than [budget] tokens, as windows that overlap."""
    ids = tok(text, add_special_tokens=False)["input_ids"]
    if len(ids) <= budget:
        return [text]
    step = max(1, int(budget * (1 - overlap)))
    out = []
    for a in range(0, len(ids), step):
        out.append(tok.decode(ids[a : a + budget]))
        if a + budget >= len(ids):
            break
    return out


def pack(units: list[str], budget: int, overlap: float) -> list[tuple[int, int]]:
    """Consecutive units packed up to [budget] tokens; each chunk starts
    again with the last units of the one before, up to [overlap] of it."""
    groups = []
    i = 0
    while i < len(units):
        j, size = i, 0
        while j < len(units) and size + ntok(units[j]) <= budget:
            size += ntok(units[j])
            j += 1
        j = max(j, i + 1)
        groups.append((i, j))
        if j >= len(units):
            break
        k, back = j, 0
        while overlap and k - 1 > i and back + ntok(units[k - 1]) <= overlap * budget:
            k -= 1
            back += ntok(units[k])
        i = k
    return groups


# ---- the ways of cutting a note --------------------------------------------

def variant_texts(name: str, title: str, blocks: list[str]):
    """(texts to embed, or None for late chunking with its units and groups)."""
    head = f"{title} › " if title else ""
    if name == "doc128":
        return [" ".join(([title] if title else []) + blocks)], None
    if name == "blocks":
        return ([title] if title else []) + blocks, None
    if name == "blocks+title":
        return ([title] if title else []) + [head + b for b in blocks], None
    m = re.fullmatch(r"(late|chunk)(\d+)(\+ov)?(\+title)?", name)
    size, ov, pre = int(m[2]), 0.2 if m[3] else 0.0, bool(m[4])
    budget = size - 2 - (ntok(head) if pre else 0)
    units = [] if pre or not title else [title]
    for b in blocks:
        units += split_long(b, budget, ov)
    groups = pack(units, budget, ov)
    if m[1] == "late":
        return None, (units, groups)
    return [(head if pre else "") + " ".join(units[i:j]) for i, j in groups], None


VARIANTS = ["doc128", "blocks", "blocks+title", "chunk128", "chunk128+ov",
            "chunk128+ov+title", "chunk256+ov+title", "late128"]


def note_vectors(notes: dict[str, tuple[str, list[str]]], variant: str):
    """Chunk vectors and the note of each."""
    texts, owners, lates = [], [], []
    for nid, (title, blocks) in notes.items():
        t, l = variant_texts(variant, title, blocks)
        if t is not None:
            texts += t
            owners += [nid] * len(t)
        else:
            lates.append((nid, l))
    tokens = sum(min(ntok(t), 512) for t in texts)
    t0 = time.perf_counter()
    if texts:
        size = 256 if "256" in variant else MAX
        vecs = embed(texts, max_len=size)
    else:
        parts = []
        for nid, (units, groups) in lates:
            if not units:
                continue
            parts.append(late(units, groups))
            owners += [nid] * len(groups)
            tokens += sum(ntok(u) for u in units)
        vecs = np.concatenate(parts)
    return vecs, owners, tokens, time.perf_counter() - t0


def rankings(qv: np.ndarray, vecs: np.ndarray, owners: list[str]):
    """Three ways to rank notes from their chunks:
    max — the best chunk; app — the best chunk among the 100 notes whose mean
    is closest (`SemanticIndex._matches`, limit 10); blend — 0.7 × best chunk
    + 0.3 × mean."""
    ids = sorted(set(owners))
    index = {n: i for i, n in enumerate(ids)}
    col = np.array([index[o] for o in owners])
    means = np.zeros((len(ids), vecs.shape[1]), dtype=np.float32)
    np.add.at(means, col, vecs)
    means /= np.linalg.norm(means, axis=1, keepdims=True)
    sims = qv @ vecs.T
    order = np.argsort(col, kind="stable")
    bounds = np.flatnonzero(np.r_[True, np.diff(col[order]) != 0])
    best = np.maximum.reduceat(sims[:, order], bounds, axis=1)
    mean = qv @ means.T
    app = np.full_like(best, -9.0)
    short = np.argsort(-mean, axis=1)[:, :100]
    rows = np.arange(len(qv))[:, None]
    app[rows, short] = best[rows, short]
    return ids, {"max": best, "app": app, "blend": 0.7 * best + 0.3 * mean}


def metrics(ids, scores, qids, relevant):
    hit1 = ndcg = 0.0
    for i, q in enumerate(qids):
        ranked = [ids[j] for j in np.argsort(-scores[i])[:10]]
        rel = relevant[q]
        hit1 += ranked[0] in rel
        dcg = sum(1 / math.log2(r + 2) for r, d in enumerate(ranked) if d in rel)
        ideal = sum(1 / math.log2(r + 2) for r in range(min(len(rel), 10)))
        ndcg += dcg / ideal
    return {"hit@1": round(hit1 / len(qids), 3), "ndcg@10": round(ndcg / len(qids), 3)}


# ---- public sets ------------------------------------------------------------

def load_notes(name: str):
    if name == "scifact":
        corpus = _jsonl("mteb/scifact", "corpus.jsonl")
        queries = _jsonl("mteb/scifact", "queries.jsonl")
        qrels = [(r["query-id"], r["corpus-id"], r["score"])
                 for r in _jsonl("mteb/scifact", "qrels/test.jsonl")]
    else:
        repo = {"alloprof": "mteb/AlloprofRetrieval", "syntec": "mteb/SyntecRetrieval"}[name]
        part = lambda p: _parquet(repo, f"{p}/test-00000-of-00001.parquet").to_dict("records")
        corpus, queries = part("corpus"), part("queries")
        qrels = [tuple(r.values())[:3] for r in part("qrels")]
    key = lambda r: str(r.get("_id", r.get("id")))
    notes = {key(r): ((r.get("title") or "").strip(), blocks_of(r["text"] or ""))
             for r in corpus}
    relevant: dict[str, set[str]] = {}
    for q, d, s in qrels:
        if s and float(s) > 0:
            relevant.setdefault(str(q), set()).add(str(d))
    qs = {key(r): r["text"] for r in queries if key(r) in relevant}
    qids = sorted(qs)
    if len(qids) > QUERY_SAMPLE:
        qids = sorted(random.Random(0).sample(qids, QUERY_SAMPLE))
    return notes, qs, qids, relevant


def run_sets(sets: list[str], variants: list[str], out: str | None):
    results = json.load(open(out)) if out and os.path.exists(out) else {}
    for name in sets:
        notes, qs, qids, relevant = load_notes(name)
        qv = embed([qs[q] for q in qids])
        n_blocks = sum(len(b) for _, b in notes.values())
        print(f"== {name}: {len(notes)} notes, {n_blocks} blocks, {len(qids)} queries", flush=True)
        for v in variants:
            vecs, owners, tokens, sec = note_vectors(notes, v)
            ids, ranks = rankings(qv, vecs, owners)
            row = {"vectors": len(vecs), "tokens": tokens, "seconds": round(sec, 1)}
            for r, s in ranks.items():
                row[r] = metrics(ids, s, qids, relevant)
            results.setdefault(name, {})[v] = row
            print(f"   {v:20} vectors {len(vecs):6} tokens {tokens:8} {sec:6.0f} s  "
                  + "  ".join(f"{r} {row[r]['hit@1']:.2f}/{row[r]['ndcg@10']:.3f}" for r in ranks),
                  flush=True)
            if out:
                json.dump(results, open(out, "w"), indent=1)


def run_notes(path: str, queries: list[str], target: str, variants: list[str]):
    """The rank of the note whose title starts with [target], per query."""
    notes: dict[str, tuple[str, list[str]]] = {}
    for b in json.load(open(path)):
        title, blocks = notes.setdefault(b["note"], (b["title"], []))
        if b["text"] != b["title"]:
            blocks.append(b["text"])
    qv = embed(queries)
    want = {n for n, (t, _) in notes.items() if t.startswith(target)}
    for v in variants:
        vecs, owners, _, _ = note_vectors(notes, v)
        ids, ranks = rankings(qv, vecs, owners)
        cells = []
        for r, s in ranks.items():
            places = [1 + next(k for k, j in enumerate(np.argsort(-s[i])) if ids[j] in want)
                      for i in range(len(queries))]
            cells.append(f"{r} {places}")
        print(f"{v:20} " + "  ".join(cells))


if __name__ == "__main__":
    ap = argparse.ArgumentParser()
    ap.add_argument("--sets", default="")
    ap.add_argument("--variants", default=",".join(VARIANTS))
    ap.add_argument("--out")
    ap.add_argument("--notes")
    ap.add_argument("--query", action="append", default=[])
    ap.add_argument("--target", default="")
    ap.add_argument("--threads", type=int, default=4)
    a = ap.parse_args()
    torch.set_num_threads(a.threads)
    variants = a.variants.split(",")
    if a.notes:
        run_notes(a.notes, a.query, a.target, variants)
    if a.sets:
        run_sets(a.sets.split(","), variants, a.out)
