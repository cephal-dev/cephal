"""Tags a user could have, and how a tag is said."""

TAG_UNIVERSE = [
    "tech", "tech/ia", "tech/cephal", "tech/linux", "tech/selfhost", "tech/dev", "tech/hardware",
    "politique", "politique/europe", "politique/local", "société", "société/travail", "société/écologie",
    "société/éducation", "société/ville", "cuisine", "cuisine/recette", "cuisine/idée", "cuisine/pâtisserie",
    "lecture", "lecture/sf", "lecture/essai", "lecture/roman", "lecture/fantasy", "lecture/polar",
    "worldbuilding", "perso", "perso/famille", "perso/maison", "perso/courses", "perso/admin", "projets",
    "idées", "voyage", "sport", "musique", "jardin", "santé", "finances", "travail", "écriture",
]

# How a top-level tag can be said in English (a French user dictating in English).
EN_SYNONYMS = {
    "société": ["society"], "cuisine": ["cooking", "food"], "lecture": ["reading", "books"],
    "politique": ["politics"], "perso": ["personal"], "idées": ["ideas"], "voyage": ["travel"],
    "jardin": ["garden"], "travail": ["work"], "écriture": ["writing"], "projets": ["projects"],
    "recette": ["recipe"], "ia": ["AI"], "famille": ["family"], "maison": ["house", "home"],
}

NEW_TAGS = {
    "fr": ["productivité", "lowtech", "vélo", "jeux", "cinéma", "photo", "bricolage", "philosophie",
           "histoire", "économie", "urbanisme", "rando", "podcast", "énergie", "langues", "apprentissage",
           "mobilité", "habitudes", "méditation", "café", "fermentation", "boulangerie", "nostalgie",
           "transmission", "numérique", "logement", "climat", "démocratie", "outils", "carnet"],
    "en": ["productivity", "lowtech", "cycling", "games", "cinema", "photography", "diy", "philosophy",
           "history", "economics", "habits", "learning", "tools", "energy", "privacy", "remote"],
}


def spoken_tag(rng, tag, existing, lang, world=None):
    """One way of saying an existing tag that still points at it without doubt."""
    parts = tag.split("/")
    if world and tag == world["tag"]:
        return f"worldbuilding {world['heard']}"
    leaves = [t.split("/")[-1] for t in existing]
    tops = {t for t in existing if "/" not in t}
    forms = []
    if len(parts) == 1:
        forms.append(tag)
        if lang == "en" and tag in EN_SYNONYMS:
            forms += EN_SYNONYMS[tag]
    else:
        parent, leaf = parts[0], parts[-1]
        forms += [f"{parent} {leaf}", f"{parent} {leaf}", f"{parent} slash {leaf}"]
        if leaves.count(leaf) == 1 and leaf not in tops:
            forms.append(leaf)
        if lang == "en" and leaf in EN_SYNONYMS:
            forms.append(f"{EN_SYNONYMS.get(parent, [parent])[0]} {EN_SYNONYMS[leaf][0]}")
    said = rng.choice(forms)
    if said in ("ia", "sf", "ai"):
        said = said.upper()
    if " ia" in said or " sf" in said:
        said = said.replace(" ia", " IA").replace(" sf", " SF")
    return said
