# Format des exemples, v2

Un exemple = un transcript Whisper (entrée) et la note structurée attendue (sortie).
- `examples/seed_v0.json` : 20 exemples écrits à la main, pour l'évaluation.
- `data/v2/` : les exemples générés par `gen/` (voir `README.md`).

Depuis la v1 : plus de liste de tags en entrée, le modèle les déduit ; les tags de sortie sont de simples chaînes ; les pauses viennent du découpage de l'audio (plus bas).
- `python3 validate.py <fichier>` vérifie un fichier d'exemples et en écrit une version lisible.

## Entrée

```json
{
  "recorded_at": "2026-12-04T18:30",
  "transcript": "À faire, rappeler le plombier mardi. [pause 1.9s] Tag perso."
}
```

- `recorded_at` : la date et l'heure locales de l'enregistrement. Elles servent à résoudre « demain », « mardi », « le 12 ».
- `transcript` : le texte de Whisper, morceau par morceau.
  - `[pause X.Ys]` marque un silence d'au moins 0,8 s entre deux morceaux de parole.
  - Les erreurs de Whisper restent dans le texte (liste plus bas).

**D'où viennent les pauses.** Les horodatages de Whisper ne les donnent pas. Mesure faite le 2026-12-05 avec la bibliothèque de l'appli (`whisper_ggml` 2.10, `ggml-base-q5_1`, réglages de `WhisperTranscriber`), sur une phrase répétée avec des silences connus de 0,5 / 1 / 1,5 / 2,5 / 4 s :
- horodatages des segments : écarts de 0 / 0 / 5 / 5 / 7 s ;
- horodatages par mot (`split_on_word`) : les mêmes valeurs fausses ;
- avec le VAD Silero (`vadModelPath`) : des segments collés (écart 0) et une transcription moins bonne.

Les pauses sont donc mesurées dans l'audio : l'appli coupe l'enregistrement aux silences d'au moins 0,8 s (énergie par tranches de 20 ms), transcrit chaque morceau avec le texte précédent en prompt, et place `[pause X.Ys]` entre les morceaux. `tools/whisper_pauses.py --chunked` fait exactement cela. Sur le même test, il retrouve chaque silence, plus les 2,8 s de silence déjà présentes au bout de la phrase enregistrée (le même écart partout), et la transcription s'améliore : « Bonjour à tous » au lieu de « Mon nom à tous ». C'est plus lent, un appel à Whisper par morceau : 34 s pour 64 s d'audio en 6 morceaux sur l'i5. Conséquence : Whisper finit souvent un morceau par un point, même au milieu d'une phrase.

## Sortie

```json
{
  "title": "Liste pour le week-end",
  "blocks": [
    {"type": "todoItem", "text": "Rappeler le plombier @2026-12-08"},
    {"type": "listItem", "text": "…", "children": [{"type": "listItem", "text": "…"}]}
  ],
  "tags": ["perso"],
  "facts": [{"kind": "commitment", "text": "…", "date": "2026-12-06", "source": "phrase exacte du transcript"}]
}
```

- **`blocks[].type`** : `heading1`, `heading2`, `heading3`, `paragraph`, `listItem`, `numberedItem`, `todoItem`, `todoDone`, `quote`, `code`.
  - `children` imbrique des blocs sous un bloc.
  - Le texte d'un bloc tient sur une ligne.
- **`tags`** : au plus 3 chaînes, en minuscules, `a/b` pour un sous-tag ; au plus un tag hors de la liste fixe (plus bas).
- **`facts`** : la mémoire sur l'utilisateur, prévue pour plus tard (rien n'est stocké aujourd'hui).
  - `kind` vaut `person`, `event`, `place`, `preference` ou `commitment`.
  - `text` s'écrit sans sujet (« A promis à Julien… »), dans la langue de la note.
  - `date` est au format `YYYY-MM-DD` ou `YYYY-MM`, et seulement si une date est dite.
  - `source` est la phrase recopiée à l'identique du transcript, bruit compris.

## Règles

### Commandes

On les dit en français ou en anglais. Elles sont appliquées puis retirées du texte.

| Dit | Effet |
|---|---|
| « titre de la note », « titre, », « note title » | titre |
| « titre 1 », « grand titre », « heading » | `heading1` |
| « titre 2 », « sous-titre », « subheading » | `heading2` |
| « titre 3 » | `heading3` |
| « nouvelle puce », « puce », « tiret », « bullet » | `listItem` |
| « sous-puce », « sub bullet » | `listItem` enfant de l'élément d'avant |
| « liste numérotée », « numéro suivant », « point suivant », « numbered list » | `numberedItem` |
| « premièrement… deuxièmement… », « premier point… », « first… second… » | `numberedItem` (l'ordinal disparaît) |
| « à faire », « tâche », « todo », « to do » (et « Affaire », mal entendu) | `todoItem` |
| « tâche faite », « déjà fait » | `todoDone` |
| « à la ligne », « point à la ligne », « nouveau paragraphe », « new line », « new paragraph » | nouveau paragraphe |
| « fin de la liste », « end of list » | retour au paragraphe |
| « citation … fin de citation », « ouvrez … fermez les guillemets », « quote … end quote » | `quote` |
| « efface la dernière phrase », « annule… », « scratch that » | la phrase d'avant disparaît, et la commande avec |
| « tag X », « hashtag X », « tags X et Y » | tags |

Un mot de commande pris dans une phrase reste du texte : « quand je dis nouvelle puce… », « le titre 2 de la loi », « la nouvelle puce de l'ordinateur ». Environ 30 % des exemples en contiennent un.

### Structure

- Un nouveau paragraphe s'ouvre sur une commande, ou sur une pause d'au moins 1,5 s en fin de phrase. Sinon, les phrases restent dans le même paragraphe.
- Un élément de liste, une tâche, un titre tiennent en une phrase. La phrase suivante, sans commande, ouvre un paragraphe.
- Une énumération d'au moins 3 éléments courts, après « il faut », « ce que j'ai aimé » et semblables, devient le paragraphe « Il faut : » suivi d'une liste.
- Le titre vient d'une commande, ou d'une première phrase courte et sans verbe (« Réflexion sur le télétravail. »). Sinon, le modèle en propose un court.
- Les éléments de liste commencent par une majuscule. Un groupe nominal n'a pas de point final, une phrase en a un.

### Nettoyage, sans rien inventer

- On enlève les hésitations et les répétitions :
  - « euh », « heu », « hum », « bah », « uh », « um » ;
  - « Bon, », « Alors, », « Voilà, » en début de note ;
  - « le, le ».
- On applique les autocorrections : « 300, non pardon, 200 grammes » donne « 200 grammes ».
- On corrige ce que la grammaire tranche :
  - les homophones (a/à, et/est, son/sont, on/ont, ou/où, c'est/s'est, peu/peut, ça/sa) ;
  - les terminaisons (-er/-é) ;
  - les pluriels perdus ;
  - la ponctuation et les majuscules.
- On garde le registre oral (« c'est pas », « trucs ») et l'ordre des idées.
- Les quantités avec une unité passent en chiffres (« 2 cuillères », « 4 sur 5 ») ; les autres nombres restent comme Whisper les a écrits. Les raccourcis s'écrivent `Ctrl+Shift+L`.
- Les mots techniques mal entendus sont corrigés dans une note technique (« flotteur » → Flutter, « Jason » → JSON, « Céphale » → Cephal).
- Les noms propres :
  - un nom épelé (« Var, V-A-R-R-H ») garde son orthographe dans toute la note ;
  - sinon, on garde ce que Whisper a écrit (le modèle ne connaît pas les autres notes).

### Dates

- Une date relative qui est l'échéance d'une tâche devient ` @YYYY-MM-DD` (avec ` HH:MM` si l'heure est dite) à la fin du `todoItem`, et disparaît du texte.
- Si la date appartient à l'objet (« réserver le train pour Lyon de vendredi »), elle reste dans le texte, en clair (« du vendredi 11 décembre »), sans `@`.
- Une date vague (« la semaine prochaine », « quand j'aurai le temps ») reste dans le texte, sans `@`.
- Dans la prose, les dates restent comme dites.

### Artefacts de Whisper à retirer

- `[BLANK_AUDIO]` et les marqueurs `[pause …]`.
- Les génériques que Whisper invente sur un silence : « Sous-titres réalisés par la communauté d'Amara.org » (signalé par plusieurs utilisateurs), « Merci d'avoir regardé cette vidéo ! » ; d'autres sont supposés : « Sous-titrage ST' 501 », « Abonnez-vous ! ».
- La même phrase répétée deux fois (boucle de décodage).

### Tags

Le modèle ne reçoit pas les tags de l'utilisateur. Il connaît une liste fixe de 41 tags (`gen/content/tags.py`, `TAG_UNIVERSE`, recopiée dans le prompt) et en déduit les tags :
- **Toujours le tag du thème**, le plus précis de la liste, qu'il soit dit ou non : `cuisine/recette` pour une recette, `tech/cephal` pour une idée sur l'appli. Un sous-tag n'est pris que si le contenu le dit : le genre d'un livre n'est donné que s'il est dit.
- **Un tag dit est rattaché à la liste** quand il n'y a pas de doute : « tag cuisine recette », « tag recette » ou « tag cooking recipe » donnent `cuisine/recette` ; « society » donne `société`.
- **Un tag dit hors de la liste est gardé tel quel**, au plus un par note (« tag lowtech » → `lowtech`).
- **Un monde** : `worldbuilding/<nom tel qu'entendu>`, seulement quand le tag est dit ; sinon `worldbuilding`.
- L'ordre : les tags dits, puis le tag déduit.

Dans l'appli, ces tags seront à rapprocher des tags existants (même nom, ou nom proche), ce que le modèle ne peut pas faire seul.

### Faits

- Seulement ce qui est dit :
  - les proches (personnes nommées et famille) ;
  - les événements et engagements, datés s'ils le sont ;
  - où l'on habite et travaille ;
  - les préférences dites (« je préfère », « j'adore », « je déteste », une note sur 5).
- Jamais de fait déduit : « quand elle passe à Paris » ne dit pas que j'habite Paris.
- Jamais de fait sur la santé, la politique, la religion, ni dans une fiction.
- Les habitudes et les objets possédés ne sont pas extraits en v1.

## Ce que Whisper base fait, et ce qui reste à vérifier

Faute de voix de synthèse sur la machine, le bruit est construit d'après le comportement documenté de Whisper, pas mesuré (sauf les pauses, plus haut) :

- **Ponctuation présente mais irrégulière.** Les phrases sont parfois soudées, une virgule manque, une phrase est coupée par un point au milieu à la fin d'un segment.
- **Peu d'hésitations.** Whisper, entraîné sur des sous-titres, efface la plupart des « euh ». Le taux d'hésitations est donc bas.
- **Des nombres tantôt en chiffres, tantôt en lettres.**
- **Des homophones et des terminaisons fausses.**

**Hypothèses à vérifier sur de vrais enregistrements :**

- **Les pauses.** Elles supposent le découpage de l'audio décrit plus haut. 15 % des exemples n'en ont aucune, pour que le modèle n'en dépende pas.
- **Les notes qui mélangent français et anglais.** En `language: auto`, Whisper choisit la langue sur les 30 premières secondes. Une note qui change de langue peut sortir traduite, et ce cas n'est pas encore dans les données.
