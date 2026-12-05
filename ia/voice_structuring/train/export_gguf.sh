#!/usr/bin/env bash
# A Hugging Face model folder → GGUF F16 → GGUF Q4_K_M, for llama-server and the benchmark.
#
#   train/export_gguf.sh runs/lora-r64/merged runs/lora-r64/finetuned
#     writes runs/lora-r64/finetuned-f16.gguf and runs/lora-r64/finetuned-q4_k_m.gguf
#
# LLAMA_CPP points at a llama.cpp checkout with llama-quantize built (default /data/cephal-ml/llama.cpp,
# or ./llama.cpp on the GPU machine). Its Python needs the `gguf` package (requirements-train.txt).
set -euo pipefail

MODEL_DIR=${1:?model folder}
PREFIX=${2:?output prefix}
QUANT=${QUANT:-Q4_K_M}
LLAMA_CPP=${LLAMA_CPP:-/data/cephal-ml/llama.cpp}
PYTHON=${PYTHON:-python3}

if [ ! -f "$LLAMA_CPP/convert_hf_to_gguf.py" ]; then
  echo "llama.cpp not found in $LLAMA_CPP (set LLAMA_CPP)" >&2
  exit 1
fi
QUANTIZE="$LLAMA_CPP/build/bin/llama-quantize"
if [ ! -x "$QUANTIZE" ]; then
  echo "building llama-quantize…" >&2
  cmake -S "$LLAMA_CPP" -B "$LLAMA_CPP/build" -DLLAMA_CURL=OFF >/dev/null
  cmake --build "$LLAMA_CPP/build" --target llama-quantize -j "$(nproc)" >/dev/null
fi

"$PYTHON" "$(dirname "$0")/convert_luciole.py" "$LLAMA_CPP" "$MODEL_DIR" --outtype f16 --outfile "$PREFIX-f16.gguf"
lower=$(echo "$QUANT" | tr '[:upper:]' '[:lower:]')
"$QUANTIZE" "$PREFIX-f16.gguf" "$PREFIX-$lower.gguf" "$QUANT"
ls -la "$PREFIX-f16.gguf" "$PREFIX-$lower.gguf"
