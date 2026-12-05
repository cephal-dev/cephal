"""Merges a LoRA adapter into its base model, for the GGUF conversion.

    python3 train/merge.py runs/lora-r64/adapter --out runs/lora-r64/merged

The base model is read from the adapter's config (and run.json for its revision). The merged model is saved in
bfloat16 with the tokenizer and its chat template, ready for llama.cpp's convert_hf_to_gguf.py.
"""

import argparse
import json
from pathlib import Path

import torch
from peft import PeftConfig, PeftModel
from transformers import AutoModelForCausalLM, AutoTokenizer


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("adapter")
    parser.add_argument("--out", required=True)
    parser.add_argument("--base", help="the base model, when it is not the one recorded in the adapter")
    parser.add_argument("--dtype", default="bfloat16", choices=["bfloat16", "float16", "float32"])
    args = parser.parse_args()

    adapter = Path(args.adapter)
    run_file = adapter.parent / "run.json"
    revision = json.loads(run_file.read_text())["revision"] if run_file.exists() else None
    base = args.base or PeftConfig.from_pretrained(str(adapter)).base_model_name_or_path
    dtype = getattr(torch, args.dtype)
    model = AutoModelForCausalLM.from_pretrained(base, revision=revision, dtype=dtype)
    model = PeftModel.from_pretrained(model, str(adapter)).merge_and_unload()
    model.config.use_cache = True
    model.save_pretrained(args.out, safe_serialization=True)
    AutoTokenizer.from_pretrained(str(adapter)).save_pretrained(args.out)
    print(f"merged {adapter} into {base} → {args.out}")


if __name__ == "__main__":
    main()
