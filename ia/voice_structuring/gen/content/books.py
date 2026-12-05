"""Book reviews. Every book and author is invented (titles and names are assembled), so nothing is said
about a real work. {t} is the title, {a} the author, {p} a character, {g} the genre."""

TITLE_PARTS_FR = {
    "head": ["Les Marées", "La Ville", "Le Jardin", "Les Cendres", "La Mémoire", "Le Silence", "Les Routes",
             "La Saison", "Le Dernier Été", "Les Ombres", "La Maison", "Le Fleuve", "Les Lumières", "La Frontière",
             "Le Bruit", "Les Archives", "La Carte", "Le Phare", "Les Vents", "La Nuit"],
    "tail": ["de cuivre", "basse", "des heures", "du nord", "sans nom", "d'Orane", "des machines", "de sel",
             "immobiles", "du port", "de verre", "d'hiver", "des autres", "sous la pluie", "de Kerval", "lointaine",
             "des oiseaux", "du désert", "perdue", "de papier"],
}
TITLE_PARTS_EN = {
    "head": ["The Glass", "The Salt", "The Quiet", "The Copper", "The Last", "The Paper", "The Hollow", "The Northern",
             "The Drowned", "The Silent", "The Iron", "The Small"],
    "tail": ["Orchard", "Harbor", "Machines", "Archive", "Season", "Lighthouse", "Kingdom", "Garden", "Engine",
             "Hours", "Frontier", "Library"],
}
FIRST_NAMES = ["Inès", "Tomas", "Mara", "Elio", "Judith", "Anton", "Selma", "Yanis", "Clémence", "Bastien", "Ilona",
               "Rafael", "Nora", "Gaspard", "Lison", "Oskar", "Wren", "Adaeze", "Matteo", "Ingrid", "Soren", "Aïcha"]
LAST_NAMES = ["Valadier", "Reyne", "Okafor", "Lindqvist", "Morvan", "Castellane", "Hartigan", "Delorme", "Achterberg",
              "Ferrandi", "Quillon", "Sandoval", "Brennan", "Talbot", "Kerguelen", "Ostrowski", "Marchetti", "Daveluy"]
CHARACTERS = ["la cartographe", "le gardien du phare", "la narratrice", "le vieux libraire", "l'archiviste", "la capitaine",
              "le frère cadet", "l'ingénieure", "la mère", "le juge"]
CHARACTERS_EN = ["the mapmaker", "the lighthouse keeper", "the narrator", "the old bookseller", "the archivist",
                 "the captain", "the younger brother", "the engineer", "the mother", "the judge"]

GENRES = {
    "sf": {"fr": "roman de science-fiction", "en": "science fiction novel", "tag": "lecture/sf"},
    "fantasy": {"fr": "roman de fantasy", "en": "fantasy novel", "tag": "lecture/fantasy"},
    "polar": {"fr": "polar", "en": "crime novel", "tag": "lecture/polar"},
    "roman": {"fr": "roman", "en": "novel", "tag": "lecture/roman"},
    "essai": {"fr": "essai", "en": "essay", "tag": "lecture/essai"},
}

OPINIONS_FR = [
    "C'est son deuxième livre, et on sent qu'elle a gagné en assurance.",
    "Le début est lent, il faut tenir une cinquantaine de pages.",
    "Le personnage {dp} porte tout le livre.",
    "La fin est expédiée en quelques pages, c'est dommage.",
    "Le style est très sobre, presque sec, et ça marche bien.",
    "Certains chapitres sont trop longs et auraient mérité d'être coupés.",
    "L'idée de départ est excellente, mais elle n'est pas exploitée jusqu'au bout.",
    "Les dialogues sonnent juste, ce qui est rare.",
    "Il y a une vraie tension dans la dernière partie.",
    "On sort du livre avec l'envie d'en discuter avec quelqu'un.",
    "La traduction a l'air un peu raide par moments.",
    "Le monde est très riche, sans jamais noyer le lecteur sous les explications.",
    "Je n'ai pas compris certains choix {dp} dans le dernier tiers.",
    "C'est le genre de livre qu'on relit pour les détails.",
]
OPINIONS_EN = [
    "The opening is slow, you have to push through the first fifty pages.",
    "The character of {p} carries the whole book.",
    "The ending feels rushed, which is a shame.",
    "The style is very plain, almost dry, and it works.",
    "Some chapters drag and should have been cut.",
    "The premise is great but it never quite goes all the way.",
    "The dialogue sounds right, which is rare.",
    "There is real tension in the last part.",
    "The world feels rich without drowning the reader in explanations.",
    "I didn't get some of {p}'s choices in the last third.",
]
LIKES_FR = ["le personnage {dp}", "le rythme des chapitres courts", "les descriptions de la ville", "la construction en trois parties",
            "les dialogues", "l'humour discret", "la fin ouverte", "le monde imaginé"]
DISLIKES_FR = ["la fin expédiée", "les longueurs du milieu", "les personnages secondaires trop flous", "la traduction",
               "les retours en arrière trop nombreux", "le dernier chapitre"]
LIKES_EN = ["the character of {p}", "the short chapters", "the descriptions of the city", "the three part structure",
            "the dialogue", "the quiet humor", "the open ending"]
DISLIKES_EN = ["the rushed ending", "the slow middle", "the flat side characters", "the translation", "the last chapter"]
QUOTES_FR = [
    "On n'hérite pas de la terre, on hérite des disputes à son sujet.",
    "Une carte ne dit jamais où l'on va, seulement où d'autres sont allés.",
    "Le silence aussi a une grammaire.",
    "Les villes oublient plus vite que les gens.",
    "Personne ne revient vraiment d'un long voyage.",
    "Ce qu'on ne nomme pas finit par nous nommer.",
]
QUOTES_EN = [
    "We don't inherit the land, we inherit the arguments about it.",
    "A map never tells you where you are going, only where others have been.",
    "Cities forget faster than people do.",
    "Nobody ever really comes back from a long journey.",
    "Silence has a grammar too.",
]
LEADS_LIKE = {"fr": ["Ce que j'ai aimé,", "Ce qui m'a plu,", "Les points forts,"], "en": ["What I liked,", "The good parts,"]}
LEADS_DISLIKE = {"fr": ["Ce qui m'a moins plu,", "Les points faibles,"], "en": ["What I liked less,", "The weak points,"]}
