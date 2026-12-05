"""Sentences where a command word is part of the text, not a command: about 30 % of the notes get one.

Keyed by theme ("*" fits any note). Some start with the command word itself, the hardest case.
"""

LITERAL_FR = {
    "*": [
        "Quand je dis nouvelle puce au milieu d'une phrase, il ne faudrait pas que ça crée une puce.",
        "Le mot à faire lui-même me stresse un peu, on pourrait écrire prochaines actions à la place.",
        "Mes listes à faire marchent seulement quand elles ont moins de cinq trucs.",
        "Il faut que je trouve un titre pour cette idée, pour l'instant je n'ai rien.",
        "Je pourrais revenir à la ligne de départ et tout reprendre.",
        "Je ne sais jamais où mettre une citation dans une note.",
        "Le sous-titre de la conférence était plus intéressant que le titre.",
        "À la fin de la liste d'attente, il restait encore vingt personnes.",
        "J'ai effacé la dernière phrase de mon mail avant de l'envoyer, et j'ai bien fait.",
        "Le numéro suivant du magazine sort en janvier.",
        "Il y a un tag sur le mur de l'école depuis des semaines.",
        "Ma liste numérotée de priorités change tous les lundis.",
        "J'ai lu une citation de Montaigne sur l'amitié qui m'a marqué.",
        "Titre provisoire, ça me fait penser aux films qui ne sortent jamais.",
    ],
    "tech": [
        "La nouvelle puce de l'ordinateur consomme moitié moins que l'ancienne.",
        "Nouvelle puce ou pas, la batterie reste le point faible des portables.",
        "Il faut gérer le retour à la ligne dans les blocs de code.",
        "Le hashtag reste le seul moyen de retrouver ses notes dans certaines applis.",
        "Un tag dans Git sert à marquer une version, pas à ranger des notes.",
        "Dans un fichier Markdown, un dièse en début de ligne fait un titre.",
        "Le titre 1 de la page devrait correspondre au nom du fichier.",
        "Le raccourci pour supprimer la dernière ligne n'est pas le même partout.",
        "Les puces RFID des badges sont faciles à copier.",
    ],
    "politique": [
        "Le titre 1 de la loi concerne seulement les résidences publiques.",
        "Le titre 2, celui sur l'encadrement des loyers, a été vidé en commission.",
        "La citation du ministre a été sortie de son contexte.",
        "Le sous-titre du rapport dit presque l'inverse de sa conclusion.",
        "À faire passer en force, la réforme perdra tout soutien.",
    ],
    "société": [
        "À la ligne d'arrivée, tout le monde avait oublié la pluie.",
        "Les tags dans le quartier ont presque tous été effacés par la mairie.",
        "La liste à faire de la mairie pour le quartier ne bouge pas depuis deux ans.",
        "Les pêcheurs à la ligne du canal sont là tous les dimanches.",
    ],
    "cuisine": [
        "À faire la veille, sinon la pâte n'a pas le temps de reposer.",
        "La recette s'appelle tarte fine, mais le titre ment un peu.",
        "Le numéro suivant de la recette dans le livre, c'est le pain d'épices.",
        "Il faut couper les légumes en puces, enfin en tout petits dés.",
    ],
    "lecture": [
        "Le premier titre du livre, le titre de travail, était bien meilleur.",
        "Le titre du chapitre trois résume toute l'intrigue.",
        "Chaque chapitre commence par une citation d'un auteur imaginaire.",
        "Le sous-titre de l'édition de poche a été changé.",
        "Le titre 2 du recueil est le plus faible.",
    ],
    "worldbuilding": [
        "Il faut que je trouve le titre du chapitre, pour l'instant je n'ai rien.",
        "Dans leur langue, le mot pour liste à faire veut aussi dire prière.",
        "La nouvelle puce de cristal du sorcier capte les voix des morts.",
        "Le titre de chef de clan se transmet par la mère.",
    ],
    "perso": [
        "À faire ou pas, je ne sais pas encore si j'irai.",
        "J'ai effacé la dernière phrase du message pour ne pas le vexer.",
        "Le titre du film de samedi m'échappe complètement.",
    ],
}

LITERAL_EN = {
    "*": [
        "When I say new bullet in the middle of a sentence, it shouldn't create a bullet.",
        "The word to do itself stresses me out a little, maybe next actions would be better.",
        "I need a title for this idea, I have nothing so far.",
        "I keep a bullet journal but I never open it.",
        "The quote from the plumber was twice what I expected.",
        "Heading levels in this document are a mess.",
        "There's a new line of bikes I'd like to try.",
    ],
    "tech": [
        "New line handling in code blocks is still broken.",
        "A tag in Git marks a release, it's not for organizing notes.",
        "The heading level should match the file structure.",
        "Bullet points are overrated in slide decks.",
    ],
    "société": [
        "The quote in the article was taken out of context.",
        "Heading into winter, the city still hasn't fixed the bike lanes.",
    ],
    "lecture": [
        "The working title of the book was much better.",
        "Each chapter opens with a quote from an invented author.",
    ],
    "politique": ["The quote from the minister was taken out of context."],
    "cuisine": ["The recipe title promises more than it delivers."],
    "perso": ["To do or not to do, I still haven't decided whether to go."],
}
