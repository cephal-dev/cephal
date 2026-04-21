from transformers import AutoTokenizer, pipeline

from optimum.onnxruntime import ORTModelForFeatureExtraction
from optimum.onnxruntime import ORTModelForCustomTasks
from optimum.onnxruntime import ORTModel

# model = ORTModelForFeatureExtraction.from_pretrained("./all-MiniLM-L6-v2-onnx")
model = ORTModelForCustomTasks.from_pretrained("./multi-qa-MiniLM-L6-cos-v1-onnx")
print(model.output_names)
tokenizer = AutoTokenizer.from_pretrained("./multi-qa-MiniLM-L6-cos-v1-onnx")

inputs = tokenizer("Ceci est une requête d'exemple", return_tensors="pt")
outputs = model(**inputs)

print(outputs["sentence_embedding"].shape)

import torch
from sklearn.metrics.pairwise import cosine_similarity

def get_embedding(text, model, tokenizer):
    inputs = tokenizer(text, return_tensors="pt", padding=True, truncation=True)
    with torch.no_grad():
        outputs = model(**inputs)
    return outputs["sentence_embedding"]

# Example corpus
corpus = [
    #"Ceci est une requête d'exemple",
    "Voici un autre exemple de texte",
    "Ce texte parle de quelque chose de différent",
    "La recherche sémantique est puissante",
    "stocker des vecteurs dans une base vectorielle est nécessaire à la recherche sémantique"
]

# Generate embeddings for the corpus
corpus_embeddings = [get_embedding(text, model, tokenizer) for text in corpus]
corpus_embeddings = torch.cat(corpus_embeddings, dim=0)

# Query
query = "faire une recherche sémantique avec base de données"
query_embedding = get_embedding(query, model, tokenizer)

# Compute cosine similarity
query_embedding_np = query_embedding.squeeze().numpy().reshape(1, -1)
corpus_embeddings_np = corpus_embeddings.numpy()
similarities = cosine_similarity(query_embedding_np, corpus_embeddings_np)

# Rank results
top_n = 5
top_indices = similarities.argsort()[0][-top_n:][::-1]

# Print results
print("\nTop results:")
for idx in top_indices:
    print(f"- {corpus[idx]} (similarity: {similarities[0][idx]:.3f})")