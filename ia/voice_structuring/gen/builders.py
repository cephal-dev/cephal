"""Note plans, one builder per kind of note. Each returns a render.Plan."""

import zlib

from . import dates
from .content import books, literal, perso, recipes, world
from .content.tags import NEW_TAGS
from .content.topics_en import ASIDES_EN, ASIDES_FR, TOPICS as TOPICS_EN
from .content.topics_fr import TOPICS as TOPICS_FR
from .render import Bullets, Heading, Item, Numbers, Para, Plan, Quote, Sentence, Todo, Todos, cap


# ---------------------------------------------------------------- held-out split

def held_out(key):
    """About one key in six goes to the test set only, so the test measures more than memory."""
    return zlib.crc32(key.encode()) % 6 == 0


def split_pool(pool, split, key=lambda x: str(x)):
    """The part of a pool for one split. A pool of three or more always keeps something on each side;
    a smaller one is shared (the test then marks those examples as seen, see generate.py)."""
    pool = list(pool)
    if len(pool) < 3:
        return pool
    test = [x for x in pool if held_out(key(x))]
    if not test:
        test = [min(pool, key=lambda x: zlib.crc32(key(x).encode()))]
    if len(test) == len(pool):
        test = test[:1]
    train = [x for x in pool if x not in test]
    return test if split == "test" else train


# ---------------------------------------------------------------- shared helpers

HEADINGS = {
    "fr": {"todo": ["Prochaines étapes", "À faire", "Ce qu'il reste à faire"], "context": ["Contexte", "Le problème", "Constat"],
           "ideas": ["Idées", "Pistes", "Questions ouvertes"], "ingredients": ["Ingrédients", "Les ingrédients"],
           "steps": ["Préparation", "Étapes", "La recette"], "tips": ["Astuces", "Remarques"]},
    "en": {"todo": ["Next steps", "To do", "What's left"], "context": ["Context", "The problem"],
           "ideas": ["Ideas", "Open questions"], "ingredients": ["Ingredients"], "steps": ["Method", "Steps"],
           "tips": ["Tips", "Notes"]},
}


def run(rng, items, lo, hi):
    """A run of consecutive items, in order."""
    n = min(len(items), rng.randint(lo, hi))
    start = rng.randint(0, len(items) - n)
    return items[start:start + n]


def subset(rng, items, lo, hi):
    """Some items, keeping their order."""
    n = min(len(items), rng.randint(lo, hi))
    keep = sorted(rng.sample(range(len(items)), n))
    return [items[i] for i in keep]


def paragraphs(rng, sentences, max_per=3):
    out, i = [], 0
    while i < len(sentences):
        n = rng.randint(1, max_per)
        out.append(Para([s if isinstance(s, Sentence) else Sentence(s) for s in sentences[i:i + n]]))
        i += n
    return out


def literal_sentence(rng, theme, lang, split):
    pools = literal.LITERAL_FR if lang == "fr" else literal.LITERAL_EN
    pool = pools.get(theme, []) + pools["*"]
    return rng.choice(split_pool(pool, split))


def add_literal(rng, parts, theme, lang, split, cases):
    """Puts one literal sentence in a paragraph (a new one when the note has none)."""
    sentence = Sentence(literal_sentence(rng, theme, lang, split))
    paras = [p for p in parts if isinstance(p, Para)]
    if paras and rng.random() < 0.8:
        para = rng.choice(paras)
        para.sentences.insert(rng.randint(0, len(para.sentences)), sentence)
    else:
        parts.insert(rng.randint(0, len(parts)), Para([sentence]))
    cases.append("contre-exemple-littéral")


def add_aside(rng, parts, lang, cases):
    paras = [p for p in parts if isinstance(p, Para)]
    if not paras:
        return None
    para = rng.choice(paras)
    other = "en" if lang == "fr" else "fr"
    text = rng.choice(ASIDES_EN if other == "en" else ASIDES_FR)
    para.sentences.insert(rng.randint(0, len(para.sentences)), Sentence(text, lang=other))
    cases.append("mélange-fr-en")
    return other


def dated_todos(rng, texts, lang, p_date=0.5):
    todos = []
    for text in texts:
        todos.append(Todo(text, dated=rng.random() < p_date, done=rng.random() < 0.05))
    return todos


# ---------------------------------------------------------------- idea notes (tech, politics, society, cooking ideas)

def from_topic(rng, recorded, lang, split, topic, theme, tags):
    cases = []
    sentences = list(topic["sentences"])
    parts = []
    has_items, has_steps = bool(topic.get("items")), bool(topic.get("steps"))
    shape = rng.choices(["reflection", "list", "todos", "plan", "sections", "ordinal"],
                        weights=[3, 3 * has_items, 2, 3 * has_steps, 2 * has_items, 1.5 * has_items])[0]
    chosen = run(rng, sentences, 2, 5)
    unused = [s for s in sentences if s not in chosen]
    H = HEADINGS[lang]
    if shape == "reflection":
        parts += paragraphs(rng, run(rng, sentences, 2, 6))
    elif shape == "list":
        parts += paragraphs(rng, chosen[:rng.randint(1, 3)])
        items = subset(rng, topic["items"], 3, 5)
        implicit = rng.random() < 0.35
        parts.append(Bullets([Item(i) for i in items], lead=topic["lead"] + ("," if implicit else ""), implicit=implicit))
        if rng.random() < 0.4 and len(chosen) > 3:
            parts.append(Para([Sentence(chosen[-1])]))
    elif shape == "todos":
        parts += paragraphs(rng, chosen[:rng.randint(1, 3)])
        parts.append(Todos(dated_todos(rng, subset(rng, topic["todos"], 1, 3), lang, 0.45)))
    elif shape == "plan":
        if rng.random() < 0.5:
            parts.append(Para([Sentence(chosen[0])]))
        steps = run(rng, topic["steps"], 3, 6)
        items = [Item(s) for s in steps]
        if rng.random() < 0.3:
            items[rng.randrange(len(items))].children.append(Item(rng.choice(
                ["vérifier que tout est bien copié", "noter ce qui coince", "demander de l'aide si besoin"] if lang == "fr"
                else ["check that everything was copied", "write down what goes wrong"])))
        parts.append(Numbers(items))
        if rng.random() < 0.5:
            parts.append(Todos(dated_todos(rng, subset(rng, topic["todos"], 1, 2), lang, 0.6)))
    elif shape == "sections":
        parts.append(Heading(rng.choice([1, 1, 2]), rng.choice(H["context"])))
        parts += paragraphs(rng, chosen[:rng.randint(1, 3)])
        level = rng.choice([1, 2])
        parts.append(Heading(level, topic["lead"]))
        parts.append(Bullets([Item(i) for i in subset(rng, topic["items"], 2, 4)]))
        if rng.random() < 0.6:
            parts.append(Heading(level, rng.choice(H["todo"])))
            parts.append(Todos(dated_todos(rng, subset(rng, topic["todos"], 1, 3), lang, 0.5)))
    else:  # ordinal
        parts.append(Para([Sentence(topic["lead"] + ".")]))
        parts.append(Numbers([Item(i) for i in subset(rng, topic["items"], 3, 4)], ordinal=True))
        if rng.random() < 0.5 and chosen:
            parts.append(Para([Sentence(chosen[-1])]))
    if rng.random() < 0.35:
        add_literal(rng, parts, theme, lang, split, cases)
    distractors = []
    if unused and rng.random() < 0.12:
        distractors = [rng.choice(unused)]
    return Plan(theme=theme, lang=lang, title=rng.choice(topic["titles"]), parts=parts, tag_chain=tags,
                topic=topic["id"], distractors=distractors, intro=rng.choice(topic.get("intro") or [None]),
                extra_tags=NEW_TAGS[lang], tech=theme == "tech" or "tech" in tags[-1], cases=cases)


def build_topic(rng, recorded, lang, split, theme):
    pool = TOPICS_FR if lang == "fr" else TOPICS_EN
    candidates = [t for t in pool if t["theme"] == theme] or [t for t in pool]
    topic = rng.choice(split_pool(candidates, split, key=lambda t: t["id"]))
    plan = from_topic(rng, recorded, lang, split, topic, theme, topic["tags"])
    if lang == "fr" and rng.random() < 0.2:
        add_aside(rng, plan.parts, lang, plan.cases)
    return plan


# ---------------------------------------------------------------- recipes

def build_recipe(rng, recorded, lang, split):
    cases = []
    if rng.random() < 0.2 and lang == "fr":
        idea = rng.choice(split_pool(recipes.COOKING_IDEAS_FR, split, key=lambda t: t["id"]))
        idea = dict(idea, theme="cuisine")
        return from_topic(rng, recorded, lang, split, idea, "cuisine", ["cuisine/idée", "cuisine"])
    dishes = recipes.DISHES_FR if lang == "fr" else recipes.DISHES_EN
    dish = rng.choice(split_pool(dishes, split, key=lambda d: d["id"]))
    H = HEADINGS[lang]
    ingredients = [Item(i) for i in subset(rng, dish["ingredients"], 3, 6)]
    if rng.random() < 0.2:
        target = rng.choice(ingredients)
        swaps = recipes.SWAPS_FR if lang == "fr" else recipes.SWAPS_EN
        target.wrong = rng.choice([s for s in swaps if s not in target.gold])
    steps = [Item(s + ".") for s in run(rng, dish["steps"], 3, 6)]
    notes = subset(rng, dish["notes"], 0, 2)
    parts = []
    shape = rng.choice(["headings", "headings", "implicit", "bare"])
    if shape == "headings":
        parts.append(Heading(1, rng.choice(H["ingredients"])))
        parts.append(Bullets(ingredients))
        parts.append(Heading(1, rng.choice(H["steps"])))
        parts.append(Numbers(steps, ordinal=rng.random() < 0.25))
        if notes:
            if rng.random() < 0.4:
                parts.append(Heading(2, rng.choice(H["tips"])))
            parts.append(Para([Sentence(n) for n in notes]))
    elif shape == "implicit":
        if notes and rng.random() < 0.5:
            parts.append(Para([Sentence(notes.pop(0))]))
        lead = rng.choice(recipes.LEADS_FR if lang == "fr" else recipes.LEADS_EN)
        for item in ingredients:
            item.wrong = None
        parts.append(Bullets(ingredients, lead=lead, implicit=True))
        parts.append(Numbers(steps, ordinal=rng.random() < 0.5))
        if notes:
            parts.append(Para([Sentence(n) for n in notes]))
    else:
        parts.append(Bullets(ingredients))
        parts.append(Numbers(steps))
        if notes:
            parts.append(Para([Sentence(n) for n in notes]))
    if rng.random() < 0.25:
        add_literal(rng, parts, "cuisine", lang, split, cases)
    intro = (f"Recette du {dish['name'].lower()}" if lang == "fr" and rng.random() < 0.3 else dish["name"])
    if lang == "fr" and intro.startswith("Recette du ") and dish["name"].split()[0] in ("Pâte", "Soupe", "Salade", "Tarte"):
        intro = "Recette de la " + dish["name"].lower()
    return Plan(theme="cuisine", lang=lang, title=dish["name"], parts=parts, tag_chain=["cuisine/recette", "cuisine"],
                topic=dish["id"], intro=intro, extra_tags=NEW_TAGS[lang], cases=cases)


# ---------------------------------------------------------------- book reviews

def build_book(rng, recorded, lang, split):
    cases = []
    if lang == "fr":
        parts_pool = books.TITLE_PARTS_FR
    else:
        parts_pool = books.TITLE_PARTS_EN
    head = rng.choice(split_pool(parts_pool["head"], split))
    tail = rng.choice(parts_pool["tail"])
    title = f"{head} {tail}"
    author = f"{rng.choice(split_pool(books.FIRST_NAMES, split))} {rng.choice(books.LAST_NAMES)}"
    genre_key = rng.choice(list(books.GENRES))
    genre = books.GENRES[genre_key]
    character = rng.choice(books.CHARACTERS if lang == "fr" else books.CHARACTERS_EN)
    if character.startswith("le "):
        of_character = "du " + character[3:]
    elif character.startswith("les "):
        of_character = "des " + character[4:]
    else:
        of_character = "de " + character
    fill = lambda s: s.replace("{dp}", of_character).replace("{p}", character)
    by = "de" if lang == "fr" else "by"
    parts = []
    opener = (f"C'est un {genre['fr']}." if lang == "fr" else f"It's a {genre['en']}.")
    opinions = [fill(s) for s in subset(rng, books.OPINIONS_FR if lang == "fr" else books.OPINIONS_EN, 1, 3)]
    genre_said = rng.random() < 0.5
    first = [Sentence(opener)] if genre_said else []
    if rng.random() < 0.5:
        phrase, day = dates.past(rng, recorded, lang)
        said = f"Je l'ai fini {phrase}." if lang == "fr" else f"I finished it {phrase}."
        first.insert(0, Sentence(said, fact={"kind": "event", "text": (f"A fini de lire {title} {by} {author}" if lang == "fr"
                                                                         else f"Finished reading {title} by {author}"),
                                             "date": day.isoformat()}))
    parts.append(Para(first + [Sentence(o) for o in opinions]))
    likes = [fill(x) for x in subset(rng, books.LIKES_FR if lang == "fr" else books.LIKES_EN, 2, 4)]
    if len(likes) >= 3 and rng.random() < 0.5:
        parts.append(Bullets([Item(x) for x in likes], lead=rng.choice(books.LEADS_LIKE[lang]), implicit=True))
    else:
        parts.append(Heading(2, "Points forts" if lang == "fr" else "What worked"))
        parts.append(Bullets([Item(x) for x in likes]))
    if rng.random() < 0.6:
        dislike = rng.choice(books.DISLIKES_FR if lang == "fr" else books.DISLIKES_EN)
        lead = rng.choice(books.LEADS_DISLIKE[lang]).rstrip(",")
        parts.append(Para([Sentence(f"{lead} : {dislike}." if lang == "fr" else f"{lead}: {dislike}.")]))
    quote_lang = lang
    if rng.random() < 0.35:
        quote_lang = "en" if (lang == "fr" and rng.random() < 0.4) else lang
        quotes = books.QUOTES_EN if quote_lang == "en" else books.QUOTES_FR
        intro = "Il y a une phrase que je veux garder." if lang == "fr" else "There's one line I want to keep."
        parts.append(Para([Sentence(intro)]))
        parts.append(Quote(rng.choice(quotes), lang=quote_lang))
        if quote_lang != lang:
            cases.append("mélange-fr-en")
    if rng.random() < 0.55:
        score = rng.randint(2, 5)
        said = rng.choice([f"Note {{{{{score} sur 5}}}}.", f"Je lui mets {{{{{score} sur 5}}}}."]) if lang == "fr" \
            else rng.choice([f"I'd give it {{{{{score} out of 5}}}}.", f"Rating, {{{{{score} out of 5}}}}."])
        fact = {"kind": "preference", "text": (f"A noté {title} {by} {author} {score} sur 5" if lang == "fr"
                                               else f"Rated {title} by {author} {score} out of 5")}
        parts.append(Para([Sentence(said, fact=fact)]))
    if rng.random() < 0.35:
        add_literal(rng, parts, "lecture", lang, split, cases)
    name = f"{title}, {by} {author}"
    intro = (f"Mon avis sur {title}, {by} {author}" if lang == "fr" else f"Review of {title} by {author}")
    # The genre's tag is only proposed when the genre is said.
    chain = [genre["tag"], "lecture"] if genre_said else ["lecture"]
    return Plan(theme="lecture", lang=lang, title=name, parts=parts, tag_chain=chain,
                topic=f"book-{head}", intro=rng.choice([intro, name]), extra_tags=NEW_TAGS[lang], cases=cases)


# ---------------------------------------------------------------- worldbuilding

def world_names(rng, n):
    names = []
    while len(names) < n:
        name = world.make_name(rng)
        if name not in names:
            names.append(name)
    return names


def build_world(rng, recorded, lang, split):
    cases = ["fiction"]
    world_name = world.make_name(rng)
    heard_world = world.heard(world_name)
    names = world_names(rng, 3)
    people = split_pool(world.PEOPLE, split)
    person = rng.choice(people)
    kinds = world.KINDS_FR if lang == "fr" else world.KINDS_EN
    kind = rng.choice(kinds)
    the = ("La" if kind in world.FEMININE else "Le") if lang == "fr" else "The"
    spelled_names = {}
    parts = []
    shape = rng.choice(["clans", "clans", "chapter", "lore"])

    def mention(name, first):
        """Gold and spoken forms of a name; a name spelled at its first mention keeps its spelling."""
        heard = world.heard(name)
        if first and heard != name and rng.random() < 0.6:
            spelled_names[name] = True
            sep = ", ça s'écrit " if lang == "fr" else ", spelled "
            return name, f"{heard}{rng.choice([', ', sep])}{world.spelled(name, rng)},"
        gold = name if spelled_names.get(name) else heard
        return gold, heard

    if shape == "clans":
        n = rng.randint(2, 3)
        roles = rng.sample(world.ROLES_FR if lang == "fr" else world.ROLES_EN, n)
        parts.append(Heading(2, f"Les {kind}s" if lang == "fr" else f"The {kind}s"))
        items = []
        for name, role in zip(names[:n], roles):
            gold, spoken = mention(name, True)
            if lang == "fr":
                g, s = f"{the} {kind} {gold}, qui {role}.", f"{the.lower()} {kind} {spoken} qui {role}"
            else:
                g, s = f"The {kind} {gold}, which {role}.", f"the {kind} {spoken} which {role}"
            item = Item(g)
            item.spoken = s
            if rng.random() < 0.4:
                detail = rng.choice(world.DETAILS_FR if lang == "fr" else world.DETAILS_EN).replace("{n}", person)
                item.children.append(Item(cap(detail) + "."))
            items.append(item)
        parts.append(Bullets(items))
        x, y = names[0], names[1]
        gx, sx = mention(x, False)
        gy, sy = mention(y, False)
        event = rng.choice(world.EVENTS_FR if lang == "fr" else world.EVENTS_EN)
        parts.append(Para([Sentence(event.format(x=gx, y=gy), spoken=event.format(x=sx, y=sy))]))
        title = (f"Les {kind}s de ⟦W⟧" if lang == "fr" else f"The {kind}s of ⟦W⟧")
    elif shape == "chapter":
        chapter = rng.randint(1, 12)
        scenes = [s.replace("{n}", person) for s in subset(rng, world.SCENES_FR if lang == "fr" else world.SCENES_EN, 2, 3)]
        sentences = [Sentence(s) for s in scenes]
        if rng.random() < 0.5:
            name = names[0]
            gold, spoken = mention(name, False)
            extra = (f"{the} {kind} {gold} n'apparaît pas encore dans ce chapitre." if lang == "fr"
                     else f"The {kind} {gold} doesn't show up yet in this chapter.")
            sentences.append(Sentence(extra, spoken=extra.replace(gold, spoken)))
        parts += paragraphs(rng, sentences, 2)
        title = (f"Roman, chapitre {chapter} : brouillon" if lang == "fr" else f"Novel, chapter {chapter}, draft")
    else:
        gold0, spoken0 = mention(names[0], True)
        detail = rng.choice(world.DETAILS_FR if lang == "fr" else world.DETAILS_EN).replace("{n}", person)
        role = rng.choice(world.ROLES_FR if lang == "fr" else world.ROLES_EN)
        if lang == "fr":
            s1g, s1s = f"{the} {kind} {gold0} {role}.", f"{the} {kind} {spoken0} {role}."
        else:
            s1g, s1s = f"The {kind} {gold0} {role}.", f"The {kind} {spoken0} {role}."
        parts.append(Para([Sentence(s1g, spoken=s1s), Sentence(cap(detail) + ".")]))
        title = (f"Notes sur ⟦W⟧" if lang == "fr" else f"Notes on ⟦W⟧")
    if spelled_names:
        cases.append("nom-épelé")
    if rng.random() < 0.3:
        add_literal(rng, parts, "worldbuilding", lang, split, cases)
    # A title naming the world is said: otherwise the model could not know the world's name.
    modes = ("command",) if "⟦W⟧" in title else ("command", "none")
    plan = Plan(theme="worldbuilding", lang=lang, title=title, parts=parts, tag_chain=["worldbuilding"],
                topic=f"world-{shape}", title_modes=modes, extra_tags=[], cases=cases)
    plan.proper = [world_name, world.heard(world_name), person] + names + [world.heard(n) for n in names]
    plan.world = {"name": world_name, "heard": heard_world, "tag": f"worldbuilding/{world_name.lower()}"}
    return plan


# ---------------------------------------------------------------- personal notes and facts

def fact_sentence(rng, recorded, lang, split):
    """A sentence that carries one fact about the user or the people around them."""
    P = rng.choice(split_pool(perso.PEOPLE if lang == "fr" else perso.PEOPLE_EN, split))
    city = rng.choice(perso.CITIES)
    kind = rng.choice(["help", "coffee", "dinner", "concert", "job", "met", "family", "birthday", "home", "work", "pref",
                       "love", "hate"])
    fr = lang == "fr"
    if kind == "help":
        act = rng.choice(perso.HELP_ACTS_FR if fr else perso.HELP_ACTS_EN)
        phrase, date, time = dates.resolve(rng, recorded, lang)
        said = f"J'ai promis à {P} de l'aider à {act} {phrase}." if fr else f"I promised {P} I'd help them {act} {phrase}."
        fact = {"kind": "commitment", "text": f"A promis à {P} de l'aider à {act}" if fr else f"Promised to help {P} {act}"}
        if date:
            fact["date"] = date.isoformat()
    elif kind == "coffee":
        phrase, month = dates.month_ahead(rng, recorded, lang)
        said = (f"On a dit avec {P} qu'on prendrait un café {phrase}." if fr else f"{P} and I said we'd grab a coffee {phrase}.")
        fact = {"kind": "commitment", "text": f"Café prévu avec {P}" if fr else f"Coffee planned with {P}", "date": month}
    elif kind == "dinner":
        phrase, day = dates.past(rng, recorded, lang)
        said = f"J'ai dîné avec {P} {phrase}." if fr else f"I had dinner with {P} {phrase}."
        fact = {"kind": "event", "text": f"A dîné avec {P}" if fr else f"Had dinner with {P}", "date": day.isoformat()}
    elif kind == "concert":
        band = rng.choice(perso.BANDS)
        phrase, day = dates.past(rng, recorded, lang)
        said = f"J'ai vu le concert de {band} {phrase}." if fr else f"I saw {band} in concert {phrase}."
        fact = {"kind": "event", "text": f"A vu le concert de {band}" if fr else f"Saw {band} in concert", "date": day.isoformat()}
    elif kind == "job":
        job = rng.choice(perso.JOBS_FR if fr else perso.JOBS_EN)
        said = f"{P} travaille comme {job} à {city}." if fr else f"{P} works as a {job} in {city}."
        fact = {"kind": "person", "text": f"{P} : {job} à {city}" if fr else f"{P}: {job} in {city}"}
    elif kind == "met":
        last = rng.choice(perso.LAST)
        job = rng.choice(perso.JOBS_FR if fr else perso.JOBS_EN)
        said = f"J'ai rencontré {P} {last}, qui est {job}." if fr else f"I met {P} {last}, who is a {job}."
        fact = {"kind": "person", "text": f"{P} {last} : {job}" if fr else f"{P} {last}: {job}"}
    elif kind == "family":
        said_who, label = rng.choice(perso.FAMILY_FR if fr else perso.FAMILY_EN)
        said = f"{said_who} vit maintenant à {city}." if fr else f"{said_who} lives in {city} now."
        fact = {"kind": "person", "text": f"{label} : vit à {city}" if fr else f"{label}: lives in {city}"}
    elif kind == "birthday":
        said_who, label = rng.choice(perso.FAMILY_FR if fr else perso.FAMILY_EN)
        age = rng.choice([30, 40, 50, 60, 18, 25, 70])
        phrase, date, _ = dates.resolve(rng, recorded, lang, allow_time=False)
        said = (f"{said_who} fête ses {{{{n:{age}}}}} ans {phrase}." if fr else f"{said_who} turns {{{{n:{age}}}}} {phrase}.")
        fact = {"kind": "event", "text": f"{label} : fête ses {age} ans" if fr else f"{label}: turns {age}"}
        if date:
            fact["date"] = date.isoformat()
    elif kind == "home":
        years = rng.randint(2, 15)
        said = f"J'habite à {city} depuis {{{{n:{years}}}}} ans." if fr else f"I've lived in {city} for {{{{n:{years}}}}} years."
        fact = {"kind": "place", "text": f"Habite à {city} depuis {years} ans" if fr else f"Has lived in {city} for {years} years"}
    elif kind == "work":
        said = f"Je travaille maintenant à {city}." if fr else f"I work in {city} now."
        fact = {"kind": "place", "text": f"Travaille à {city}" if fr else f"Works in {city}"}
    elif kind == "pref":
        pref = rng.choice(perso.PREFS_FR if fr else perso.PREFS_EN)
        pref = pref[0] if isinstance(pref, tuple) else pref
        said = f"Je préfère {pref}." if fr else f"I prefer {pref}."
        fact = {"kind": "preference", "text": f"Préfère {pref}" if fr else f"Prefers {pref}"}
    elif kind == "love":
        x = rng.choice(perso.LOVES_FR if fr else perso.LOVES_EN)
        said = f"J'adore {x}." if fr else f"I love {x}."
        fact = {"kind": "preference", "text": f"Adore {x}" if fr else f"Loves {x}"}
    else:
        x = rng.choice(perso.HATES_FR if fr else perso.HATES_EN)
        said = f"Je déteste {x}." if fr else f"I hate {x}."
        fact = {"kind": "preference", "text": f"Déteste {x}" if fr else f"Hates {x}"}
    return Sentence(said, fact=fact)


def no_fact_sentence(rng, lang):
    return Sentence(rng.choice(perso.NO_FACT_FR if lang == "fr" else perso.NO_FACT_EN))


def build_perso(rng, recorded, lang, split):
    cases = []
    fr = lang == "fr"
    shape = rng.choices(["todos", "shopping", "people", "memo"], weights=[4, 1.5, 2.5, 2])[0]
    parts = []
    tags = ["perso"]
    if shape == "todos":
        texts = subset(rng, split_pool(perso.TODOS_FR if fr else perso.TODOS_EN, split), 2, 5)
        todos = dated_todos(rng, texts, lang, 0.6)
        if rng.random() < 0.15:
            text, prefix = rng.choice(perso.OBJECT_TODOS_FR if fr else perso.OBJECT_TODOS_EN)
            todos.insert(rng.randint(0, len(todos)), Todo(text, dated=True, object_date=True, object_prefix=prefix))
        parts.append(Todos(todos))
        if rng.random() < 0.4:
            parts.append(Para([fact_sentence(rng, recorded, lang, split)]))
        if rng.random() < 0.15:
            parts.append(Para([no_fact_sentence(rng, lang)]))
            cases.append("sensible")
        title = rng.choice(["Liste pour le week-end", "À faire cette semaine", "Choses à régler", "Démarches en cours"] if fr
                           else ["Weekend list", "This week", "Things to sort out"])
    elif shape == "shopping":
        items = [Item(i) for i in subset(rng, perso.SHOPPING_FR if fr else perso.SHOPPING_EN, 3, 7)]
        implicit = rng.random() < 0.5
        lead = rng.choice(["Il faut acheter", "Pour les courses il faut", "À acheter,"] if fr else ["We need", "To buy,"])
        if implicit:
            parts.append(Bullets(items, lead=lead, implicit=True))
        else:
            parts.append(Bullets(items))
        if rng.random() < 0.3:
            parts.append(Todos(dated_todos(rng, subset(rng, perso.TODOS_FR if fr else perso.TODOS_EN, 1, 2), lang, 0.5)))
        title = "Liste de courses" if fr else "Shopping list"
        tags = ["perso/courses", "perso"]
    elif shape == "people":
        sentences = [fact_sentence(rng, recorded, lang, split) for _ in range(rng.randint(1, 3))]
        if rng.random() < 0.3:
            sentences.insert(rng.randint(0, len(sentences)), no_fact_sentence(rng, lang))
            cases.append("sensible")
        parts += paragraphs(rng, sentences, 2)
        if rng.random() < 0.35:
            parts.append(Todos(dated_todos(rng, subset(rng, perso.TODOS_FR if fr else perso.TODOS_EN, 1, 2), lang, 0.6)))
        title = rng.choice(["Nouvelles des proches", "Notes de la semaine", "À retenir", "Pense-bête"] if fr
                           else ["News from friends", "Notes of the week", "To remember"])
        tags = ["perso/famille", "perso"]
    else:
        sentence = fact_sentence(rng, recorded, lang, split) if rng.random() < 0.6 else no_fact_sentence(rng, lang)
        parts.append(Para([sentence]))
        title = rng.choice(["Pense-bête", "À retenir", "Petite note"] if fr else ["Reminder", "Quick note"])
    if any(isinstance(p, Para) and any(s.fact for s in p.sentences) for p in parts):
        cases.append("faits")
    if rng.random() < 0.3:
        add_literal(rng, parts, "perso", lang, split, cases)
    return Plan(theme="perso", lang=lang, title=title, parts=parts, tag_chain=tags, topic=f"perso-{shape}",
                title_modes=("command", "none", "intro"), intro=title, extra_tags=NEW_TAGS[lang], cases=cases)
