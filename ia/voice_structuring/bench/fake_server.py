"""A stand-in for llama-server, to test the benchmark without a model.

    python3 bench/fake_server.py --data data/v2/test.jsonl --mode raw --port 8099

Answers /v1/chat/completions like an OpenAI-compatible server:
  gold   the expected note (the scorer must give 100)
  raw    the transcript as one paragraph, no tag, no fact: the floor any model must beat
  noisy  the expected note with its structure flattened, tags and facts dropped half the time
"""

import argparse
import json
import random
import re
import sys
import time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
from run import load_examples  # noqa: E402


def raw_note(inp):
    text = re.sub(r"\[pause [\d.]+s\]\s*", "", inp["transcript"]).strip()
    return {"title": text.split(".")[0][:60], "blocks": [{"type": "paragraph", "text": text}], "tags": [], "facts": []}


def noisy_note(out, rng):
    blocks = [{"type": "paragraph" if b["type"].startswith("heading") else b["type"], "text": b["text"]}
              for b in out["blocks"]]
    return {"title": out["title"], "blocks": blocks, "tags": out["tags"] if rng.random() < 0.5 else [],
            "facts": out["facts"] if rng.random() < 0.5 else []}


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--data", default="data/v2/test.jsonl")
    parser.add_argument("--mode", choices=["gold", "raw", "noisy"], default="raw")
    parser.add_argument("--port", type=int, default=8099)
    args = parser.parse_args()
    by_transcript = {e["input"]["transcript"]: e for e in load_examples(args.data)}
    rng = random.Random(0)

    class Handler(BaseHTTPRequestHandler):
        def log_message(self, *a):
            pass

        def do_POST(self):
            body = json.loads(self.rfile.read(int(self.headers["Content-Length"])))
            question = json.loads(body["messages"][-1]["content"])
            example = by_transcript.get(question["transcript"])
            if args.mode == "gold" and example:
                note = example["output"]
            elif args.mode == "noisy" and example:
                note = noisy_note(example["output"], rng)
            else:
                note = raw_note(question)
            text = json.dumps(note, ensure_ascii=False)
            time.sleep(0.001)
            answer = {"choices": [{"message": {"role": "assistant", "content": text}}],
                      "usage": {"prompt_tokens": 0, "completion_tokens": len(text) // 4}}
            data = json.dumps(answer).encode()
            self.send_response(200)
            self.send_header("Content-Type", "application/json")
            self.send_header("Content-Length", str(len(data)))
            self.end_headers()
            self.wfile.write(data)

    print(f"fake server ({args.mode}) on http://127.0.0.1:{args.port}/v1/chat/completions", file=sys.stderr)
    ThreadingHTTPServer(("127.0.0.1", args.port), Handler).serve_forever()


if __name__ == "__main__":
    main()
