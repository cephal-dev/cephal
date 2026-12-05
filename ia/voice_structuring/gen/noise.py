"""The mistakes Whisper base makes, added to a clean spoken text.

Only mistakes that the context can undo: a grammatical homophone (« a » / « à »), a verb ending
(« pour mangé »), a lost plural after a determiner, a misheard technical word in a technical note.
Never a swap between two words that would both be right (« ses » / « ces »): the model would learn to guess.
"""

import re

WORD = re.compile(r"[\w'’-]+", re.UNICODE)

FR_SWAPS = {
    "à": ["a"], "a": ["à"], "est": ["et"], "et": ["est"], "sont": ["son"], "son": ["sont"],
    "ont": ["on"], "on": ["ont"], "où": ["ou"], "ou": ["où"], "c'est": ["s'est"], "s'est": ["c'est"],
    "peut": ["peu"], "peu": ["peut"], "ça": ["sa"], "sa": ["ça"], "là": ["la"], "quelle": ["quel"],
    "leurs": ["leur"], "cette": ["cet"], "tous": ["tout"], "ces": ["c'est"], "mes": ["mais"],
}
EN_SWAPS = {
    "their": ["there"], "there": ["their"], "it's": ["its"], "its": ["it's"], "your": ["you're"],
    "you're": ["your"], "than": ["then"], "too": ["to"], "who's": ["whose"], "we're": ["were"],
}
INFINITIVE_AFTER = {"pour", "de", "d'", "à", "va", "vais", "vas", "faut", "peux", "peut", "veux", "veut",
                    "dois", "doit", "sans", "aller", "faire", "pouvoir", "savoir", "essayer", "arrêter"}
PARTICIPLE_AFTER = {"a", "ai", "as", "avons", "avez", "ont", "été", "j'ai", "on", "est", "sont"}
PLURAL_AFTER = {"les", "des", "mes", "tes", "ses", "ces", "nos", "vos", "leurs", "plusieurs", "quelques"}
NOT_VERBS = {
    "papier", "dernier", "premier", "cahier", "métier", "quartier", "clavier", "fichier", "hiver", "mer",
    "fer", "cher", "hier", "super", "enfer", "ver", "poster", "laser", "cancer", "dossier", "chantier",
    "panier", "boulanger", "boucher", "plombier", "sorcier", "guerrier", "février", "janvier", "calendrier",
    "escalier", "collier", "atelier", "glacier", "foyer", "loyer", "danger", "étranger", "léger", "verger",
    "berger", "routier", "pommier", "olivier", "sentier", "grenier", "cuisinier", "bouclier", "palier",
    "tablier", "acier", "entier", "particulier", "régulier", "singulier", "familier", "fier", "amer",
    "frontier", "server", "player", "docker", "computer", "user", "power", "never", "over", "after", "under",
    "other", "number", "laptop", "linker", "manager", "partner", "builder", "rider", "leader", "parser",
    "fermier", "pâtissier", "cerisier", "mûrier", "écolier", "officier", "conseiller", "gibier", "évier",
    "saladier", "beurrier", "poivrier", "sucrier", "potager", "oranger", "voilier", "épicier", "ouvrier",
}
NOT_PARTICIPLES = {"été", "côté", "café", "santé", "société", "beauté", "qualité", "réalité", "liberté", "sécurité",
                   "activité", "clé", "idée", "année", "journée", "soirée", "entrée", "durée", "pensée", "musée",
                   "lycée", "armée", "arrivée", "fumée", "vallée", "poupée", "marée", "allée", "épée", "assemblée"}
PLURAL_END = re.compile(r"(es|ts|ns|rs|ls|ds|és|ées|ux)$")
NOT_PLURALS = {"temps", "alors", "toujours", "ailleurs", "moins", "dans", "sans", "vers", "plusieurs", "leurs",
               "après", "depuis", "ensuite", "dehors", "parfois", "certes", "volontiers", "jadis", "mieux", "deux",
               "ceux", "eux", "vieux", "heureux", "sérieux", "mieux", "lieux", "jeux", "yeux", "cheveux", "prix"}
# Canonical word in a technical note → what Whisper base writes for it. Applied only to tech notes.
TECH_MISHEARD = {
    "Flutter": ["flotteur", "fluteur", "Fleuter"],
    "Cephal": ["Céphale", "céphale", "Séphal", "Cephale"],
    "GitHub": ["guitte hub", "Git Hub", "git-hub"],
    "JSON": ["Jason", "jason", "jeyson"],
    "SQLite": ["SQL light", "SQL lite", "S Q light"],
    "Postgres": ["Post-gress", "postgresse", "Postgresse"],
    "Kubernetes": ["Cubernetes", "cube Ernest", "Kubernétisse"],
    "Docker": ["dockeur", "Dokeur", "doker"],
    "Obsidian": ["obsidienne", "Obsidienne"],
    "Wayland": ["Waylande", "way land", "Wail and"],
    "llama.cpp": ["lama CPP", "lama point CPP", "llama cpp", "lama.cpp"],
    "Whisper": ["wisper", "Wispeur", "whisker"],
    "LLM": ["elle elle aime", "LLN", "L.L.M."],
    "LLMs": ["elle elle aime", "LLN", "L.L.M."],
    "fine-tuning": ["fine tuning", "faïne tuning", "fine tunning"],
    "Raspberry Pi": ["Raspberry pie", "raspberry pi", "Rasberry Pi"],
    "Immich": ["Imiche", "immiche", "Himmich"],
    "Syncthing": ["sink thing", "Sync thing", "Sinthing"],
    "Neovim": ["néo vim", "Néovim", "neo vim"],
    "ONNX": ["onyx", "Onyx", "ONX"],
    "Ollama": ["Oh lama", "olama", "Olama"],
    "Tailscale": ["tail scale", "Taille scale", "Tél scale"],
    "Hugging Face": ["hugging fesse", "Hugging face", "Huggin Face"],
    "embeddings": ["en bédding", "embédings", "imbeddings"],
    "Rust": ["Reust", "rust", "Rost"],
    "Kotlin": ["Cotline", "Kot lin", "kotline"],
    "Nextcloud": ["Next cloud", "next claude", "Nextclaude"],
    "Home Assistant": ["home assistant", "Home Assistante", "Om assistant"],
    "WireGuard": ["wire guard", "Waïr guard", "wireguarde"],
    "Proxmox": ["Proxe mox", "proxmoxe", "Proc smox"],
    "CRDT": ["CRDT", "C.R.D.T.", "céerdété"],
    "ThinkPad": ["think pad", "Thinkpade", "Tink pad"],
    "PyTorch": ["Pie torch", "pytorche", "Paille torch"],
    "Mistral": ["mistral", "Mistrale"],
    "Linux": ["linux", "Linuxe", "Lunix"],
    "Firefox": ["fire fox", "Fire Fox", "firefoxe"],
    "Signal": ["signal", "Signale"],
    "Mastodon": ["mastodonte", "Mastodonte", "masto done"],
}
FILLERS = {"fr": ["euh", "euh", "euh", "heu", "hum", "bah"], "en": ["uh", "um", "uh", "hmm"]}
OPENERS = {"fr": ["Bon,", "Alors,", "Bon alors,", "Voilà,", "Bon bah,"], "en": ["So,", "Okay so,", "Right,", "Well,"]}


def _case_like(src, dst):
    return dst[:1].upper() + dst[1:] if src[:1].isupper() else dst


def _rewrite_words(text, decide):
    """Calls decide(previous_word_lower, word) for every word; it returns a replacement or None."""
    out, last, prev = [], 0, ""
    for m in WORD.finditer(text):
        word = m.group(0)
        new = decide(prev, word)
        out.append(text[last:m.start()])
        out.append(word if new is None else new)
        last = m.end()
        prev = word.lower()
    out.append(text[last:])
    return "".join(out)


def homophones(text, rng, rate, lang):
    """Swaps homophones and verb endings, each opportunity taken with probability `rate`."""
    if rate <= 0:
        return text

    def decide(prev, word):
        low = word.lower().replace("’", "'")
        swaps = FR_SWAPS if lang == "fr" else EN_SWAPS
        if low in swaps and rng.random() < rate:
            return _case_like(word, rng.choice(swaps[low]))
        if lang != "fr" or not word.isalpha() or len(low) < 5 or low in NOT_VERBS:
            return None
        if low.endswith("er") and prev in INFINITIVE_AFTER and rng.random() < rate:
            return word[:-2] + rng.choice(["é", "é", "ez"])
        if prev in PARTICIPLE_AFTER and low not in NOT_PARTICIPLES and rng.random() < rate:
            if low.endswith("é"):
                return word[:-1] + "er"
            if low.endswith(("ée", "és")):
                return word[:-1]
            if low.endswith("ées"):
                return word[:-2]
        if low.endswith("ait") and rng.random() < rate * 0.5:
            return word[:-1] + "s"
        if PLURAL_END.search(low) and low not in NOT_PLURALS and prev in PLURAL_AFTER and rng.random() < rate * 0.6:
            return word[:-1]
        return None

    return _rewrite_words(text, decide)


def mishear_tech(text, rng, rate):
    for canonical, variants in TECH_MISHEARD.items():
        pattern = re.compile(r"(?<![\w-])" + re.escape(canonical) + r"(?![\w-])")
        text = pattern.sub(lambda m: rng.choice(variants) if rng.random() < rate else m.group(0), text)
    return text


def fillers(text, rng, rate, lang):
    """Hesitations inside a sentence: « euh », a repeated short word (« le, le »)."""
    if rate <= 0:
        return text
    words = text.split(" ")
    out = []
    for i, word in enumerate(words):
        if i and rng.random() < rate * 0.35:
            out.append(rng.choice(FILLERS[lang]) + rng.choice([",", "", ""]))
        if 0 < len(word) <= 3 and word.isalpha() and word.islower() and rng.random() < rate * 0.2:
            out.append(word + rng.choice([",", ""]))
        out.append(word)
    return " ".join(out)


def opener(rng, lang):
    return rng.choice(OPENERS[lang])


def punctuation(text, rng, rate):
    """Commas lost or added, question marks lost."""
    if rate <= 0:
        return text
    text = re.sub(r",(?= )", lambda m: "" if rng.random() < rate else ",", text)
    text = re.sub(r" :", lambda m: "" if rng.random() < rate else " :", text)
    text = re.sub(r" ;", lambda m: "," if rng.random() < 0.7 else " ;", text)
    text = text.replace("« ", "").replace(" »", "").replace("“", "").replace("”", "")
    if rng.random() < rate:
        text = text.replace("?", ".")
    return text
