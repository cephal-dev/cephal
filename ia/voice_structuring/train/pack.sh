#!/usr/bin/env bash
# Packs what the GPU machine needs: the code and the synthetic data (data/v2). Nothing else.
#
#   train/pack.sh                → /data/cephal-ml/upload/voice_structuring.tar.gz
#
# The data is generated (gen/), not taken from real notes. Check the list printed before uploading.
set -euo pipefail
cd "$(dirname "$0")/.."
DATA=${DATA:-data/v2}
OUT=${OUT:-/data/cephal-ml/upload/voice_structuring.tar.gz}
mkdir -p "$(dirname "$OUT")"
for f in train_chat.jsonl test.jsonl; do
  [ -f "$DATA/$f" ] || { echo "missing $DATA/$f: run python3 -m gen.generate first" >&2; exit 1; }
done
# -h follows the data symlink; only the chosen data version goes in.
tar -czhf "$OUT" --exclude=__pycache__ --exclude='*.pyc' \
  prompt.py validate.py FORMAT.md gen bench train examples \
  "$DATA/train_chat.jsonl" "$DATA/train.jsonl" "$DATA/test.jsonl" "$DATA/stats.json"
tar -tzf "$OUT" | sed 's/^/  /'
ls -la "$OUT"
