"""A tiny Luciole: the same architecture (Nemotron) and tokenizer, random weights, a few MB.

    python3 train/tiny_model.py --out /data/cephal-ml/models/tiny-luciole

Downloads only Luciole's config and tokenizer files (no weights), so that train/smoke_test.sh can run the
whole chain (chat template, loss mask, LoRA targets, merge, GGUF) on a CPU in a few minutes.
"""

import argparse

import torch
from transformers import AutoConfig, AutoModelForCausalLM, AutoTokenizer

MODEL = "OpenLLM-France/Luciole-1B-Instruct-1.1"
REVISION = "e047b084aa150060ac491f5cae728296d5dc4868"


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--out", required=True)
    args = parser.parse_args()
    config = AutoConfig.from_pretrained(MODEL, revision=REVISION)
    config.hidden_size, config.intermediate_size = 64, 128
    config.num_hidden_layers, config.num_attention_heads, config.num_key_value_heads = 2, 4, 2
    config.head_dim = 16
    torch.manual_seed(0)
    model = AutoModelForCausalLM.from_config(config, dtype=torch.float32)
    model.save_pretrained(args.out)
    AutoTokenizer.from_pretrained(MODEL, revision=REVISION).save_pretrained(args.out)
    print(f"{sum(p.numel() for p in model.parameters()) / 1e6:.1f} M parameters → {args.out}")


if __name__ == "__main__":
    main()
