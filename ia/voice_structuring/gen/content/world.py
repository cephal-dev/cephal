"""Worldbuilding: invented names, with a spelling that differs from what Whisper hears."""

import re

SYLLABLES_A = ["Ash", "Var", "Qa", "Kael", "Thy", "Or", "Zeph", "Mor", "Ys", "Hal", "Dra", "Ny", "Eth", "Syl", "Bra",
               "Khar", "Ul", "Vey", "Tor", "Ael", "Gwy", "Rha", "Phe", "Lys"]
SYLLABLES_B = ["kar", "rh", "dim", "wyn", "rrah", "ane", "yth", "ell", "ias", "orn", "hael", "ith", "ra", "quen",
               "phis", "ys", "aeth", "mire", "th", "dran"]

KINDS_FR = ["clan", "cité", "maison", "tribu", "guilde"]
FEMININE = {"cité", "maison", "tribu", "guilde"}
KINDS_EN = ["clan", "realm", "order", "house", "tribe", "guild"]

ROLES_FR = ["contrôle les puits", "fait le commerce du sel", "garde les archives", "vit dans les montagnes du nord",
            "refuse toute magie", "élève des chevaux du désert", "tient le seul port de la côte", "forge les lames sacrées",
            "parle avec les morts", "cartographie les dunes", "prête de l'argent aux autres clans", "garde la frontière"]
ROLES_EN = ["controls the wells", "trades in salt", "keeps the archives", "lives in the northern mountains",
            "refuses all magic", "breeds desert horses", "holds the only harbor on the coast", "forges the sacred blades",
            "speaks with the dead", "maps the dunes"]
DETAILS_FR = ["leur chef s'appelle {n}", "ils se méfient de l'eau courante", "leurs maisons sont creusées dans la roche",
              "ils comptent les années en sécheresses", "ils ne mangent jamais de viande", "leurs enfants reçoivent un nom à dix ans",
              "leur langue n'a pas de mot pour la mer", "ils tatouent leurs dettes sur les bras"]
DETAILS_EN = ["their leader is called {n}", "they distrust running water", "their houses are carved into the rock",
              "they count years in droughts", "they never eat meat", "children get a name at ten"]
EVENTS_FR = ["Les {x} et les {y} sont en guerre froide depuis la grande sécheresse.",
             "Les {x} ont trahi les {y} lors du dernier conseil.",
             "Un mariage entre les {x} et les {y} pourrait tout changer.",
             "Les {x} doivent de l'eau aux {y} depuis trois générations.",
             "Personne ne sait pourquoi les {x} ont quitté la côte."]
EVENTS_EN = ["The {x} and the {y} have been in a cold war since the great drought.",
             "The {x} betrayed the {y} at the last council.",
             "A marriage between the {x} and the {y} could change everything."]
SCENES_FR = ["{n} arrive au puits de nuit, seule, et négocie l'eau contre le sel.",
             "{n} découvre que le puits est presque à sec.",
             "{n} comprend que la guerre va reprendre.",
             "Le conseil se réunit sans prévenir {n}.",
             "{n} brûle la carte pour que personne ne trouve la source.",
             "Une tempête de sable bloque la caravane pendant trois jours."]
SCENES_EN = ["{n} reaches the well at night, alone, and trades water for salt.",
             "{n} finds out the well is almost dry.",
             "The council meets without telling {n}.",
             "A sandstorm traps the caravan for three days."]
PEOPLE = ["Imra", "Talos", "Senna", "Oren", "Ilka", "Deyan", "Mirelle", "Corvin", "Asha", "Velk"]


def make_name(rng):
    return rng.choice(SYLLABLES_A) + rng.choice(SYLLABLES_B)


def heard(name):
    """What Whisper writes when it hears a name: the silent and doubled letters go."""
    h = name
    h = re.sub(r"(?<=[rkthl])h", "", h)
    h = re.sub(r"(.)\1", r"\1", h)
    h = h.replace("Q", "K").replace("y", "i").replace("Y", "I").replace("ae", "é").replace("Ae", "É")
    h = h.replace("ph", "f").replace("Ph", "F").replace("th", "t").replace("Th", "T").replace("w", "ou").replace("Gou", "Gou")
    return h


def spelled(name, rng):
    letters = list(name.upper())
    sep = rng.choice([" ", "-", ", ", " "])
    return sep.join(letters)
