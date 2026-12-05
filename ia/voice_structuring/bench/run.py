"""Runs a model on a test set through an OpenAI-compatible chat endpoint (llama.cpp's llama-server, vLLM, Ollama).

    python3 bench/run.py --endpoint http://127.0.0.1:8080/v1/chat/completions --label base-q4 \
        --data data/v2/test.jsonl --out data/runs/base-q4.jsonl

One line per example: id, raw answer, parsed answer, latency, tokens. Already answered ids are skipped, so a cut
run resumes. Standard library only. Nothing leaves the machine unless the endpoint is elsewhere.
"""

import argparse
import concurrent.futures as cf
import json
import sys
import time
import urllib.error
import urllib.request
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent.parent))
import prompt  # noqa: E402


def load_examples(path):
    """Examples from a .jsonl of the generator or from a seed .json (FORMAT.md)."""
    path = Path(path)
    if path.suffix == ".jsonl":
        return [json.loads(line) for line in path.open(encoding="utf-8") if line.strip()]
    data = json.loads(path.read_text(encoding="utf-8"))
    rows = []
    for ex in data["examples"]:
        inp = dict(ex["input"])
        meta = dict(ex.get("meta", {}))
        meta.setdefault("split", "seed")
        rows.append({"id": ex["id"], "meta": meta, "input": inp, "output": ex["output"]})
    return rows


def ask(endpoint, model, messages, max_tokens, temperature, json_mode, timeout, api_key):
    body = {"messages": messages, "max_tokens": max_tokens, "temperature": temperature, "stream": False}
    if model:
        body["model"] = model
    if json_mode:
        body["response_format"] = {"type": "json_object"}
    headers = {"Content-Type": "application/json"}
    if api_key:
        headers["Authorization"] = f"Bearer {api_key}"
    request = urllib.request.Request(endpoint, data=json.dumps(body).encode(), headers=headers, method="POST")
    start = time.perf_counter()
    with urllib.request.urlopen(request, timeout=timeout) as response:
        answer = json.loads(response.read().decode())
    elapsed = time.perf_counter() - start
    text = answer["choices"][0]["message"].get("content") or ""
    usage = answer.get("usage", {})
    timings = answer.get("timings", {})  # llama-server adds prompt / generation speeds
    return text, elapsed, usage, timings


class TokenPrompt:
    """Renders the chat with the model's own Hugging Face tokenizer and sends token ids to llama-server's
    /completion: llama.cpp's tokenization of Luciole differs from the one the model was trained on
    (train/check_tokenizer.py), so the chat endpoint would feed the model token sequences it never saw."""

    def __init__(self, tokenizer_path):
        from transformers import AutoTokenizer  # the training venv
        self.tok = AutoTokenizer.from_pretrained(tokenizer_path)

    def ask(self, endpoint, messages, max_tokens, temperature, json_mode, timeout, api_key):
        text = self.tok.apply_chat_template(messages, tokenize=False, add_generation_prompt=True)
        ids = self.tok(text, add_special_tokens=False)["input_ids"]
        body = {"prompt": ids, "n_predict": max_tokens, "temperature": temperature, "cache_prompt": True,
                "stop": ["<|im_end|>"]}
        if json_mode:
            body["json_schema"] = {"type": "object"}
        headers = {"Content-Type": "application/json"}
        if api_key:
            headers["Authorization"] = f"Bearer {api_key}"
        request = urllib.request.Request(endpoint, data=json.dumps(body).encode(), headers=headers, method="POST")
        start = time.perf_counter()
        with urllib.request.urlopen(request, timeout=timeout) as response:
            answer = json.loads(response.read().decode())
        elapsed = time.perf_counter() - start
        usage = {"prompt_tokens": len(ids), "completion_tokens": answer.get("tokens_predicted")}
        return answer.get("content", ""), elapsed, usage, answer.get("timings", {})


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--endpoint", default="http://127.0.0.1:8080/v1/chat/completions")
    parser.add_argument("--label", required=True, help="name of the run, e.g. base-q4 or finetuned-q4")
    parser.add_argument("--model", default="", help="model name sent to the server, when it needs one")
    parser.add_argument("--data", default="data/v2/test.jsonl")
    parser.add_argument("--out", required=True)
    parser.add_argument("--shots", type=int, default=0, help="examples shown before each question (base model)")
    parser.add_argument("--shots-from", default="examples/seed_v0.json")
    parser.add_argument("--max-tokens", type=int, default=1200)
    parser.add_argument("--temperature", type=float, default=0.0)
    parser.add_argument("--json-mode", action="store_true", help="ask the server for JSON only (grammar constrained)")
    parser.add_argument("--limit", type=int, default=0)
    parser.add_argument("--workers", type=int, default=1, help="parallel requests (match llama-server -np)")
    parser.add_argument("--timeout", type=float, default=300)
    parser.add_argument("--api-key", default="")
    parser.add_argument("--hf-tokenizer", help="a model folder or id: tokenize here and send token ids to "
                        "llama-server's /completion (--endpoint http://127.0.0.1:8080/completion)")
    args = parser.parse_args()
    tokens = TokenPrompt(args.hf_tokenizer) if args.hf_tokenizer else None
    if tokens and args.endpoint.endswith("/chat/completions"):
        args.endpoint = args.endpoint.rsplit("/v1/", 1)[0] + "/completion"

    examples = load_examples(args.data)
    if args.limit:
        examples = examples[:args.limit]
    shots = []
    if args.shots:
        pool = load_examples(args.shots_from)
        shots = [(s["input"], s["output"]) for s in pool[:args.shots]]
        test_ids = {e["id"] for e in examples}
        if any(s["id"] in test_ids for s in pool[:args.shots]):
            sys.exit("the shots are taken from the set being tested: choose --shots-from another file")
    out = Path(args.out)
    out.parent.mkdir(parents=True, exist_ok=True)
    done = set()
    if out.exists():
        done = {json.loads(line)["id"] for line in out.open(encoding="utf-8") if line.strip()}
    todo = [e for e in examples if e["id"] not in done]
    print(f"{len(todo)} to run, {len(done)} already done", file=sys.stderr)

    def one(example):
        messages = prompt.messages(example["input"], shots=shots)
        try:
            if tokens:
                text, elapsed, usage, timings = tokens.ask(args.endpoint, messages, args.max_tokens,
                                                           args.temperature, args.json_mode, args.timeout,
                                                           args.api_key)
            else:
                text, elapsed, usage, timings = ask(args.endpoint, args.model, messages, args.max_tokens,
                                                    args.temperature, args.json_mode, args.timeout, args.api_key)
            error = None
        except (urllib.error.URLError, TimeoutError, KeyError, ValueError) as e:
            text, elapsed, usage, timings, error = "", 0.0, {}, {}, f"{type(e).__name__}: {e}"
        return {"id": example["id"], "label": args.label, "raw": text, "parsed": prompt.parse_output(text),
                "seconds": round(elapsed, 3), "usage": usage, "timings": timings, "error": error,
                "shots": args.shots, "json_mode": args.json_mode,
                "tokens": "hf" if tokens else "server"}

    with out.open("a", encoding="utf-8") as f, cf.ThreadPoolExecutor(max_workers=args.workers) as pool:
        for i, row in enumerate(pool.map(one, todo), 1):
            f.write(json.dumps(row, ensure_ascii=False) + "\n")
            f.flush()
            if i % 20 == 0 or row["error"]:
                print(f"{i}/{len(todo)} {row['id']} {row['seconds']}s {row['error'] or ''}", file=sys.stderr)


if __name__ == "__main__":
    main()
