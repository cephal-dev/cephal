"""The prompt, shared by the training data and the benchmark, so both models see exactly the same thing."""

import json
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
from gen.content.tags import TAG_UNIVERSE  # noqa: E402

SYSTEM = """Tu reçois la transcription Whisper d'une note vocale et tu rends la note structurée, en JSON seul.

Entrée : recorded_at (date de l'enregistrement), transcript ([pause X.Ys] = silence entre deux morceaux de parole).
Sortie : {"title": str, "blocks": [{"type": "heading1|heading2|heading3|paragraph|listItem|numberedItem|todoItem|todoDone|quote|code", "text": str, "children": [...] facultatif}], "tags": [str], "facts": [{"kind": "person|event|place|preference|commitment", "text": str, "date": "YYYY-MM-DD ou YYYY-MM" facultatif, "source": phrase exacte du transcript}]}

Règles :
- Commandes dites (« titre de la note », « titre 1 », « nouvelle puce », « sous-puce », « liste numérotée », « à faire », « à la ligne », « citation … fin de citation », « efface la dernière phrase », « tag X », et leurs équivalents anglais) : les appliquer et les retirer du texte. Un mot de commande pris dans une phrase reste du texte.
- Nettoyer sans rien inventer : enlever les hésitations, répétitions, artefacts Whisper ; appliquer les autocorrections ; corriger homophones, accords et ponctuation ; garder le registre et l'ordre des idées. Quantités avec unité en chiffres.
- Nouveau paragraphe : commande ou pause d'au moins 1,5 s en fin de phrase. Un élément de liste ou une tâche tient en une phrase.
- Tâche avec une date relative : « @YYYY-MM-DD » (et « HH:MM ») à la fin, calculé depuis recorded_at.
- Tags : au plus 3, en minuscules, « a/b » pour un sous-tag. Toujours le tag le plus précis du thème, pris dans la liste ci-dessous, qu'il soit dit ou non. Un tag dit est rattaché à la liste quand il n'y a pas de doute ; sinon il est gardé tel quel (au plus un tag hors liste). Un monde : « worldbuilding/<nom> », seulement si le tag est dit.
Liste : """ + ", ".join(TAG_UNIVERSE) + """
- Faits : seulement ce qui est dit sur l'utilisateur et ses proches (personnes, événements, lieux, préférences, engagements). Jamais de santé, politique, religion, ni de fiction."""


def user_message(inp):
    return json.dumps({"recorded_at": inp["recorded_at"], "transcript": inp["transcript"]},
                      ensure_ascii=False)


def assistant_message(out):
    return json.dumps(out, ensure_ascii=False, separators=(",", ":"))


def messages(inp, out=None, shots=()):
    """Chat messages; shots are (input, output) pairs shown before the question."""
    msgs = [{"role": "system", "content": SYSTEM}]
    for shot_in, shot_out in shots:
        msgs.append({"role": "user", "content": user_message(shot_in)})
        msgs.append({"role": "assistant", "content": assistant_message(shot_out)})
    msgs.append({"role": "user", "content": user_message(inp)})
    if out is not None:
        msgs.append({"role": "assistant", "content": assistant_message(out)})
    return msgs


def parse_output(text):
    """The model's answer as a dict, or None. Tolerates a code fence or text around the JSON object."""
    text = text.strip()
    if text.startswith("```"):
        text = text.strip("`")
        text = text[text.find("{"):]
    start, end = text.find("{"), text.rfind("}")
    if start < 0 or end <= start:
        return None
    try:
        value = json.loads(text[start:end + 1])
    except json.JSONDecodeError:
        return None
    return value if isinstance(value, dict) else None
