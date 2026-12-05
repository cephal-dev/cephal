# Structurer une note vocale avec un petit modèle local

Le modèle prend la transcription Whisper d'une note vocale et rend une note structurée : titres, listes, tâches datées, tags et faits.

- Format et règles : [`FORMAT.md`](FORMAT.md).
- Tout tourne en local. Les données sont synthétiques ; aucune note réelle n'en fait partie.

## Arborescence

| Chemin | Rôle |
|---|---|
| `FORMAT.md` | format des exemples et règles de structuration |
| `prompt.py` | le prompt, partagé par l'entraînement et le banc d'essai |
| `validate.py` | vérifie un fichier d'exemples et en écrit une vue Markdown |
| `examples/` | exemples (`seed_v0.json` : 20 écrits à la main pour l'évaluation ; `sample_v2.md` : 30 générés pour relecture), hors de `main` : sur la branche `ml/voice-structuring-seed` |
| `gen/` | le générateur : contenus écrits à la main (`gen/content/`), plan de note (`builders.py`), dictée et bruit Whisper (`render.py`, `noise.py`), dates (`dates.py`) |
| `bench/` | le banc d'essai : `run.py`, `score.py`, `compare.py`, `fake_server.py` |
| `train/` | l'entraînement : `sft.py`, `merge.py`, l'export GGUF, le script de la machine GPU, le test à blanc |
| `tools/whisper_pauses.py` | transcrit un WAV avec la bibliothèque Whisper de l'appli et montre les pauses |
| `data` | lien vers `/data/cephal-ml/voice_structuring` (hors git, le disque système est presque plein) |

## Générer les données

```bash
cd ia/voice_structuring
python3 -m gen.generate --train 6000 --test 500 --out data/v2
python3 validate.py data/v2/train.jsonl --no-render
```

Python 3 seul, sans dépendance. Le générateur est déterministe (`--seed`) et prend environ 5 s.

| Fichier | Contenu |
|---|---|
| `train.jsonl` | 6000 exemples avec leur `meta` (thème, langue, niveau de bruit, cas couverts) |
| `test.jsonl` | 499 exemples (un doublon de l'entraînement retiré) ; `meta.seen_topic` dit si le sujet existe aussi à l'entraînement |
| `train_chat.jsonl` | les messages system / user / assistant, prêts pour un SFT (TRL, Unsloth, Axolotl), perte sur la réponse seulement |
| `stats.json` | les répartitions |

**Méthode : génération inverse.**
1. On part de la note propre, écrite à la main par thème.
2. On la « dicte » : commandes, hésitations, autocorrections, phrases effacées, tags.
3. Whisper « l'entend » : homophones, ponctuation bancale, segments coupés, pauses, mots techniques mal entendus, génériques inventés.

La sortie attendue est construite en même temps que la dictée ; elle est donc juste par construction, et `validate.py` la vérifie.

**Le test est tenu à part.** Environ un sixième de chaque réserve n'apparaît qu'au test : sujets, plats, prénoms, phrases pièges. Sur les exemples de test, une poignée partage un sujet avec l'entraînement (`meta.seen_topic`). Environ 28 % des phrases longues du test existent aussi à l'entraînement : ce sont les réserves trop petites pour être coupées, comme les avis de lecture et les petites phrases en anglais.

**Limite : la variété du contenu.** Elle est bornée par ce qui a été écrit à la main : 97 sujets et environ 4 200 phrases distinctes. La structure et le bruit, eux, varient d'un exemple à l'autre. Si le modèle affiné apprend le contenu par cœur, ça se verra sur la tranche `topic=held-out` du banc d'essai. Il faudra alors écrire plus de sujets, plutôt que générer plus d'exemples.


## Le modèle : Luciole-1B-Instruct-1.1

- [`OpenLLM-France/Luciole-1B-Instruct-1.1`](https://huggingface.co/OpenLLM-France/Luciole-1B-Instruct-1.1), Apache 2.0, figé au commit `e047b084aa150060ac491f5cae728296d5dc4868`.
- Architecture Nemotron : 24 couches, 2048 de large, attention à 8 têtes K/V, MLP en relu² (sans porte), environ 1,3 milliard de paramètres. Les poids de sortie sont partagés avec ceux d'entrée.
- Vocabulaire de 128 000 tokens, modèle de chat ChatML (`<|im_start|>`, `<|im_end|>`), avec un prompt système par défaut que le nôtre remplace.
- Entraîné à la conversation presque seulement en anglais, alors que la base a vu 30 % de français : une raison de plus de l'affiner.

**Deux pièges de llama.cpp, réglés dans `train/` :**

1. **Le tokeniseur.** Luciole a un BPE à lui : élisions françaises découpées à part, guillemets normalisés, Metaspace. `convert_hf_to_gguf.py` s'arrête dessus (« BPE pre-tokenizer was not recognized »). Le GGUF officiel le déclare comme un tokeniseur SentencePiece ; `train/convert_luciole.py` fait de même. Mais llama.cpp découpe alors autrement que Hugging Face, comme le mesure `train/check_tokenizer.py` sur 100 exemples de test :
   - aucune conversation n'est découpée à l'identique ;
   - 12 % des transcripts seulement le sont ;
   - il y a 24 tokens de plus en moyenne, sur environ 920 ;
   - par exemple « Nouveau » donne `Nou‧ve‧au` au lieu d'un seul token.
   Le modèle n'a jamais vu ces découpages. Le banc d'essai tokenise donc lui-même, avec le tokeniseur Hugging Face, et envoie les ids à `llama-server` (`--hf-tokenizer`). L'appli devra faire de même : tokeniser en Dart, comme elle le fait déjà pour bge-micro, et passer des ids à llama.cpp.
2. **La couche de sortie.** Le chargeur Nemotron de llama.cpp exige `output.weight`. `convert_luciole.py` y recopie la matrice d'entrée, comme le GGUF officiel.

## Entraîner

`train/sft.py` fait un SFT avec transformers et peft, sans TRL. La perte ne porte que sur la réponse JSON et son `<|im_end|>`. Le prompt est celui du banc d'essai, mot pour mot.

| Réglage | LoRA (défaut) | Complet (`--full`) |
|---|---|---|
| Poids entraînés | adaptateur r = 64, α = 128, sur q/k/v/o et up/down | tous |
| Taux d'apprentissage | 2e-4, cosinus, 3 % de chauffe | 2e-5 |
| Lot | 4 séquences × 8 accumulations = 32 | idem |
| Époques | 3 | 3 (2 suffisent peut-être) |
| GPU | 24 Go (RTX 4090, L4, A10) | 48 Go ou plus (A6000, L40S, A100) |

Les tailles réelles, mesurées avec le tokeniseur de Luciole : environ 920 tokens par exemple, dont 760 de prompt système (masqués) et 130 de réponse, 1 070 au plus. Soit environ 5,5 M tokens par époque. Le meilleur point de contrôle (perte d'évaluation sur 200 exemples de test) est gardé.

### Avant de louer : le test à blanc

```bash
train/smoke_test.sh
```

Il fait toute la chaîne sur le CPU en 3 à 4 minutes, avec un Luciole minuscule : même architecture et même tokeniseur, poids aléatoires.
1. LoRA, fusion, entraînement complet.
2. Avec `LLAMA_CPP=/data/cephal-ml/llama.cpp`, export GGUF.

Prérequis : le venv `/data/cephal-ml/venv`, avec `torch` (CPU) et `train/requirements-train.txt`.

Ce qu'il a vérifié le 2026-12-05 :
- le masque de perte : la partie apprise est exactement la réponse attendue suivie de `<|im_end|>` ;
- le prompt système par défaut de Luciole n'apparaît pas ;
- le modèle fusionné rend les mêmes logits que modèle + adaptateur (écart 6e-7) ;
- le GGUF se charge dans `llama-server` et répond par les deux voies (chat et ids de tokens).

### Sur la machine GPU (runpod, vast.ai)

1. Sur ta machine : `train/pack.sh` écrit `/data/cephal-ml/upload/voice_structuring.tar.gz`. Il contient le code et les données synthétiques de `data/v2`, rien d'autre (la liste s'affiche).
2. Loue une machine avec une image PyTorch (CUDA) et 30 Go de disque. Copie l'archive (`scp -P <port> … root@<ip>:`).
3. Sur la machine :
   ```bash
   mkdir vs && tar -xzf voice_structuring.tar.gz -C vs && cd vs
   nohup bash train/gpu_run.sh > run.log 2>&1 &
   tail -f run.log
   ```
   `gpu_run.sh` fait le reste :
   - installe les dépendances ;
   - télécharge Luciole au commit figé ;
   - entraîne et fusionne ;
   - clone llama.cpp, exporte en GGUF Q4_K_M ;
   - emballe le résultat dans `results/lora-r64.tar.gz` : l'adaptateur, `run.json`, le journal des pertes et le GGUF.

   Pour un entraînement complet : `MODE=full bash train/gpu_run.sh`. D'autres réglages passent par `TRAIN_ARGS="--epochs 2 --lora-r 32"` et `RUN=<nom>`.
4. Rapatrie `results/*.tar.gz`, puis **arrête la machine** : elle est facturée tant qu'elle tourne.

**Coût, estimé :**
- Ce sont des estimations : le débit réel n'a pas été mesuré sur GPU.
- Le LoRA sur une carte de 24 Go devrait tourner entre 30 minutes et 1 heure 30 pour 3 époques. Le complet, environ 1 à 2 heures sur un A100.
- Aux prix courants de ces loueurs (quelques dizaines de centimes à 2 € de l'heure selon la carte), un essai coûte de l'ordre de 1 à 5 €. Vérifie le tarif au moment de louer.
- Le budget de 100 € laisse donc de la marge pour comparer LoRA et complet, et quelques réglages.

## Banc d'essai : modèle de base contre modèle affiné

Les deux modèles reçoivent le même prompt (`prompt.py`), au même format (GGUF Q4_K_M, exporté par le même script), servis par `llama-server` sur le CPU, la cible desktop.

```bash
# llama.cpp, compilé sur /data (le disque système est presque plein)
git clone --depth 1 https://github.com/ggml-org/llama.cpp /data/cephal-ml/llama.cpp
cmake -S /data/cephal-ml/llama.cpp -B /data/cephal-ml/llama.cpp/build -DLLAMA_CURL=OFF
cmake --build /data/cephal-ml/llama.cpp/build --target llama-server llama-quantize llama-tokenize -j 4

# le modèle de base → GGUF Q4_K_M (le modèle affiné arrive déjà en GGUF de la machine GPU)
LLAMA_CPP=/data/cephal-ml/llama.cpp PYTHON=/data/cephal-ml/venv/bin/python \
  train/export_gguf.sh /data/cephal-ml/models/luciole-1b-instruct /data/cephal-ml/models/base

# servir un modèle (4 threads, comme le i5 cible)
/data/cephal-ml/llama.cpp/build/bin/llama-server -m /data/cephal-ml/models/base-q4_k_m.gguf -c 4096 -t 4 -np 1 --port 8080
```

```bash
cd ia/voice_structuring
PY=/data/cephal-ml/venv/bin/python   # --hf-tokenizer a besoin de transformers
TOK=/data/cephal-ml/models/luciole-1b-instruct
# modèle de base : sans exemple, puis avec 2 exemples dans le prompt (un 1B en a souvent besoin)
$PY bench/run.py --hf-tokenizer $TOK --label base-q4 --out data/runs/base-q4.jsonl
$PY bench/run.py --hf-tokenizer $TOK --label base-q4-2shots --shots 2 --out data/runs/base-q4-2shots.jsonl
# modèle affiné, servi à la place du premier
$PY bench/run.py --hf-tokenizer $TOK --label finetuned-q4 --out data/runs/finetuned-q4.jsonl
# les 20 exemples faits à la main, en plus
$PY bench/run.py --hf-tokenizer $TOK --label finetuned-q4-seed --data examples/seed_v0.json --out data/runs/finetuned-q4-seed.jsonl

python3 bench/score.py --run data/runs/base-q4.jsonl
python3 bench/score.py --run data/runs/finetuned-q4.jsonl
python3 bench/compare.py data/runs/base-q4.score.json data/runs/finetuned-q4.score.json --out data/runs/compare.md
```

Options utiles de `run.py` :
- `--limit 100` pour un premier aperçu ;
- `--json-mode` pour contraindre le JSON côté serveur (base seulement) ;
- `--workers N` avec `llama-server -np N` ;
- sans `--hf-tokenizer`, la requête passe par `/v1/chat/completions` et la tokenisation de llama.cpp : utile pour mesurer ce que coûte le mauvais découpage.

Un run coupé reprend là où il s'était arrêté.

**Mesures, par tâche de la spec :**

| Tâche | Mesures |
|---|---|
| 1. Mise en forme | `1_structure` (types et imbrication des blocs, dans l'ordre), `1_structure_exact`, `1_title_sim` |
| 2. Commande ou contenu | `2_notes_with_command_left` (une commande restée dans le texte), `2_literal_kept` (les mots de commande cités sont gardés) |
| 3. Nettoyage | `3_chrf` (texte), `3_invented_word_rate` (mots absents du transcript et de la note attendue), `3_dropped_word_rate`, hésitations et artefacts restés ; `dates_accuracy` pour les `@date` |
| 4. Tags | précision, rappel, F1 exacts ; `4_tags_top_level_f1` sur le premier niveau (`cuisine` pour `cuisine/recette`) |
| 5. Faits | précision, rappel, F1, type et date des faits retrouvés, sources présentes dans le transcript, faits sur des notes qui ne doivent pas en avoir |
| Vitesse | secondes par note (moyenne, p90), tokens générés |

`composite` (0 à 100) est la moyenne des tâches qui s'appliquent à chaque note. `compare.py` en donne l'écart avec un intervalle à 95 % (bootstrap apparié), puis l'écart par tranche : thème, langue, niveau de bruit, phrase piège, sujet vu ou tenu à part.

**Vérifier le banc d'essai sans modèle :**

```bash
python3 bench/fake_server.py --mode gold --port 8099 &   # la note attendue : doit donner 100
python3 bench/run.py --endpoint http://127.0.0.1:8099/v1/chat/completions --label fake-gold --out /tmp/fake.jsonl
python3 bench/score.py --run /tmp/fake.jsonl
```

| Réponse factice | Composite |
|---|---|
| `gold` | 100 |
| `noisy` (structure aplatie, tags et faits perdus une fois sur deux) | 89,7 |
| `raw` (le transcript en un paragraphe) | 53,5 |

`raw` est le plancher que le modèle de base doit dépasser.

## Pauses et Whisper

`tools/whisper_pauses.py` transcrit un WAV avec `libwhisper_ggml.so` de l'appli, aux réglages de l'appli. Il affiche les pauses vues par les horodatages de Whisper, puis, avec `--chunked`, celles du découpage de l'audio aux silences. La mesure et sa conclusion sont dans `FORMAT.md` : seul le découpage donne des pauses justes. Les fichiers audio restent sur la machine.
