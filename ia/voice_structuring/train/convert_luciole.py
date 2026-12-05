"""llama.cpp's convert_hf_to_gguf.py, with Luciole's tokenizer written as OpenLLM-France's own GGUF writes it.

    python3 train/convert_luciole.py <llama.cpp> <model folder> --outtype f16 --outfile model-f16.gguf

Luciole's tokenizer is a BPE with a pre-tokenizer of its own (French elisions split, quotes normalized, then
Metaspace). llama.cpp does not know it and stops on "BPE pre-tokenizer was not recognized". The official GGUF
(OpenLLM-France/Luciole-1B-Instruct-1.1-GGUF) declares `tokenizer.ggml.model = llama`, `pre = default`, ids
bos 0 / eos 261 / unk 2 / pad 3: the vocabulary read as a SentencePiece one (gguf.LlamaHfVocab). This script
does the same, so that the base and the fine-tuned model are tokenized alike by llama.cpp.

Luciole also ties its output layer to its embeddings, and llama.cpp's Nemotron loader wants `output.weight`:
like the official GGUF, the embedding matrix is written a second time as the output layer.
The difference with the Hugging Face tokenizer is measured by train/check_tokenizer.py.
"""

import sys
from pathlib import Path


def main():
    llama_cpp = Path(sys.argv[1]).resolve()
    sys.path.insert(0, str(llama_cpp))
    sys.path.insert(1, str(llama_cpp / "gguf-py"))
    sys.argv = [str(llama_cpp / "convert_hf_to_gguf.py")] + sys.argv[2:]
    import convert_hf_to_gguf
    from conversion.nemotron import NemotronModel

    def set_vocab(self):
        if (self.dir_model / "tokenizer.model").exists():
            original(self)
        else:
            self._set_vocab_llama_hf()

    def modify_tensors(self, data_torch, name, bid):
        yield from original_modify(self, data_torch, name, bid)
        if name == "model.embed_tokens.weight" and self.hparams.get("tie_word_embeddings"):
            yield from original_modify(self, data_torch, "lm_head.weight", bid)

    original = NemotronModel.set_vocab
    original_modify = NemotronModel.modify_tensors
    NemotronModel.set_vocab = set_vocab
    NemotronModel.modify_tensors = modify_tensors
    convert_hf_to_gguf.main()


if __name__ == "__main__":
    main()
