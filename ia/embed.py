import time
from sentence_transformers import SentenceTransformer

sentences = ["This is an example sentence", "Each sentence is converted"]

start = time.time()
model = SentenceTransformer('TaylorAI/bge-micro-v2')
print(f"Loading TaylorAI/bge-micro-v2: {time.time() - start:.3f}s")

start = time.time()
embeddings = model.encode(sentences)
print(f"Inference with TaylorAI/bge-micro-v2: {time.time() - start:.3f}s")

start = time.time()
model = SentenceTransformer('sentence-transformers/all-MiniLM-L6-v2')
print(f"Loading sentence-transformers/all-MiniLM-L6-v2: {time.time() - start:.3f}s")

start = time.time()
embeddings = model.encode(sentences)
print(f"Inference with sentence-transformers/all-MiniLM-L6-v2: {time.time() - start:.3f}s")


# print(embeddings)