#!/usr/bin/env bash
# The whole run on a rented GPU machine (runpod, vast.ai…), from the unpacked archive of pack.sh:
# installs, downloads Luciole at a fixed commit, trains, merges, exports to GGUF Q4_K_M, and packs the results.
#
#   tar -xzf voice_structuring.tar.gz -C ~/vs && cd ~/vs
#   nohup bash train/gpu_run.sh > run.log 2>&1 &        # then: tail -f run.log
#
# Settings (environment):
#   MODE=lora (default) | full        RUN=lora-r64            the run's name, its folder is runs/$RUN
#   TRAIN_ARGS="--epochs 3 --lora-r 64"                    passed to train/sft.py as they are
#   SKIP_GGUF=1                                            stop after the merge
# At the end: results/$RUN.tar.gz holds the adapter (or the full model), run.json, the log and the Q4 GGUF.
set -euo pipefail
cd "$(dirname "$0")/.."

MODE=${MODE:-lora}
RUN=${RUN:-$([ "$MODE" = full ] && echo full || echo lora-r64)}
MODEL=${MODEL:-OpenLLM-France/Luciole-1B-Instruct-1.1}
REVISION=${REVISION:-e047b084aa150060ac491f5cae728296d5dc4868}
TRAIN_ARGS=${TRAIN_ARGS:-}
export HF_HOME=${HF_HOME:-$PWD/.hf}
export TOKENIZERS_PARALLELISM=false

echo "== $(date -Is) setup"
nvidia-smi --query-gpu=name,memory.total --format=csv || { echo "no GPU found" >&2; exit 1; }
if [ ! -d .venv ]; then
  # --system-site-packages keeps the CUDA torch of the image (runpod/pytorch, vast.ai pytorch images).
  python3 -m venv --system-site-packages .venv
fi
. .venv/bin/activate
python -c "import torch; assert torch.cuda.is_available()" 2>/dev/null || pip install -q torch
pip install -q -r train/requirements-train.txt
python -c "import torch, transformers, peft; print('torch', torch.__version__, '| transformers', transformers.__version__, '| peft', peft.__version__, '| bf16', torch.cuda.is_bf16_supported())"

echo "== $(date -Is) train $RUN ($MODE)"
FULL=""
[ "$MODE" = full ] && FULL="--full"
# shellcheck disable=SC2086
python train/sft.py --model "$MODEL" --revision "$REVISION" --out "runs/$RUN" $FULL $TRAIN_ARGS

echo "== $(date -Is) merge"
if [ "$MODE" = full ]; then
  HF_DIR="runs/$RUN/model"
else
  python train/merge.py "runs/$RUN/adapter" --out "runs/$RUN/merged"
  HF_DIR="runs/$RUN/merged"
fi

if [ -z "${SKIP_GGUF:-}" ]; then
  echo "== $(date -Is) GGUF"
  if [ ! -d llama.cpp ]; then
    git clone --depth 1 https://github.com/ggml-org/llama.cpp llama.cpp
  fi
  LLAMA_CPP=$PWD/llama.cpp PYTHON=python bash train/export_gguf.sh "$HF_DIR" "runs/$RUN/finetuned"
  rm -f "runs/$RUN/finetuned-f16.gguf"
fi

echo "== $(date -Is) pack"
mkdir -p results
ITEMS=("runs/$RUN/run.json" "runs/$RUN/log.jsonl")
[ "$MODE" = full ] || ITEMS+=("runs/$RUN/adapter")
ls runs/$RUN/*.gguf >/dev/null 2>&1 && ITEMS+=(runs/$RUN/*.gguf)
tar -czf "results/$RUN.tar.gz" "${ITEMS[@]}"
ls -la results/
echo "== $(date -Is) done: copy results/$RUN.tar.gz back, then stop the machine"
