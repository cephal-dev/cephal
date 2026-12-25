# Embeddings : prototypes et modèles ONNX

Les essais qui ont précédé la recherche sémantique. L'appli ne les utilise pas : elle a son propre calcul en Dart (`client/lib/semantic/`) et télécharge son modèle (granite-embedding, réduit par `granite_r2_fr_en.py`) quand on active la recherche sémantique.

| Chemin | Contenu |
|---|---|
| `bge-micro-onnx/` | bge-micro en ONNX. **Utilisé par le dépôt** : `client/test/semantic_engine_test.dart` lit son `vocab.txt`, `client/tool/benchmark/vectors.py` son `model.onnx`, et les vecteurs de référence des tests en viennent |
| `all-MiniLM-L6-v2-onnx/` | MiniLM en ONNX, le candidat non retenu |
| `embed.py` | compare les temps de chargement et de calcul des deux modèles (sentence-transformers) |
| `run_onnx.py` | petite recherche par similarité avec MiniLM en ONNX |
| `granite_r2_fr_en.py` | fabrique le modèle de l'appli : granite-embedding-97m-multilingual-r2 avec le vocabulaire réduit au français et à l'anglais et les poids sur 8 bits (dossier sentence-transformers, et `app/`, ce que l'appli télécharge). Même venv que `multilingual_bench.py` |
| `granite_fr_en.py` | a fabriqué le modèle précédent (jusqu'au 24 décembre 2026) : granite-embedding-107m-multilingual avec le vocabulaire réduit au français et à l'anglais (dossier sentence-transformers, et les deux fichiers que l'appli télécharge). Même venv que `multilingual_bench.py` |
| `multilingual_bench.py` | compare des petits modèles multilingues sur des jeux publics en français et en anglais (qualité, temps par bloc) ; résultats dans `docs/benchmarks/multilingual-models.md`. Lancé dans un venv à part (sentence-transformers, model2vec, torch CPU) |
| `requirements.txt` | l'environnement Python figé de ces deux scripts |

```bash
cd ia/embeddings && python3 run_onnx.py
```

Les fichiers ONNX (environ 160 Mo) sont encore dans git ; les en sortir reste à faire (`TODO.md`).
