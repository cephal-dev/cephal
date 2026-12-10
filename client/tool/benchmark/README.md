# Data for the 50 000-note benchmark

`test/benchmark/fifty_thousand_notes_test.dart` reads data that is not in the
repository. To make it (Python 3 with `pyarrow`, `numpy`, `onnxruntime`):

1. Download `train.parquet` of
   [pszemraj/simple_wikipedia](https://huggingface.co/datasets/pszemraj/simple_wikipedia)
   (153 MB, Apache-2.0) and the model files `model.safetensors` and
   `vocab.txt` of [TaylorAI/bge-micro-v2](https://huggingface.co/TaylorAI/bge-micro-v2)
   (35 MB, MIT) into a model folder.
2. `python prepare_notes.py train.parquet bench/notes.jsonl`
3. From `client/`: `dart run tool/benchmark/tokenize.dart <model folder> bench/notes.jsonl bench/ids.txt`
   (the app's own tokenizer).
4. `python vectors.py bench/ids.txt bench/vectors.bin` (onnxruntime on
   `ia/embeddings/bge-micro-onnx/model.onnx`, the same vectors as the Dart engine but
   about 13 times faster; about an hour on 4 cores).
5. `CEPHAL_BENCH_DIR=bench CEPHAL_MODEL_DIR=<model folder> flutter test test/benchmark --tags benchmark`

The report is written to `bench/report.md`; the last one is in
`docs/benchmarks/50k-notes.md`.
