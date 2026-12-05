"""Compares Luciole's tokens as Hugging Face makes them (training) and as llama.cpp makes them (inference).

    python3 train/check_tokenizer.py --hf <model folder or id> --gguf vocab.gguf \
        --tokenize /data/cephal-ml/llama.cpp/build/bin/llama-tokenize [--limit 100]

The model learns on Hugging Face's tokens; on the device, llama-server tokenizes the prompt with the GGUF's
vocabulary (convert_luciole.py: SentencePiece reading, no French pre-tokenizer, no normalizer). Prints the share of
prompts tokenized identically, the token count difference and the first differences found.
"""

import argparse
import json
import subprocess
import sys
import tempfile
from pathlib import Path

HERE = Path(__file__).resolve().parent.parent
sys.path.insert(0, str(HERE))
import prompt  # noqa: E402


def llama_ids(tokenize, gguf, text):
    with tempfile.NamedTemporaryFile("w", suffix=".txt", encoding="utf-8", delete=False) as f:
        f.write(text)
    out = subprocess.run([tokenize, "-m", gguf, "-f", f.name, "--ids", "--log-disable", "--no-bos",
                          "--no-escape"], capture_output=True, text=True, check=True).stdout
    Path(f.name).unlink()
    line = [ln for ln in out.splitlines() if ln.startswith("[")][-1]
    return json.loads(line)


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--hf", required=True)
    parser.add_argument("--gguf", required=True)
    parser.add_argument("--tokenize", required=True)
    parser.add_argument("--data", default=str(HERE / "data/v2/test.jsonl"))
    parser.add_argument("--limit", type=int, default=100)
    args = parser.parse_args()
    from transformers import AutoTokenizer
    tok = AutoTokenizer.from_pretrained(args.hf)
    rows = [json.loads(line) for line in open(args.data, encoding="utf-8")][:args.limit]
    same = same_user = 0
    deltas, shown = [], 0
    for r in rows:
        msgs = prompt.messages(r["input"], r["output"])
        for part, text in (("conversation", tok.apply_chat_template(msgs, tokenize=False)),
                           ("transcript", r["input"]["transcript"])):
            hf = tok(text, add_special_tokens=False)["input_ids"]
            ll = llama_ids(args.tokenize, args.gguf, text)
            ok = hf == ll
            if part == "conversation":
                same += ok
                deltas.append(len(ll) - len(hf))
            else:
                same_user += ok
            if not ok and shown < 4 and part == "transcript":
                shown += 1
                i = next((k for k, (a, b) in enumerate(zip(hf, ll)) if a != b), min(len(hf), len(ll)))
                print(f"{r['id']}: first difference at token {i}")
                print("  HF:   ", [tok.decode([t]) for t in hf[max(0, i - 3):i + 5]])
                print("  llama:", [tok.decode([t]) for t in ll[max(0, i - 3):i + 5]])
    n = len(rows)
    print(f"\n{n} examples: whole conversation identical {same}/{n}, transcript alone identical {same_user}/{n}")
    print(f"token count, llama.cpp minus HF: mean {sum(deltas) / n:+.1f}, min {min(deltas)}, max {max(deltas)}")


if __name__ == "__main__":
    main()
