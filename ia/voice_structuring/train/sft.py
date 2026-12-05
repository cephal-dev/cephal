"""Fine-tunes Luciole-1B-Instruct on the voice-note examples (supervised, loss on the answer only).

    python3 train/sft.py --out runs/lora-r64                      # LoRA, the default
    python3 train/sft.py --full --lr 2e-5 --out runs/full         # every weight

Reads the chat messages of the generator (data/v2/train_chat.jsonl: system, user, assistant) and evaluates the
loss on test.jsonl, turned into the same messages by prompt.py. The prompt is the benchmark's, word for word.

Only transformers, peft, datasets and torch: no TRL, whose API moves from one version to the next. The loss
mask is computed by tokenizing the conversation without its answer: every token before is masked.
"""

import argparse
import json
import math
import os
import random
import sys
from pathlib import Path

import torch
from transformers import (AutoModelForCausalLM, AutoTokenizer, Trainer, TrainerCallback, TrainingArguments,
                          set_seed)

HERE = Path(__file__).resolve().parent.parent
sys.path.insert(0, str(HERE))
import prompt  # noqa: E402

MODEL = "OpenLLM-France/Luciole-1B-Instruct-1.1"
# Nemotron: attention and MLP projections (relu², no gate). Other architectures: --lora-targets all-linear.
LORA_TARGETS = ["q_proj", "k_proj", "v_proj", "o_proj", "up_proj", "down_proj"]


def read_jsonl(path, limit=None):
    rows = [json.loads(line) for line in open(path, encoding="utf-8") if line.strip()]
    return rows[:limit] if limit else rows


def conversations(path, limit=None, seed=0):
    """Chat messages from train_chat.jsonl, or from a train/test.jsonl of the generator."""
    rows = read_jsonl(path)
    if limit and limit < len(rows):
        rows = random.Random(seed).sample(rows, limit)
    return [r["messages"] if "messages" in r else prompt.messages(r["input"], r["output"]) for r in rows]


def encode(tokenizer, messages, max_len):
    """input_ids and labels; labels are -100 everywhere but on the assistant's answer and its end token."""
    head = tokenizer.apply_chat_template(messages[:-1], tokenize=False, add_generation_prompt=True)
    full = tokenizer.apply_chat_template(messages, tokenize=False)
    if not full.startswith(head):
        raise ValueError("the chat template does not render the prompt as a prefix of the conversation")
    head_ids = tokenizer(head, add_special_tokens=False)["input_ids"]
    full_ids = tokenizer(full, add_special_tokens=False)["input_ids"]
    if full_ids[:len(head_ids)] != head_ids:
        # A token straddles the boundary: tokenize the two parts apart, which is what generation will see.
        full_ids = head_ids + tokenizer(full[len(head):], add_special_tokens=False)["input_ids"]
    # The template ends a turn with "<|im_end|>\n": learn the end token, not the newline after it.
    answer = full_ids[len(head_ids):]
    while answer and tokenizer.decode(answer[-1:]).strip() == "":
        answer = answer[:-1]
    ids = head_ids + answer
    labels = [-100] * len(head_ids) + answer
    if len(ids) > max_len:
        return None
    return {"input_ids": ids, "labels": labels}


def checkpointing_args(on):
    """Activation checkpointing, under its transformers 5 name when it has it (`gradient_…` before)."""
    import inspect
    name = "activation_checkpointing"
    if name not in inspect.signature(TrainingArguments.__init__).parameters:
        name = "gradient_checkpointing"
    return {name: on, f"{name}_kwargs": {"use_reentrant": False} if on else None}


class Collator:
    def __init__(self, pad_id):
        self.pad_id = pad_id

    def __call__(self, batch):
        width = max(len(b["input_ids"]) for b in batch)
        ids = torch.full((len(batch), width), self.pad_id, dtype=torch.long)
        labels = torch.full((len(batch), width), -100, dtype=torch.long)
        mask = torch.zeros((len(batch), width), dtype=torch.long)
        for i, b in enumerate(batch):
            n = len(b["input_ids"])
            ids[i, :n] = torch.tensor(b["input_ids"])
            labels[i, :n] = torch.tensor(b["labels"])
            mask[i, :n] = 1
        return {"input_ids": ids, "labels": labels, "attention_mask": mask}


class ListDataset(torch.utils.data.Dataset):
    def __init__(self, rows):
        self.rows = rows

    def __len__(self):
        return len(self.rows)

    def __getitem__(self, i):
        return self.rows[i]


class LogToFile(TrainerCallback):
    def __init__(self, path):
        self.path = path

    def on_log(self, args, state, control, logs=None, **kwargs):
        if logs and state.is_world_process_zero:
            with open(self.path, "a", encoding="utf-8") as f:
                f.write(json.dumps({"step": state.global_step, **logs}) + "\n")


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--model", default=MODEL, help="Hugging Face id or local folder")
    parser.add_argument("--revision", default=None, help="a commit of the model, for a run that can be redone")
    parser.add_argument("--train", default=str(HERE / "data/v2/train_chat.jsonl"))
    parser.add_argument("--eval", default=str(HERE / "data/v2/test.jsonl"))
    parser.add_argument("--eval-limit", type=int, default=200, help="test examples for the eval loss")
    parser.add_argument("--limit", type=int, help="train examples (a quick try)")
    parser.add_argument("--out", required=True)
    parser.add_argument("--full", action="store_true", help="train every weight instead of a LoRA adapter")
    parser.add_argument("--lora-r", type=int, default=64)
    parser.add_argument("--lora-alpha", type=int, default=128)
    parser.add_argument("--lora-dropout", type=float, default=0.05)
    parser.add_argument("--lora-targets", default=",".join(LORA_TARGETS))
    parser.add_argument("--epochs", type=float, default=3)
    parser.add_argument("--lr", type=float, help="default 2e-4 with LoRA, 2e-5 for --full")
    parser.add_argument("--batch", type=int, default=4, help="sequences per device and step (the logits over 128k tokens are big)")
    parser.add_argument("--grad-accum", type=int, default=8)
    parser.add_argument("--max-len", type=int, default=3072, help="longer examples are dropped (and counted)")
    parser.add_argument("--warmup", type=float, default=0.03)
    parser.add_argument("--seed", type=int, default=0)
    parser.add_argument("--no-gradient-checkpointing", action="store_true")
    parser.add_argument("--cpu", action="store_true", help="float32 on the CPU (smoke test)")
    parser.add_argument("--save-steps", type=int, default=200)
    args = parser.parse_args()

    set_seed(args.seed)
    out = Path(args.out)
    out.mkdir(parents=True, exist_ok=True)
    lr = args.lr or (2e-5 if args.full else 2e-4)

    tokenizer = AutoTokenizer.from_pretrained(args.model, revision=args.revision)
    if tokenizer.pad_token_id is None:
        tokenizer.pad_token = tokenizer.eos_token

    def encode_all(convs, name):
        rows, dropped = [], 0
        for messages in convs:
            row = encode(tokenizer, messages, args.max_len)
            if row is None:
                dropped += 1
            else:
                rows.append(row)
        lengths = sorted(len(r["input_ids"]) for r in rows)
        answer = sorted(sum(x != -100 for x in r["labels"]) for r in rows)
        stats = {"examples": len(rows), "dropped_too_long": dropped, "tokens_mean": sum(lengths) // len(lengths),
                 "tokens_p95": lengths[int(0.95 * (len(lengths) - 1))], "tokens_max": lengths[-1],
                 "answer_tokens_mean": sum(answer) // len(answer), "answer_tokens_max": answer[-1]}
        print(f"{name}: {json.dumps(stats)}", flush=True)
        return rows, stats

    train_rows, train_stats = encode_all(conversations(args.train, args.limit, args.seed), "train")
    eval_rows, eval_stats = encode_all(conversations(args.eval, args.eval_limit, args.seed), "eval")

    use_cuda = torch.cuda.is_available() and not args.cpu
    bf16 = use_cuda and torch.cuda.is_bf16_supported()
    dtype = torch.bfloat16 if bf16 else (torch.float16 if use_cuda else torch.float32)
    model = AutoModelForCausalLM.from_pretrained(args.model, revision=args.revision, dtype=dtype)
    model.config.use_cache = False
    gradient_checkpointing = not args.no_gradient_checkpointing

    if not args.full:
        from peft import LoraConfig, get_peft_model
        targets = args.lora_targets if args.lora_targets == "all-linear" else args.lora_targets.split(",")
        model = get_peft_model(model, LoraConfig(r=args.lora_r, lora_alpha=args.lora_alpha,
                                                 lora_dropout=args.lora_dropout, target_modules=targets,
                                                 task_type="CAUSAL_LM"))
        if gradient_checkpointing:
            model.enable_input_require_grads()
        model.print_trainable_parameters()

    world = int(os.environ.get("WORLD_SIZE", 1))
    steps = math.ceil(len(train_rows) / (args.batch * args.grad_accum * world)) * args.epochs
    print(f"{len(train_rows)} examples, about {int(steps)} optimizer steps, lr {lr}, "
          f"{'full' if args.full else f'LoRA r={args.lora_r}'}, {dtype}", flush=True)

    training = TrainingArguments(
        output_dir=str(out / "checkpoints"),
        num_train_epochs=args.epochs,
        learning_rate=lr,
        lr_scheduler_type="cosine",
        warmup_steps=args.warmup,  # a float below 1 is a share of the steps
        weight_decay=0.0 if not args.full else 0.01,
        per_device_train_batch_size=args.batch,
        per_device_eval_batch_size=args.batch,
        gradient_accumulation_steps=args.grad_accum,
        **checkpointing_args(gradient_checkpointing),
        bf16=bf16,
        fp16=use_cuda and not bf16,
        use_cpu=not use_cuda,
        train_sampling_strategy="group_by_length",
        logging_steps=10,
        eval_strategy="steps",
        eval_steps=args.save_steps,
        save_strategy="steps",
        save_steps=args.save_steps,
        save_total_limit=2,
        load_best_model_at_end=True,
        metric_for_best_model="eval_loss",
        report_to=[],
        seed=args.seed,
        dataloader_num_workers=2 if use_cuda else 0,
        remove_unused_columns=False,
    )
    trainer = Trainer(model=model, args=training, train_dataset=ListDataset(train_rows),
                      eval_dataset=ListDataset(eval_rows), data_collator=Collator(tokenizer.pad_token_id),
                      callbacks=[LogToFile(out / "log.jsonl")])
    trainer.train()
    final = trainer.evaluate()
    print(f"final eval: {final}", flush=True)

    target = out / ("model" if args.full else "adapter")
    trainer.save_model(str(target))
    tokenizer.save_pretrained(str(target))
    run = {"base_model": args.model, "revision": args.revision, "mode": "full" if args.full else "lora",
           "args": vars(args), "lr": lr, "train": train_stats, "eval": eval_stats, "final_eval": final,
           "torch": torch.__version__}
    (out / "run.json").write_text(json.dumps(run, indent=2, default=str), encoding="utf-8")
    print(f"saved {target}", flush=True)


if __name__ == "__main__":
    main()
