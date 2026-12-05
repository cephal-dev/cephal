#!/usr/bin/env bash
# Runs the training chain end to end on the CPU with a tiny random Luciole: catches a broken script before
# paying for a GPU. Takes a few minutes.
#
#   train/smoke_test.sh            (VENV=/data/cephal-ml/venv WORK=/data/cephal-ml/smoke by default)
#
# With LLAMA_CPP set to a llama.cpp checkout, also converts the merged model to GGUF.
set -euo pipefail
cd "$(dirname "$0")/.."
VENV=${VENV:-/data/cephal-ml/venv}
WORK=${WORK:-/data/cephal-ml/smoke}
PY="$VENV/bin/python"
export HF_HOME=${HF_HOME:-/data/cephal-ml/hf}
rm -rf "$WORK"
mkdir -p "$WORK"

"$PY" train/tiny_model.py --out "$WORK/tiny"
"$PY" train/sft.py --model "$WORK/tiny" --cpu --limit 24 --eval-limit 8 --epochs 2 --batch 1 --grad-accum 4 \
  --lora-r 8 --lora-alpha 16 --save-steps 3 --out "$WORK/lora"
"$PY" train/merge.py "$WORK/lora/adapter" --out "$WORK/merged" --dtype float32
"$PY" train/sft.py --model "$WORK/tiny" --cpu --full --limit 16 --eval-limit 8 --epochs 1 --batch 1 \
  --grad-accum 2 --save-steps 2 --out "$WORK/full"
"$PY" - "$WORK" <<'EOF'
import json, sys
from pathlib import Path
work = Path(sys.argv[1])
for run in ("lora", "full"):
    log = [json.loads(l) for l in open(work / run / "log.jsonl")]
    losses = [r["loss"] for r in log if "loss" in r]
    run_info = json.loads((work / run / "run.json").read_text())
    print(f"{run}: train losses {losses[:3]} … {losses[-3:]}, eval {run_info['final_eval']['eval_loss']:.3f}")
EOF
if [ -n "${LLAMA_CPP:-}" ]; then
  PYTHON="$PY" bash train/export_gguf.sh "$WORK/merged" "$WORK/tiny"
fi
echo "smoke test passed"
