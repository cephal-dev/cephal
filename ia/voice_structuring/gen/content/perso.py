"""Personal notes: tasks, lists, people, and the sentences that carry facts about the user.

A fact template: (sentence said, kind, fact text, date kind). Date kinds: None, "future" (a said date
resolved from the recording), "past", "month". Health, religion, politics and the like never give facts:
the sentences in NO_FACT say such things on purpose.
"""

PEOPLE = ["Julien", "Claire", "Karim", "Léa", "Hugo", "Sofia", "Malik", "Camille", "Théo", "Nadia", "Bruno", "Anaïs",
          "Romain", "Yasmine", "Paul", "Élodie", "Samir", "Chloé", "Vincent", "Margaux"]
PEOPLE_EN = ["Julien", "Claire", "Karim", "Sam", "Ben", "Priya", "Tom", "Alice", "Dan", "Maya"]
LAST = ["Morel", "Garnier", "Benali", "Lefèvre", "Roux", "Fontaine", "Mercier", "Chevalier", "Haddad", "Perrin"]
CITIES = ["Lyon", "Nantes", "Lille", "Bordeaux", "Grenoble", "Rennes", "Strasbourg", "Montpellier", "Toulouse", "Bruxelles",
          "Genève", "Marseille"]
JOBS_FR = ["urbaniste", "architecte", "prof de maths", "data scientist", "kiné", "libraire", "journaliste", "dentiste",
           "photographe", "graphiste", "juriste", "comptable", "économiste", "ingénieur son"]
JOBS_EN = ["urban planner", "nurse", "developer", "math teacher", "architect", "baker", "lawyer", "data scientist",
           "physiotherapist", "bookseller", "journalist"]
FAMILY_FR = [("Ma sœur", "Sœur"), ("Mon frère", "Frère"), ("Ma cousine", "Cousine"), ("Mon cousin", "Cousin"),
             ("Ma mère", "Mère"), ("Mon père", "Père")]
FAMILY_EN = [("My sister", "Sister"), ("My brother", "Brother"), ("My cousin", "Cousin"), ("My mother", "Mother"),
             ("My father", "Father")]
HELP_ACTS_FR = ["déménager", "repeindre sa cuisine", "monter son armoire", "préparer son oral", "réparer son vélo",
                "trier son grenier"]
HELP_ACTS_EN = ["move house", "paint the kitchen", "build the wardrobe", "fix the bike", "clear out the attic"]
BANDS = ["Les Lunes Rouges", "Kalinka Express", "Orage Lent", "The Paper Kites Club", "Nord Sud", "Velvet Arcade"]
PREFS_FR = [("le thé au café", "le thé au café"), ("le train à l'avion", "le train à l'avion"),
            ("les romans aux essais", "les romans aux essais"), ("la montagne à la mer", "la montagne à la mer"),
            ("travailler le matin plutôt que le soir", "travailler le matin plutôt que le soir"),
            ("les livres papier aux liseuses", "les livres papier aux liseuses")]
LOVES_FR = ["la cuisine indienne", "les marchés du dimanche", "les vieux films noirs", "la randonnée en hiver",
            "les jeux de société", "le jazz des années soixante"]
HATES_FR = ["les réunions du lundi matin", "les centres commerciaux", "conduire en ville", "les séries trop longues",
            "le café trop sucré"]
PREFS_EN = ["tea to coffee", "trains to planes", "novels to essays", "the mountains to the sea", "paper books to e-readers"]
LOVES_EN = ["Indian food", "Sunday markets", "old film noir", "winter hikes", "board games"]
HATES_EN = ["Monday morning meetings", "shopping malls", "driving in the city", "overly long series"]

TODOS_FR = ["acheter du pain et des œufs", "rappeler le plombier", "payer la facture d'électricité", "rendre les livres à la médiathèque",
            "renouveler la carte d'identité", "faire la vidange de la voiture", "envoyer le dossier à la banque",
            "répondre au mail du syndic", "réserver une table au restaurant", "acheter un cadeau pour Claire",
            "changer l'ampoule de l'entrée", "déposer le colis à la poste", "remplir la déclaration d'impôts",
            "prendre rendez-vous chez le dentiste", "nettoyer le balcon", "trier les papiers du bureau",
            "commander des croquettes pour le chat", "appeler l'assurance", "résilier l'abonnement à la salle",
            "regonfler les pneus du vélo", "imprimer les billets", "arroser les plantes de la voisine",
            "faire les courses pour la semaine", "réparer la chasse d'eau"]
TODOS_EN = ["buy bread and eggs", "call the plumber back", "pay the electricity bill", "return the library books",
            "renew my passport", "send the documents to the bank", "book a table at the restaurant", "drop the parcel at the post office",
            "change the hallway bulb", "clean the balcony", "order cat food", "call the insurance", "cancel the gym membership",
            "pump the bike tires", "print the tickets"]
# (verb phrase, words said before the date): the date belongs to the thing, not to the task.
OBJECT_TODOS_FR = [("réserver le train pour Lyon", "de"), ("réserver le restaurant pour le dîner", "de"),
                   ("acheter les places pour le concert", "de"), ("préparer la valise pour le départ", "de"),
                   ("confirmer la réunion", "de")]
OBJECT_TODOS_EN = [("book the train to Lyon", "for"), ("buy tickets for the concert", "on"), ("confirm the meeting", "for")]
SHOPPING_FR = ["du lait", "des pommes", "du riz", "des œufs", "du fromage râpé", "de l'huile d'olive", "du café",
               "des pâtes", "des tomates", "du papier toilette", "de la lessive", "du beurre", "des oignons", "du pain"]
SHOPPING_EN = ["milk", "apples", "rice", "eggs", "grated cheese", "olive oil", "coffee", "pasta", "tomatoes",
               "toilet paper", "laundry detergent", "butter", "onions", "bread"]

# Sentences that look personal but must give no fact.
NO_FACT_FR = ["Je suis allergique aux noix, il faudra le dire au restaurant.",
              "Le médecin m'a dit de faire attention à mon dos.",
              "J'ai vraiment mal dormi cette semaine.",
              "Il pleut depuis trois jours et ça commence à peser.",
              "Je n'ai pas encore décidé pour qui voter.",
              "Le traitement a l'air de marcher, on verra au prochain contrôle."]
NO_FACT_EN = ["I'm allergic to nuts, I need to tell the restaurant.",
              "The doctor told me to be careful with my back.",
              "I slept really badly this week.",
              "I still haven't decided who to vote for."]
