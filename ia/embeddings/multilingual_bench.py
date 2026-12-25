"""Compares small embedding models on public French and English retrieval sets.

Why: the app's semantic search uses bge-micro, which knows English only
(TODO.md, "A model that knows French"). This measures, on public data only,
how well each candidate finds the right passage, and how fast it embeds one
block on one CPU thread, as the app does in its isolate.

Data (Hugging Face, MTEB versions; nothing of the user's is read):
  alloprof   French school questions and help articles (300 of its queries)
  syntec     French questions on a collective agreement (100 queries, 90 articles)
  xpqa-fr    French product questions and answers
  xpqa-fr>en French questions, English answers (cross-language)
  xpqa-en>fr English questions, French answers (cross-language)
  scifact    English scientific claims and abstracts (300 queries, 5 183 abstracts)

Every text is cut at 128 tokens, as the app does (`LocalEmbedder.maxTokens`),
and searched by cosine similarity over the whole corpus.

Usage (a venv with sentence-transformers, model2vec, datasets, CPU torch):
  python -I multilingual_bench.py --out results.json [--models a,b] [--sets x,y]
"""

from __future__ import annotations

import argparse
import json
import math
import random
import time
from dataclasses import dataclass

import numpy as np
import pandas as pd
import torch
from huggingface_hub import hf_hub_download

MAX_TOKENS = 128
QUERY_SAMPLE = 300
SPEED_SAMPLE = 200


@dataclass
class RetrievalSet:
    name: str
    corpus: dict[str, str]
    queries: dict[str, str]
    relevant: dict[str, set[str]]


def _parquet(repo: str, path: str) -> pd.DataFrame:
    return pd.read_parquet(hf_hub_download(repo, path, repo_type="dataset"))


def _jsonl(repo: str, path: str) -> list[dict]:
    with open(hf_hub_download(repo, path, repo_type="dataset")) as f:
        return [json.loads(line) for line in f]


def _doc(title, text) -> str:
    title = (title or "").strip()
    text = (text or "").strip()
    return f"{title}\n{text}" if title else text


def _from_frames(name, corpus, queries, qrels) -> RetrievalSet:
    relevant: dict[str, set[str]] = {}
    for row in qrels.itertuples(index=False):
        q, d, score = str(row[0]), str(row[1]), row[2]
        if score and float(score) > 0:
            relevant.setdefault(q, set()).add(d)
    def key(r):
        return str(r["_id"] if "_id" in r else r["id"])

    docs = {key(r): _doc(r.get("title"), r["text"]) for r in corpus.to_dict("records")}
    qs = {key(r): r["text"] for r in queries.to_dict("records")}
    qs = {q: t for q, t in qs.items() if q in relevant}
    return RetrievalSet(name, docs, qs, relevant)


def _mteb_parquet(name, repo, prefix="", split="test") -> RetrievalSet:
    p = f"{prefix}-" if prefix else ""
    return _from_frames(
        name,
        _parquet(repo, f"{p}corpus/{split}-00000-of-00001.parquet"),
        _parquet(repo, f"{p}queries/{split}-00000-of-00001.parquet"),
        _parquet(repo, f"{p}qrels/{split}-00000-of-00001.parquet"),
    )


def load_set(name: str) -> RetrievalSet:
    if name == "alloprof":
        return _mteb_parquet(name, "mteb/AlloprofRetrieval")
    if name == "syntec":
        return _mteb_parquet(name, "mteb/SyntecRetrieval")
    if name == "xpqa-fr":
        return _mteb_parquet(name, "mteb/XPQARetrieval", "fra-fra")
    # MTEB names these by the corpus language first: `fra-eng` holds French
    # answers and English questions.
    if name == "xpqa-fr>en":
        return _mteb_parquet(name, "mteb/XPQARetrieval", "eng-fra")
    if name == "xpqa-en>fr":
        return _mteb_parquet(name, "mteb/XPQARetrieval", "fra-eng")
    if name == "scifact":
        corpus = pd.DataFrame(_jsonl("mteb/scifact", "corpus.jsonl"))
        queries = pd.DataFrame(_jsonl("mteb/scifact", "queries.jsonl"))
        qrels = pd.DataFrame(_jsonl("mteb/scifact", "qrels/test.jsonl"))
        return _from_frames(name, corpus, queries, qrels)
    raise ValueError(name)


SETS = ["alloprof", "syntec", "xpqa-fr", "xpqa-fr>en", "xpqa-en>fr", "scifact"]


@dataclass
class Candidate:
    key: str
    repo: str
    kind: str = "st"  # "st": sentence-transformers, "m2v": model2vec
    query_prefix: str = ""
    doc_prefix: str = ""
    note: str = ""


CANDIDATES = [
    Candidate("bge-micro", "TaylorAI/bge-micro-v2", note="the app's model today (English)"),
    Candidate("potion-multilingual", "minishlab/potion-multilingual-128M", kind="m2v", note="static, no layer"),
    Candidate("static-mrl-multilingual", "sentence-transformers/static-similarity-mrl-multilingual-v1", note="static, no layer"),
    Candidate("paraphrase-multi-MiniLM", "sentence-transformers/paraphrase-multilingual-MiniLM-L12-v2"),
    Candidate("granite-107m-multi", "ibm-granite/granite-embedding-107m-multilingual"),
    Candidate("granite-97m-multi-r2", "ibm-granite/granite-embedding-97m-multilingual-r2"),
    Candidate("e5-small-multi", "intfloat/multilingual-e5-small", query_prefix="query: ", doc_prefix="passage: "),
    # Bigger ones (XLM-RoBERTa base / large, or a Qwen3 decoder): the same
    # code reads the first three; Qwen3 would need a decoder in Dart.
    Candidate("granite-278m-multi", "ibm-granite/granite-embedding-278m-multilingual"),
    Candidate("e5-base-multi", "intfloat/multilingual-e5-base", query_prefix="query: ", doc_prefix="passage: "),
    Candidate("bge-m3", "BAAI/bge-m3", note="XLM-RoBERTa large, dense vectors only"),
    Candidate(
        "qwen3-embedding-0.6b",
        "Qwen/Qwen3-Embedding-0.6B",
        query_prefix="Instruct: Given a search query, retrieve the notes that answer it\nQuery:",
        note="decoder, last-token pooling",
    ),
]


class Encoder:
    def __init__(self, c: Candidate):
        self.c = c
        if c.kind == "m2v":
            from model2vec import StaticModel

            self.m2v = StaticModel.from_pretrained(c.repo)
            self.st = None
        else:
            from sentence_transformers import SentenceTransformer

            # float32 as the app computes: some models load in bfloat16, slow on CPU
            self.st = SentenceTransformer(
                c.repo, device="cpu", trust_remote_code=False, model_kwargs={"dtype": torch.float32}
            )
            try:
                self.st.max_seq_length = MAX_TOKENS
            except AttributeError:  # a static model: no sequence limit to set
                pass

    def encode(self, texts: list[str], query: bool, batch: int = 32) -> np.ndarray:
        prefix = self.c.query_prefix if query else self.c.doc_prefix
        texts = [prefix + t for t in texts]
        if self.st is None:
            v = self.m2v.encode(texts, max_length=MAX_TOKENS * 4)
        else:
            v = self.st.encode(texts, batch_size=batch, convert_to_numpy=True, show_progress_bar=False)
        v = v.astype(np.float32)
        v /= np.linalg.norm(v, axis=1, keepdims=True) + 1e-12
        return v

    def describe(self) -> dict:
        if self.st is None:
            emb = self.m2v.embedding
            return {"layers": 0, "dim": int(emb.shape[1]), "vocab": int(emb.shape[0]),
                    "params_m": round(emb.size / 1e6, 1)}
        first = self.st[0]
        model = getattr(first, "auto_model", None)
        if model is None:  # a static model inside sentence-transformers
            w = first.embedding.weight
            return {"layers": 0, "dim": int(w.shape[1]), "vocab": int(w.shape[0]),
                    "params_m": round(w.numel() / 1e6, 1)}
        cfg = model.config
        params = sum(p.numel() for p in model.parameters())
        emb = model.get_input_embeddings().weight.numel()
        return {"layers": getattr(cfg, "num_hidden_layers", None),
                "dim": self.st.get_sentence_embedding_dimension(),
                "vocab": getattr(cfg, "vocab_size", None),
                "params_m": round(params / 1e6, 1),
                "non_embedding_params_m": round((params - emb) / 1e6, 1)}


def score(set_: RetrievalSet, enc: Encoder) -> dict:
    rnd = random.Random(0)
    qids = sorted(set_.queries)
    if len(qids) > QUERY_SAMPLE:
        qids = sorted(rnd.sample(qids, QUERY_SAMPLE))
    dids = list(set_.corpus)
    t0 = time.perf_counter()
    docs = enc.encode([set_.corpus[d] for d in dids], query=False)
    qv = enc.encode([set_.queries[q] for q in qids], query=True)
    seconds = time.perf_counter() - t0
    sims = qv @ docs.T
    hit1 = hit5 = mrr = ndcg = 0.0
    for i, q in enumerate(qids):
        order = np.argsort(-sims[i])[:10]
        ranked = [dids[j] for j in order]
        rel = set_.relevant[q]
        hit1 += ranked[0] in rel
        hit5 += any(d in rel for d in ranked[:5])
        for r, d in enumerate(ranked):
            if d in rel:
                mrr += 1 / (r + 1)
                break
        dcg = sum(1 / math.log2(r + 2) for r, d in enumerate(ranked) if d in rel)
        ideal = sum(1 / math.log2(r + 2) for r in range(min(len(rel), 10)))
        ndcg += dcg / ideal
    n = len(qids)
    return {"queries": n, "docs": len(dids), "hit@1": round(hit1 / n, 3), "hit@5": round(hit5 / n, 3),
            "mrr@10": round(mrr / n, 3), "ndcg@10": round(ndcg / n, 3), "seconds": round(seconds, 1)}


def speed(enc: Encoder, texts: list[str]) -> float:
    """Milliseconds to embed one block, one at a time on one CPU thread."""
    threads = torch.get_num_threads()
    torch.set_num_threads(1)
    try:
        enc.encode(texts[:5], query=False, batch=1)  # warm up
        t0 = time.perf_counter()
        for t in texts:
            enc.encode([t], query=False, batch=1)
        return round((time.perf_counter() - t0) / len(texts) * 1000, 2)
    finally:
        torch.set_num_threads(threads)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--out", required=True)
    ap.add_argument("--models", default=",".join(c.key for c in CANDIDATES))
    ap.add_argument("--sets", default=",".join(SETS))
    args = ap.parse_args()
    sets = [load_set(s) for s in args.sets.split(",")]
    alloprof = next((s for s in sets if s.name == "alloprof"), None) or load_set("alloprof")
    speed_texts = list(alloprof.corpus.values())
    random.Random(1).shuffle(speed_texts)
    speed_texts = speed_texts[:SPEED_SAMPLE]

    try:
        with open(args.out) as f:
            results = json.load(f)
    except FileNotFoundError:
        results = {}
    for key in args.models.split(","):
        c = next(c for c in CANDIDATES if c.key == key)
        print(f"== {key}", flush=True)
        enc = Encoder(c)
        r = {"repo": c.repo, "note": c.note, **enc.describe(), "ms_per_block_1_thread": speed(enc, speed_texts), "sets": {}}
        for s in sets:
            r["sets"][s.name] = score(s, enc)
            print(f"   {s.name}: {r['sets'][s.name]}", flush=True)
        results[key] = r
        with open(args.out, "w") as f:
            json.dump(results, f, indent=1, ensure_ascii=False)


if __name__ == "__main__":
    main()
