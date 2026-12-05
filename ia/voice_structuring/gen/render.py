"""From a clean note plan to (Whisper-like transcript, expected note).

The note is planned first (what the user means), then said (commands, hesitations, corrections),
then heard (Whisper's mistakes, pauses, punctuation). The expected output is built from the plan and
from the choices made while saying it, so input and output always agree.
"""

import re
from dataclasses import dataclass, field

from . import dates, noise
from .numbers import words
from .content.tags import spoken_tag, TAG_UNIVERSE

# ---------------------------------------------------------------- plan

@dataclass
class Sentence:
    gold: str
    fact: dict = None          # {"kind", "text", "date"?}: the source is filled in once heard
    lang: str = None           # None: the note's language
    spoken: str = None         # when it is said differently from the gold text


@dataclass
class Item:
    gold: str
    children: list = field(default_factory=list)
    wrong: str = None          # said first, then corrected: « du beurre, non, de l'huile »
    spoken: str = None         # when it is said differently (a name spelled out)


@dataclass
class Todo:
    gold: str                  # verb phrase without date
    dated: bool = False        # a relative date is said with it
    object_date: bool = False  # the date belongs to the object (« le train de vendredi »): no @date
    object_prefix: str = ""    # « pour Lyon du » etc. said before an object date
    done: bool = False
    fact: dict = None          # a fact this task carries ({"kind", "text"}; its date is the task's)


@dataclass
class Heading:
    level: int
    text: str


@dataclass
class Para:
    sentences: list


@dataclass
class Bullets:
    items: list
    lead: str = None           # « Il faut », said before an implicit list
    implicit: bool = False


@dataclass
class Numbers:
    items: list
    ordinal: bool = False      # « premièrement… deuxièmement… » instead of commands


@dataclass
class Todos:
    todos: list


@dataclass
class Quote:
    text: str
    lang: str = None


@dataclass
class Plan:
    theme: str
    lang: str
    title: str
    parts: list
    tag_chain: list                         # tags that fit the theme, most specific first
    topic: str = ""
    distractors: list = field(default_factory=list)   # sentences said then erased
    title_modes: tuple = ("command", "intro", "none")
    intro: str = None                       # a spoken intro that is the title (« Idée pour Cephal »)
    world: dict = None                      # worldbuilding: {"name", "heard", "tag"}
    extra_tags: list = field(default_factory=list)
    tech: bool = False
    cases: list = field(default_factory=list)


# ---------------------------------------------------------------- commands

CMD = {
    "fr": {
        "title": ["Titre de la note, {}", "Titre de la note : {}", "Titre de la note. {}", "Titre, {}"],
        "h1": ["Titre 1, {}", "Titre un, {}", "Titre 1. {}", "Grand titre, {}"],
        "h2": ["Titre 2, {}", "Sous-titre, {}", "Titre deux, {}"],
        "h3": ["Titre 3, {}", "Titre trois, {}"],
        "bullet": ["Nouvelle puce, {}", "Nouvelle puce, {}", "Puce, {}", "Nouvelle puce. {}", "Tiret, {}"],
        "sub": ["Sous-puce, {}", "Sous puce, {}", "Sous-puce. {}"],
        "num_first": ["Liste numérotée, {}", "Liste numérotée. {}"],
        "num_next": ["Numéro suivant, {}", "Numéro suivant. {}", "Point suivant, {}"],
        "ordinals": [["Premièrement", "Deuxièmement", "Troisièmement", "Quatrièmement", "Cinquièmement", "Sixièmement"],
                     ["Premier point", "Deuxième point", "Troisième point", "Quatrième point", "Cinquième point", "Sixième point"]],
        "todo": ["À faire, {}", "À faire, {}", "À faire : {}", "Affaire, {}", "Tâche, {}", "Todo, {}"],
        "done": ["Tâche faite, {}", "Déjà fait, {}", "Fait, {}"],
        "quote": [("Citation, {}", " Fin de citation."), ("Ouvrez les guillemets, {}", " Fermez les guillemets."),
                  ("Citation : {}", " Fin de la citation."), ("Citation, {}", "")],
        "para": ["À la ligne.", "À la ligne.", "Point à la ligne.", "Nouveau paragraphe.", "Retour à la ligne."],
        "end_list": ["Fin de la liste.", "Fin de liste."],
        "delete": ["Non, efface la dernière phrase.", "Efface la dernière phrase.", "Supprime la dernière phrase.",
                   "Annule la dernière phrase.", "Non, efface ça."],
        "tag": ["Tag {}.", "Tag {}.", "Hashtag {}.", "Tag, {}."],
        "tags2": ["Tags {} et {}.", "Tag {}, tag {}.", "Tag {} et tag {}."],
        "correct": ["non", "euh non", "non pardon", "pardon", "enfin non", "non, plutôt"],
        "and": "et",
    },
    "en": {
        "title": ["Note title, {}", "Title, {}", "Note title. {}"],
        "h1": ["Heading, {}", "Heading one, {}", "Heading 1, {}"],
        "h2": ["Subheading, {}", "Heading two, {}", "Heading 2, {}"],
        "h3": ["Heading three, {}", "Heading 3, {}"],
        "bullet": ["Bullet, {}", "New bullet, {}", "Bullet point, {}"],
        "sub": ["Sub bullet, {}", "Sub-bullet, {}"],
        "num_first": ["Numbered list, {}", "Numbered list. {}"],
        "num_next": ["Next number, {}", "Next item, {}"],
        "ordinals": [["First", "Second", "Third", "Fourth", "Fifth", "Sixth"],
                     ["Point one", "Point two", "Point three", "Point four", "Point five", "Point six"]],
        "todo": ["To do, {}", "Todo, {}", "Task, {}"],
        "done": ["Done task, {}", "Already done, {}"],
        "quote": [("Quote, {}", " End quote."), ("Open quote, {}", " Close quote."), ("Quote, {}", "")],
        "para": ["New line.", "New paragraph.", "Next paragraph."],
        "end_list": ["End of list.", "End list."],
        "delete": ["Scratch that.", "Delete the last sentence.", "Strike that.", "No, delete that."],
        "tag": ["Tag {}.", "Hashtag {}."],
        "tags2": ["Tags {} and {}.", "Tag {}, tag {}."],
        "correct": ["no", "uh no", "sorry", "I mean", "no wait"],
        "and": "and",
    },
}

HALLUCINATED_END = [
    "Sous-titres réalisés par la communauté d'Amara.org", "Merci d'avoir regardé cette vidéo !",
    "Sous-titrage ST' 501", "Sous-titrage Société Radio-Canada", "Merci.", "Abonnez-vous !",
    "Thanks for watching!", "[BLANK_AUDIO]",
]


def cap(text):
    return text[:1].upper() + text[1:] if text else text


def low(text):
    """Lower-cases the first letter unless the word is a name, « I » or an acronym (Whisper keeps those)."""
    if not text:
        return text
    first = text.split(" ", 1)[0].rstrip(",.:;")
    if first in KEEP_CASE or first in PROPER_NOUNS or (len(first) > 1 and first[1:2].isupper()):
        return text
    return text[:1].lower() + text[1:]


KEEP_CASE = {"I", "I'm", "I've", "I'd", "I'll"}
PROPER_NOUNS = set()   # filled by the generator: people, places, invented names


def end_dot(text):
    return text if text[-1:] in ".?!…" else text + "."


def strip_end(text):
    return text.rstrip(" .")


# ---------------------------------------------------------------- said

@dataclass
class Utt:
    text: str                 # content as said (clean), before Whisper
    lead: str = ""            # command said before the content
    tail: str = ""            # command said after it
    before: str = "any"       # boundary before it: same paragraph / new paragraph / anything
    content: bool = True      # Whisper's content noise applies
    fact: dict = None
    lang: str = "fr"
    hallucination: bool = False


class Ctx:
    def __init__(self, rng, recorded, lang, cmd_lang, plan):
        self.rng, self.recorded, self.lang, self.cmd_lang = rng, recorded, lang, cmd_lang
        self.plan = plan
        r = rng.random()
        self.level = "clean" if r < 0.2 else ("light" if r < 0.7 else "heavy")
        lv = {"clean": 0, "light": 1, "heavy": 2}[self.level]
        self.rate_h = [0.0, 0.06, 0.16][lv]
        self.rate_fill = [0.02, 0.08, 0.16][lv]
        self.rate_punct = [0.1, 0.3, 0.6][lv]
        self.rate_runon = [0.05, 0.2, 0.45][lv]
        self.rate_lower = [0.05, 0.15, 0.35][lv]
        self.rate_tech = [0.3, 0.5, 0.8][lv]
        self.rate_correct = 0.12
        # Pauses come from cutting the audio at its silences before Whisper (tools/whisper_pauses.py
        # --chunked): Whisper's own timestamps do not show them. A few notes have none, so that the
        # model does not depend on them.
        self.pauses = rng.random() < 0.85
        self.cases = set(plan.cases)

    def cmd(self, key):
        return self.rng.choice(CMD[self.cmd_lang][key])


# ---------------------------------------------------------------- numbers in content

QTY = re.compile(r"\{\{(n:)?(\d+)([^}]*)\}\}")


def numbers(ctx, text, lang, allow_correction=True):
    """Resolves {{200 grammes}} (a quantity, digits in the note) and {{n:3}} (a number kept as heard)."""
    gold, spoken, last = [], [], 0
    for m in QTY.finditer(text):
        plain, value, unit = bool(m.group(1)), int(m.group(2)), m.group(3)
        gold.append(text[last:m.start()])
        spoken.append(text[last:m.start()])
        as_words = ctx.rng.random() < (0.5 if value <= 10 else 0.15)
        said = (words(value, lang) if as_words else str(value)) + unit
        if plain:
            gold.append(said)
        else:
            gold.append(f"{value}{unit}")
        if not plain and allow_correction and ctx.rng.random() < ctx.rate_correct:
            wrong = value + ctx.rng.choice([-1, 1]) * max(1, value // ctx.rng.choice([2, 4, 5]))
            if wrong > 0 and wrong != value:
                wrong_said = words(wrong, lang) if as_words else str(wrong)
                said = f"{wrong_said}{unit if ctx.rng.random() < 0.5 else ''}, {ctx.rng.choice(CMD[lang]['correct'])}, {said}"
                ctx.cases.add("autocorrection")
        spoken.append(said)
        last = m.end()
    gold.append(text[last:])
    spoken.append(text[last:])
    return "".join(gold), "".join(spoken)


# ---------------------------------------------------------------- the renderer

class Renderer:
    def __init__(self, ctx):
        self.ctx = ctx
        self.rng = ctx.rng
        self.utts = []
        self.blocks = []
        self.facts = []          # (fact dict, utt) pairs, sources filled after hearing
        self.need = "any"        # boundary of the next content sentence

    # -- helpers

    def add(self, utt):
        self.utts.append(utt)

    def say_para_break(self):
        """A new paragraph: a command, or a long pause when the note has pauses."""
        if not self.ctx.pauses or self.rng.random() < 0.5:
            self.add(Utt(self.ctx.cmd("para"), content=False, lang=self.ctx.cmd_lang))
            self.need = "any"
        else:
            self.need = "para"

    def content_text(self, text, lang):
        return numbers(self.ctx, text, lang)

    # -- parts

    def title(self, plan):
        modes = [m for m in plan.title_modes if m != "intro" or plan.intro]
        mode = self.rng.choices(modes, weights=[{"command": 5, "intro": 4, "none": 2}[m] for m in modes])[0]
        if "intro" in plan.title_modes and plan.intro and mode == "intro":
            self.add(Utt(end_dot(plan.intro), lang=self.ctx.lang))
            return plan.intro, "intro"
        if mode == "command":
            text = low(plan.title) if self.rng.random() < 0.7 else plan.title
            self.add(Utt(end_dot(text), lead=self.ctx.cmd("title").replace("{}", ""), lang=self.ctx.lang))
            return plan.title, "command"
        return plan.title, "none"

    def heading(self, part):
        key = {1: "h1", 2: "h2", 3: "h3"}[part.level]
        text = part.text if self.rng.random() < 0.4 else low(part.text)
        self.add(Utt(end_dot(text), lead=self.ctx.cmd(key).replace("{}", ""), lang=self.ctx.lang))
        self.blocks.append({"type": f"heading{part.level}", "text": cap(strip_end(part.text))})
        self.need = "any"

    def para(self, part, distractors):
        sentences = list(part.sentences)
        first = True
        para_gold = []
        delete_at = None
        if distractors and self.rng.random() < 0.5 and len(sentences) >= 1:
            delete_at = self.rng.randrange(len(sentences))
        for i, s in enumerate(sentences):
            lang = s.lang or self.ctx.lang
            gold, spoken = self.content_text(s.gold, lang)
            if s.spoken:
                spoken = s.spoken
            before = self.need if first else "same"
            utt = Utt(end_dot(spoken), before=before, fact=s.fact, lang=lang)
            self.add(utt)
            if s.fact:
                self.facts.append((s.fact, utt))
            para_gold.append(end_dot(gold))
            first = False
            if i == delete_at and distractors:
                wrong = distractors.pop()
                wg, ws = self.content_text(wrong, self.ctx.lang)
                self.add(Utt(end_dot(ws), before="same", lang=self.ctx.lang))
                self.add(Utt(self.ctx.cmd("delete"), before="same", content=False, lang=self.ctx.cmd_lang))
                self.ctx.cases.add("effacement")
        self.blocks.append({"type": "paragraph", "text": cap(" ".join(para_gold))})
        self.need = "any"

    def item_texts(self, item, lang):
        gold, spoken = self.content_text(item.gold, lang)
        if item.spoken:
            spoken = item.spoken
        if item.wrong and self.rng.random() < 0.5:
            spoken = f"{low(item.wrong)}, {self.rng.choice(CMD[lang]['correct'])}, {low(spoken)}"
            self.ctx.cases.add("autocorrection")
        return cap(gold), spoken

    def bullets(self, part):
        lang = self.ctx.lang
        if part.implicit and part.lead:
            golds, said = [], []
            for item in part.items:
                g, s = self.item_texts(item, lang)
                golds.append(g)
                said.append(low(strip_end(s)))
            joined = ", ".join(said[:-1]) + f" {CMD[lang]['and']} " + said[-1]
            lead_g, lead_s = self.content_text(part.lead, lang)
            self.add(Utt(end_dot(f"{lead_s} {joined}"), before=self.need, lang=lang))
            self.blocks.append({"type": "paragraph", "text": cap(lead_g.rstrip(" ,:.")) + (" :" if lang == "fr" else ":")})
            for g in golds:
                self.blocks.append({"type": "listItem", "text": strip_end(g) if len(g.split()) <= 6 else end_dot(g)})
            self.ctx.cases.add("liste-implicite")
            self.need = "any"
            return
        if part.lead:
            self.para(Para([Sentence(part.lead)]), [])
        for item in part.items:
            g, s = self.item_texts(item, lang)
            self.add(Utt(end_dot(low(s)), lead=self.ctx.cmd("bullet").replace("{}", ""), lang=lang))
            block = {"type": "listItem", "text": g}
            self.blocks.append(block)
            if item.children:
                block["children"] = []
                for child in item.children:
                    cg, cs = self.item_texts(child, lang)
                    self.add(Utt(end_dot(low(cs)), lead=self.ctx.cmd("sub").replace("{}", ""), lang=lang))
                    block["children"].append({"type": "listItem", "text": cg})
                self.ctx.cases.add("imbrication")
        self.end_list()

    def numbers(self, part):
        lang = self.ctx.lang
        ordinals = self.rng.choice(CMD[self.ctx.cmd_lang]["ordinals"]) if part.ordinal else None
        for i, item in enumerate(part.items):
            g, s = self.item_texts(item, lang)
            if ordinals:
                lead = ordinals[i] + ", "
                before = self.need if i == 0 else "any"
            else:
                lead = self.ctx.cmd("num_first" if i == 0 else "num_next").replace("{}", "")
                before = "any"
            self.add(Utt(end_dot(low(s)), lead=lead, before=before, lang=lang))
            block = {"type": "numberedItem", "text": g}
            self.blocks.append(block)
            if item.children:
                block["children"] = []
                for child in item.children:
                    cg, cs = self.item_texts(child, lang)
                    self.add(Utt(end_dot(low(cs)), lead=self.ctx.cmd("sub").replace("{}", ""), lang=lang))
                    block["children"].append({"type": "listItem", "text": cg})
                self.ctx.cases.add("imbrication")
        if ordinals:
            self.ctx.cases.add("liste-implicite")
        self.end_list()

    def end_list(self):
        if self.rng.random() < 0.3:
            self.add(Utt(self.ctx.cmd("end_list"), content=False, lang=self.ctx.cmd_lang))
            self.ctx.cases.add("fin-de-liste")
        self.need = "any"

    def todos(self, part):
        lang = self.ctx.lang
        for todo in part.todos:
            gold, spoken = self.content_text(todo.gold, lang)
            gold = cap(strip_end(gold))
            spoken = low(strip_end(spoken))
            suffix = ""
            date = time = None
            if todo.dated:
                kinds = ["tomorrow", "weekday", "next_weekday"] if todo.object_date else None
                phrase, date, time = dates.resolve(self.rng, self.ctx.recorded, lang, allow_time=not todo.object_date,
                                                   kinds=kinds)
                if todo.object_date and date is not None:
                    prefix = f" {todo.object_prefix}" if todo.object_prefix else ""
                    gold_prefix = " du" if prefix == " de" else prefix
                    spoken = f"{spoken}{prefix} {phrase}"
                    gold = f"{gold}{gold_prefix} {dates.written(date, lang)}"
                    self.ctx.cases.add("date-de-l-objet")
                    date = None
                elif date is None:
                    spoken = f"{spoken} {phrase}"
                    gold = f"{gold} {phrase}"
                    self.ctx.cases.add("date-vague")
                else:
                    if self.rng.random() < 0.7:
                        spoken = f"{spoken} {phrase}"
                    else:
                        spoken = f"{phrase}, {spoken}"
                    suffix = f" @{date.isoformat()}" + (f" {time}" if time else "")
                    self.ctx.cases.add("date-relative")
            key = "done" if todo.done else "todo"
            utt = Utt(end_dot(spoken), lead=self.ctx.cmd(key).replace("{}", ""), lang=lang)
            self.add(utt)
            self.blocks.append({"type": "todoDone" if todo.done else "todoItem", "text": gold + suffix})
            if todo.fact:
                fact = dict(todo.fact)
                if todo.dated and suffix:
                    fact["date"] = suffix.split()[0][1:]
                self.facts.append((fact, utt))
        self.ctx.cases.add("todo")
        self.need = "any"

    def quote(self, part):
        lang = part.lang or self.ctx.lang
        head, tail = self.rng.choice(CMD[self.ctx.cmd_lang]["quote"])
        gold, spoken = self.content_text(part.text, lang)
        if not tail and len(re.findall(r"[.!?]", gold.rstrip(".!?"))) > 0:
            head, tail = CMD[self.ctx.cmd_lang]["quote"][0]
        self.add(Utt(end_dot(low(spoken)), lead=head.replace("{}", ""), tail=tail, lang=lang))
        self.blocks.append({"type": "quote", "text": cap(end_dot(gold))})
        self.ctx.cases.add("citation")
        self.need = "any"

    # -- the whole note

    def render(self, plan):
        title, title_mode = self.title(plan)
        distractors = list(plan.distractors)
        self.rng.shuffle(distractors)
        previous = None
        for part in plan.parts:
            if isinstance(part, Para) and isinstance(previous, Para):
                self.say_para_break()
            if isinstance(part, Heading):
                self.heading(part)
            elif isinstance(part, Para):
                self.para(part, distractors)
            elif isinstance(part, Bullets):
                self.bullets(part)
            elif isinstance(part, Numbers):
                self.numbers(part)
            elif isinstance(part, Todos):
                self.todos(part)
            elif isinstance(part, Quote):
                self.quote(part)
            previous = part
        return title, title_mode


# ---------------------------------------------------------------- tags

def tags_said(ctx, plan, renderer):
    """Decides which tags are said, and the expected tags.

    The theme's tag (the most precise of `plan.tag_chain`, from the fixed taxonomy TAG_UNIVERSE) is always
    expected, said or not: the model deduces it. A said tag is mapped to the taxonomy; one outside it is kept
    as a new tag. A world's tag is `worldbuilding/<name as heard>`, and only when it is said.
    """
    rng = ctx.rng
    lang = ctx.cmd_lang
    expected, said = [], []
    deduced = plan.tag_chain[0] if plan.tag_chain else None
    world_tag = f"worldbuilding/{plan.world['heard'].lower()}" if plan.world else None
    if rng.random() < 0.45:
        if world_tag and rng.random() < 0.6:
            expected.append(world_tag)
            said.append(spoken_tag(rng, plan.world["tag"], TAG_UNIVERSE, lang, plan.world))
            ctx.cases.add("tag-monde")
        elif deduced and rng.random() < 0.8:
            expected.append(deduced)
            said.append(spoken_tag(rng, deduced, TAG_UNIVERSE, lang, None))
        if plan.extra_tags and (not said or rng.random() < 0.15):
            new = rng.choice(plan.extra_tags)
            if new not in TAG_UNIVERSE:
                expected.append(new)
                said.append(new)
                ctx.cases.add("tag-nouveau")
        if said and rng.random() < 0.12:
            top = (deduced or "").split("/")[0]
            others = [t for t in TAG_UNIVERSE if "/" not in t and t != top and t not in expected]
            other = rng.choice(others)
            expected.append(other)
            said.append(spoken_tag(rng, other, TAG_UNIVERSE, lang, None))
    if deduced and not any(t == deduced or t.startswith(deduced + "/") for t in expected):
        # Not said: deduced from the content. A said tag is listed first, the deduced one after.
        expected.append(deduced)
        ctx.cases.add("tag-déduit")
    expected = expected[:3]
    if said:
        if len(said) == 1:
            text = ctx.cmd("tag").format(said[0])
        elif len(said) == 2:
            text = ctx.cmd("tags2").format(*said)
        else:
            text = " ".join(ctx.cmd("tag").format(s) for s in said)
        at_start = rng.random() < 0.12
        utt = Utt(text, content=False, lang=lang)
        if at_start:
            renderer.utts.insert(0, utt)
        else:
            renderer.utts.append(utt)
        if any(s != e for s, e in zip(said, expected)):
            ctx.cases.add("tag-mappé")
    return expected


# ---------------------------------------------------------------- heard

def hear_content(ctx, utt):
    text = utt.text
    if ctx.plan.tech:
        text = noise.mishear_tech(text, ctx.rng, ctx.rate_tech)
    text = noise.homophones(text, ctx.rng, ctx.rate_h, utt.lang)
    text = noise.fillers(text, ctx.rng, ctx.rate_fill, utt.lang)
    text = noise.punctuation(text, ctx.rng, ctx.rate_punct)
    return text


def hear(ctx, renderer):
    rng = ctx.rng
    pieces = []
    for i, utt in enumerate(renderer.utts):
        text = hear_content(ctx, utt) if utt.content else utt.text
        if utt.content and utt.lead == "" and not utt.fact and i < 2 and rng.random() < ctx.rate_fill * 2:
            text = noise.opener(rng, utt.lang) + " " + low(text)
        if utt.lead:
            lead = utt.lead
            if rng.random() < ctx.rate_punct * 0.5:
                lead = lead.replace(",", "").replace(":", "").replace(". ", " ")
            text = lead + (low(text) if lead.rstrip().endswith((",", ":")) or rng.random() < 0.6 else text)
        text = text + utt.tail
        # A pause or a segment cut inside a long sentence (never inside a fact's sentence).
        n_words = len(text.split())
        if not utt.fact and n_words >= 9 and rng.random() < 0.15:
            cut_words = text.split()
            k = rng.randint(3, n_words - 3)
            head, rest = " ".join(cut_words[:k]), " ".join(cut_words[k:])
            paused = ctx.pauses and rng.random() < 0.6
            # Each stretch of speech is transcribed alone, and Whisper ends it with a period.
            if rng.random() < (0.75 if paused else 0.3):
                head, rest = head.rstrip(",") + ".", cap(rest)
            gap = f" [pause {rng.uniform(0.8, 1.4):.1f}s] " if paused else " "
            text = head + gap + rest
            ctx.cases.add("segment-coupé")
        if rng.random() < 0.004 and utt.content and not utt.fact and n_words >= 4:
            text = text + " " + text  # Whisper's repetition loop
            ctx.cases.add("boucle-whisper")
        pieces.append([utt, text])
    # Boundaries: pauses and the punctuation between sentences.
    texts = [text for _, text in pieces]
    gaps = [None] * len(texts)
    for i in range(1, len(pieces)):
        utt = pieces[i][0]
        gap = None
        if ctx.pauses:
            if utt.before == "para":
                gap = rng.uniform(1.5, 4.0)
            elif utt.before == "same":
                gap = rng.uniform(0.8, 1.4) if rng.random() < 0.35 else None
            else:
                r = rng.random()
                gap = None if r < 0.5 else (rng.uniform(0.8, 1.4) if r < 0.8 else rng.uniform(1.5, 3.5))
        if gap is None and utt.before == "same" and rng.random() < ctx.rate_runon:
            texts[i - 1] = re.sub(r"[.!?]$", rng.choice([",", ""]), texts[i - 1])
            texts[i] = low(texts[i])
        elif rng.random() < ctx.rate_lower:
            texts[i] = low(texts[i])
        gaps[i] = gap
    out = [(f"[pause {g:.1f}s] " if g is not None else "") + t for g, t in zip(gaps, texts)]
    if rng.random() < 0.04:
        end = rng.choice(HALLUCINATED_END)
        out.append(f"[pause {rng.uniform(2.0, 6.0):.1f}s] {end}" if ctx.pauses else end)
        ctx.cases.add("artefact-whisper")
    if rng.random() < 0.03:
        out.insert(0, "[BLANK_AUDIO]")
        ctx.cases.add("artefact-whisper")
    transcript = " ".join(out)
    sources = {id(utt): text for (utt, _), text in zip(pieces, texts)}
    return transcript, sources
