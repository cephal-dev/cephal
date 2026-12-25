import 'package:Cephal/models/block.dart';
import 'package:Cephal/semantic/model_store.dart';
import 'package:Cephal/services/database/block_content_database.dart';
import 'package:Cephal/services/database/block_database.dart';
import 'package:Cephal/services/database/block_reference_database.dart';
import 'package:Cephal/services/database/link_database.dart';
import 'package:Cephal/services/database/tag_database.dart';
import 'package:Cephal/services/factories/block_content_factory.dart';
import 'package:Cephal/services/factories/block_factory.dart';
import 'package:Cephal/services/factories/id_factory.dart';
import 'package:Cephal/utils/block_parser.dart';

import 'package:sqflite/sqflite.dart';

/// The "Getting started" folder created on the first launch: two notes that
/// show every feature by using it. Edit or delete them freely.
class SampleContent {
  SampleContent._();

  // English titles; [_titles] gives the ones of each language.
  static const folderName = 'Getting started';
  static const welcomeTitle = 'Welcome to Cephal';
  static const linkingTitle = 'Linking and organising';

  /// Languages the example notes are written in (FR-14.1).
  static const languages = ['en', 'fr'];

  static ({String folder, String welcome, String linking}) _titles(
    String language,
  ) =>
      language == 'fr'
          ? (
            folder: 'Premiers pas',
            welcome: 'Bienvenue dans Cephal',
            linking: 'Relier et organiser',
          )
          : (folder: folderName, welcome: welcomeTitle, linking: linkingTitle);

  /// Creates the folder and its notes in [language] (`en` or `fr`, English for
  /// any other). Call it once, on a brand new database.
  static Future<void> seed(Database db, {String language = 'en'}) async {
    final fr = language == 'fr';
    final titles = _titles(language);
    // Fixed ids per language (sync design §5.6): a second device makes the
    // same blocks, so syncing does not double the sample.
    final lang = fr ? 'fr' : 'en';
    String idOf(String part) => IdFactory.named('sample:$lang:$part');
    final folder = BlockFactory.create(
      id: idOf('folder'),
      type: BlockType.folder,
      order: 0,
    );
    final welcome = BlockFactory.create(
      id: idOf('welcome'),
      type: BlockType.note,
      parent: folder.id,
      order: 0,
    );
    final linking = BlockFactory.create(
      id: idOf('linking'),
      type: BlockType.note,
      parent: folder.id,
      order: 1,
    );
    final transcludedBlock = BlockFactory.create(id: idOf('transcluded'));

    final welcomeBlocks = _welcome(welcome.id, transcludedBlock.id, fr);
    final linkingBlocks = _linking(linking.id, transcludedBlock.id, fr);

    await db.transaction((txn) async {
      Future<void> add(Block block, String text) async {
        await BlockDatabase.instance.insertBlock(block, txn: txn);
        await BlockContentDatabase.instance.insertBlockContent(
          BlockContentFactory.create(blockId: block.id, content: text),
          block,
          txn: txn,
        );
      }

      await add(folder, titles.folder);
      await add(welcome, titles.welcome);
      await add(linking, titles.linking);
      for (final (block, text) in [...welcomeBlocks, ...linkingBlocks]) {
        await add(block, text);
      }

      // The indexes are rebuilt from the text, like a save of the note does.
      // Code and queries are not read for tags, links or references.
      final texts = [
        for (final entry in [...welcomeBlocks, ...linkingBlocks])
          if (!entry.$1.type.isVerbatim) entry,
      ];
      await TagDatabase.syncTags(txn, {
        for (final (b, t) in texts) b.id: BlockParser.extractTags(t),
      });
      await BlockReferenceDatabase.syncRefs(txn, {
        for (final (b, t) in texts) b.id: BlockParser.extractBlockRefIds(t),
      });
      for (final (b, t) in texts) {
        await LinkDatabase.resyncLinks(txn, b.id, t);
      }
    });
  }

  static List<(Block, String)> _welcome(
    String noteId,
    String transcludedId,
    bool fr,
  ) {
    String t(String en, String french) => fr ? french : en;
    final titles = _titles(fr ? 'fr' : 'en');
    // The size of the model downloaded today: it changes with the model.
    final mb = (ModelStore.downloadBytes / 1000000).round();
    final items = <(BlockType, String)>[
      (BlockType.heading1, titles.welcome),
      (
        BlockType.paragraph,
        t(
          'Cephal is a notebook that lives on this device: everything you write '
              'is stored locally, as blocks. This folder holds two example notes '
              'that explain the app by using it. Edit them, or delete the '
              'folder whenever you like.',
          'Cephal est un carnet qui vit sur cet appareil : tout ce que tu '
              'écris est stocké localement, sous forme de blocs. Ce dossier '
              'contient deux notes d\'exemple qui expliquent l\'application en '
              'l\'utilisant. Modifie-les, ou supprime le dossier quand tu veux.',
        ),
      ),
      (BlockType.heading2, t('Blocks', 'Les blocs')),
      (
        BlockType.paragraph,
        t(
          'Every line is a block. Press Enter to start a new one, press '
              'Backspace in an empty block to remove it, and drag a block by '
              'its handle to reorder it. Changes are saved on their own a '
              'couple of seconds after you stop typing.',
          'Chaque ligne est un bloc. Appuie sur Entrée pour en commencer un '
              'nouveau, sur Retour arrière dans un bloc vide pour le '
              'supprimer, et glisse un bloc par sa poignée pour le déplacer. '
              'Les changements sont enregistrés tout seuls quelques secondes '
              'après que tu as arrêté d\'écrire.',
        ),
      ),
      (BlockType.heading2, t('Headings and lists', 'Titres et listes')),
      (
        BlockType.paragraph,
        t(
          'Type "# ", "## " or "### " at the start of a block to make a '
              'heading, and "- " to make a list item:',
          'Tape "# ", "## " ou "### " au début d\'un bloc pour faire un '
              'titre, et "- " pour faire un élément de liste :',
        ),
      ),
      (BlockType.listItem, t('one item per block', 'un élément par bloc')),
      (
        BlockType.listItem,
        t(
          'press Enter on an empty item to leave the list',
          'appuie sur Entrée sur un élément vide pour quitter la liste',
        ),
      ),
      (
        BlockType.heading2,
        t(
          'Quotes, numbered lists and code',
          'Citations, listes numérotées et code',
        ),
      ),
      (
        BlockType.paragraph,
        t(
          'Type "> " for a quote, "1. " for a numbered list, or three '
              'backticks for a code block. In code, Enter adds a line and Enter '
              'on an empty last line leaves the block; nothing in it is read as '
              'a heading, a link or a tag.',
          'Tape "> " pour une citation, "1. " pour une liste numérotée, ou '
              'trois accents graves pour un bloc de code. Dans le code, Entrée '
              'ajoute une ligne et Entrée sur une dernière ligne vide quitte '
              'le bloc ; rien n\'y est lu comme un titre, un lien ou un tag.',
        ),
      ),
      (
        BlockType.quote,
        t('This block is a quote.', 'Ce bloc est une citation.'),
      ),
      (
        BlockType.numberedItem,
        t('numbers follow each other', 'les numéros se suivent'),
      ),
      (
        BlockType.numberedItem,
        t(
          'and start again after any other block',
          'et repartent de 1 après n\'importe quel autre bloc',
        ),
      ),
      (
        BlockType.code,
        t(
          'print("hello")\n# not a heading, not a tag',
          'print("bonjour")\n# ni un titre, ni un tag',
        ),
      ),
      (BlockType.heading2, t('Query blocks', 'Blocs de requête')),
      (
        BlockType.paragraph,
        t(
          'Type /query, or three backticks then "query" and Enter, for a '
              'block that lists notes, tasks or blocks and follows them as they '
              'change. It reads the words of the search bar, as on GitHub: '
              'tags, key:value, -word to leave something out, OR, is:open, '
              'due:week, created:>2026-12-01, sort:modified-desc. As you type, '
              'the word is completed in a list: arrows, then Enter or Tab. '
              'Tick a task in the list and its note is ticked too.',
          'Tape /requête, ou trois accents graves puis « query » et Entrée, '
              'pour un bloc qui liste des notes, des tâches ou des blocs et les '
              'suit quand ils changent. Il lit les mots de la barre de '
              'recherche, comme sur GitHub : des tags, clé:valeur, -mot pour '
              'exclure, OR, is:open, due:week, created:>2026-12-01, '
              'sort:modified-desc. Pendant la frappe, le mot est complété dans '
              'une liste : les flèches, puis Entrée ou Tab. Coche une tâche '
              'dans la liste et elle est cochée dans sa note.',
        ),
      ),
      (BlockType.query, t('is:open sort:due', 'is:open sort:due')),
      (
        BlockType.paragraph,
        t(
          'Add view:board and the result becomes a board of cards in '
              'columns: group:status makes one column per value of a '
              'property, group: then a tag one per child tag, and for tasks '
              'group:state or group:due. Drag a card to another column and '
              'its note changes (Undo is offered); drag it inside a column or '
              'drag a column by its title to choose their order. On a phone, '
              'press a card a moment before dragging it.',
          'Ajoute view:board et le résultat devient un tableau de cartes en '
              'colonnes : group:statut fait une colonne par valeur d\'une '
              'propriété, group: puis un tag une par tag enfant, et pour des tâches '
              'group:state ou group:due. Glisse une carte dans une autre '
              'colonne et sa note change (Annuler est proposé) ; glisse-la '
              'dans sa colonne ou glisse une colonne par son titre pour '
              'choisir leur ordre. Sur un téléphone, appuie un instant sur une '
              'carte avant de la glisser.',
        ),
      ),
      (
        BlockType.query,
        t('is:task view:board group:due', 'is:task view:board group:due'),
      ),
      (BlockType.heading2, t('The slash menu', 'Le menu slash')),
      (
        BlockType.paragraph,
        t(
          'Type a slash at the start of a word to open a menu: choose a block '
              'type with the arrow keys and Enter, or insert an image or a PDF '
              'straight into the note. A cross on the image or the PDF removes '
              'it again, and its file with it; the button next to it, or the '
              'corner of the image, changes its size (on a phone, pinch it). "Table" makes a grid: Tab goes '
              'from cell to cell, and a right click (a long press on a phone) '
              'on a cell adds, moves or deletes rows and columns.',
          'Tape une barre oblique au début d\'un mot pour ouvrir un menu : '
              'choisis un type de bloc avec les flèches et Entrée, ou insère '
              'une image ou un PDF directement dans la note. Une croix sur '
              'l\'image ou le PDF le retire, avec son fichier ; le bouton à '
              'côté, ou le coin de l\'image, change sa taille (sur un téléphone, pince-la). « Tableau » '
              'crée une grille : Tab passe d\'une case à l\'autre, et un clic '
              'droit (un appui long sur téléphone) sur une case ajoute, déplace '
              'ou supprime lignes et colonnes.',
        ),
      ),
      (
        BlockType.heading2,
        t('Passwords and secrets', 'Mots de passe et secrets'),
      ),
      (
        BlockType.paragraph,
        t(
          'Your notes are not encrypted on the device. The vault (the padlock '
              'at the top, or in the side menu) is: it keeps passwords, '
              'one-time codes and secret notes, and opens with Face ID, a '
              'fingerprint or a code. "Secret" in the slash menu puts one in a '
              'note, hidden until you ask to see it.',
          'Tes notes ne sont pas chiffrées sur l\'appareil. Le coffre (le '
              'cadenas en haut, ou dans le menu de gauche) l\'est : il garde '
              'mots de passe, codes à usage unique et notes secrètes, et '
              's\'ouvre avec Face ID, une empreinte ou un code. « Secret » dans '
              'le menu slash en met un dans une note, masqué tant que tu ne '
              'demandes pas à le voir.',
        ),
      ),
      (
        BlockType.heading2,
        t('Folders and the home screen', 'Dossiers et écran d\'accueil'),
      ),
      (
        BlockType.paragraph,
        t(
          'Drag a note onto a folder to '
              'move it in. In a folder, drag it onto a parent folder in the '
              'path at the top, or to the left edge, to move it up, or, on a computer, right-click it '
              'and choose "Move to…". Swipe right (two fingers on a trackpad) to go back up. '
              'On a phone, in the list view, swipe a row right to pin it, or left '
              'all the way to delete it, and go back up from the left edge. '
              'A tap on the + button opens a new note in this folder; holding '
              'it (or a right click) lists what else you can add: a folder, a '
              'photo, a file, a quick note in the Inbox…; the '
              'microphone above it records a voice note. Settings › Capture '
              'button changes what each does. In a note, the buttons at the '
              'bottom add photos or write what you say. What you delete is not lost: it '
              'waits 30 days in the trash (the bin button), from where you '
              'can restore it.',
          'Glisse une note sur un dossier '
              'pour l\'y ranger. Dans un dossier, glisse-la sur un dossier '
              'parent du chemin, en haut, ou vers le bord gauche, pour la '
              'remonter, ou, sur ordinateur, '
              'fais un clic droit et choisis « Déplacer vers… ». Balaie vers la droite (à '
              'deux doigts sur le pavé tactile) pour remonter. Sur un téléphone, '
              'en vue liste, balaie une ligne vers la droite pour l\'épingler, ou '
              'vers la gauche jusqu\'au bout pour la supprimer, et remonte depuis '
              'le bord gauche. Un appui sur le '
              'bouton + ouvre une nouvelle note dans ce dossier ; un '
              'appui long (ou un clic droit) montre ce que tu peux ajouter '
              'd\'autre : un dossier, une photo, un fichier, une note rapide '
              'dans l\'Inbox… ; le micro au-dessus enregistre une note vocale. '
              'Réglages › Bouton de capture change ce que fait chacun. Dans une '
              'note, les boutons du bas ajoutent des photos ou écrivent ce que '
              'tu dis. Ce que tu '
              'supprimes n\'est pas perdu : il attend 30 jours dans la '
              'corbeille (le bouton poubelle), d\'où tu peux le restaurer.',
        ),
      ),
      (
        BlockType.heading2,
        t('Quick capture and sharing', 'Capture rapide et partage'),
      ),
      (
        BlockType.paragraph,
        t(
          'Quick note (also Ctrl/Cmd+N on desktop, or the app-icon shortcut on '
              'a phone) opens an empty note in the Inbox. Text, links, images '
              'and PDFs shared from other apps land in the Inbox too; a shared '
              'web page becomes a note holding its text, readable offline. On a '
              'computer, Ctrl+Alt+N (Cmd+Option+N on a Mac) does the same from '
              'any other app, and Ctrl+Alt+V (Cmd+Option+V) starts a voice '
              'note in a small window: Enter stops and saves it. Change them '
              'in Settings › Global capture. A note '
              'you leave empty is not kept. Voice note, in the + button, '
              'records you and writes out what you said, on the device: the '
              'note keeps the recording, with its text under it.',
          'Note rapide (aussi Ctrl/Cmd+N sur ordinateur, ou le raccourci de '
              'l\'icône sur téléphone) ouvre une note vide dans l\'Inbox. Les '
              'textes, liens, images et PDF partagés depuis d\'autres '
              'applications arrivent aussi dans l\'Inbox ; une page web '
              'partagée devient une note avec son texte, lisible hors ligne. '
              'Sur ordinateur, '
              'Ctrl+Alt+N (Cmd+Option+N sur Mac) fait de même depuis '
              'n\'importe quelle autre app, et Ctrl+Alt+V (Cmd+Option+V) lance '
              'une note vocale dans une petite fenêtre : Entrée l\'arrête et '
              'l\'enregistre. À changer dans Réglages › Capture '
              'globale. Une note laissée vide n\'est pas conservée. Note '
              'vocale, dans le bouton +, t\'enregistre et écrit ce que tu as '
              'dit, sur l\'appareil : la note garde l\'audio, avec son texte '
              'en dessous.',
        ),
      ),
      (
        BlockType.heading2,
        t(
          'Web links, images, PDFs and files',
          'Liens web, images, PDF et fichiers',
        ),
      ),
      (
        BlockType.paragraph,
        t(
          'Paste a web address alone in a block and it becomes a bookmark with '
              'a preview; "Add the page text" under it puts the page\'s text '
              'under the link, and "Page text" folds it. On the home screen, '
              'drag a link, a PDF or an image onto "Create a note" to give it a '
              'note of its own. "Add the image text" puts the text of an image '
              'under it. Images and PDFs are copied into the app, and the text '
              'they contain is read in the background so that search can find '
              'it. Any other file can be attached too, with "File" in the slash '
              'menu or by dropping it on the note on a computer: a tap opens it '
              'with its usual app, and the download button saves a copy.',
          'Colle une adresse web seule dans un bloc et elle devient un '
              'favori avec un aperçu ; « Ajouter le texte de la page » en '
              'dessous range le texte de la page sous le lien, et « Texte de '
              'la page » le replie. Sur l\'écran d\'accueil, glisse un lien, '
              'un PDF ou une image sur « Créer une note » pour lui donner sa '
              'propre note. « Ajouter le texte de l\'image » range le texte '
              'd\'une image en dessous. '
              'Les images et les PDF sont copiés dans '
              'l\'application, et le texte qu\'ils contiennent est lu en '
              'arrière-plan pour que la recherche le trouve. Tu peux aussi '
              'joindre n\'importe quel autre fichier, avec « Fichier » dans le '
              'menu slash ou en le déposant sur la note sur ordinateur : un '
              'appui l\'ouvre avec son app habituelle, et le bouton de '
              'téléchargement en enregistre une copie.',
        ),
      ),
      (BlockType.heading2, t('Search', 'Recherche')),
      (
        BlockType.paragraph,
        t(
          'The search bar looks in every block. Type a hash sign there to pick '
              'a tag: it stays in the bar as a chip you can remove with its '
              'cross. Add several tags, and the words you type are searched '
              'only in the notes that carry all of them. A minus before a word, '
              'a tag or key:value leaves it out (an excluded chip is crossed '
              'out), OR keeps either side, parentheses group, and created:7d '
              'keeps the notes of the last week. Try the tag below.',
          'La barre de recherche cherche dans tous les blocs. Tape un dièse '
              'pour choisir un tag : il reste dans la barre sous forme de '
              'pastille que tu peux retirer avec sa croix. Ajoute plusieurs '
              'tags, et les mots que tu tapes ne sont cherchés que dans les '
              'notes qui les portent tous. Un moins devant un mot, un tag ou '
              'clé:valeur l\'exclut (une pastille exclue est barrée), OR garde '
              'l\'un ou l\'autre, les parenthèses regroupent, et created:7d '
              'garde les notes de la dernière semaine. Essaie avec le tag '
              'ci-dessous.',
        ),
      ),
      (BlockType.heading2, t('Inline styles', 'Styles dans le texte')),
      (
        BlockType.paragraph,
        t(
          'Type **bold**, *italic* or `code` around words, or select them and '
              'press Ctrl/Cmd+B, I or E (press again to take the style away). '
              'The stars and backticks stay in the text, drawn faint, so the '
              'note is still plain Markdown. ~~Strikethrough~~ and '
              '==highlight== work the same way, with Ctrl/Cmd+Shift+X and H. '
              'A link with a name, like [the Markdown guide]'
              '(https://www.markdownguide.org), shows only its name: paste a '
              'web address over selected words to make one, Ctrl/Cmd+click '
              'it (a tap on a phone) to open it.',
          'Tape **gras**, *italique* ou `code` autour des mots, ou '
              'sélectionne-les et appuie sur Ctrl/Cmd+B, I ou E (appuie de '
              'nouveau pour retirer le style). Les étoiles et les accents graves '
              'restent dans le texte, en pâle, si bien que la note reste du '
              'Markdown ordinaire. Le ~~barré~~ et le ==surligné== marchent '
              'de la même façon, avec Ctrl/Cmd+Maj+X et H. Un lien nommé, '
              'comme [le guide du Markdown](https://www.markdownguide.org), '
              'n\'affiche que son nom : colle une adresse web sur des mots '
              'sélectionnés pour en faire un, Ctrl/Cmd+clic dessus (un appui '
              'sur téléphone) pour l\'ouvrir.',
        ),
      ),
      (BlockType.heading2, t('Keyboard and drag', 'Clavier et glisser')),
      (
        BlockType.paragraph,
        t(
          'Ctrl/Cmd+K goes to any note by its name, Ctrl/Cmd+Shift with an '
              'arrow moves the block up or down, and Ctrl/Cmd+/ lists every '
              'shortcut. Tab nests a block under the one above it, with '
              'everything under it, and Shift+Tab takes it out; on a phone, '
              'the block\'s menu does the same. Drag a block by its handle: a '
              'panel of notes opens, drop it on one to move it there. On a '
              'computer, drag the mouse from one block to another to select '
              'the text between: copy it, delete it, type over it.',
          'Ctrl/Cmd+K va à n\'importe quelle note par son nom, Ctrl/Cmd+Maj '
              'avec une flèche monte ou descend le bloc, et Ctrl/Cmd+/ liste '
              'tous les raccourcis. Tab imbrique un bloc sous celui du dessus, '
              'avec tout ce qu\'il contient, et Maj+Tab l\'en sort ; sur '
              'téléphone, le menu du bloc fait de même. Fais glisser un bloc '
              'par sa poignée : un panneau de notes s\'ouvre, lâche-le sur '
              'l\'une d\'elles pour l\'y déplacer. Sur ordinateur, glisse '
              'la souris d\'un bloc à un autre pour sélectionner le texte '
              'entre les deux : copie-le, supprime-le, écris à la place.',
        ),
      ),
      (BlockType.heading2, t('Writing comfort', 'Confort d\'écriture')),
      (
        BlockType.paragraph,
        t(
          'A note with three headings or more has an outline, beside it on a '
              'wide window, from the list button on a phone. A link can lead to '
              'a heading, like [[${titles.welcome}#Blocks]]: type # after the '
              'title in the [[ menu. Rest '
              'the pointer on a link to preview it. F11 or the target button '
              'starts the focus mode, with the word count; Esc leaves it. '
              'Spelling mistakes get a wavy line: right click (long press) '
              'for corrections, in French and English at once.',
          'Une note de trois titres ou plus a un plan, à côté sur une grande '
              'fenêtre, par le bouton liste sur téléphone. Un lien peut mener à '
              'un titre, comme [[${titles.welcome}#Les blocs]] : tape # après '
              'le nom dans le menu [[. Laisse le '
              'pointeur sur un lien pour en voir un aperçu. F11 ou le bouton '
              'cible lance le mode concentration, avec le nombre de mots ; '
              'Échap en sort. Les fautes sont soulignées d\'une vague : clic '
              'droit (appui long) pour les corrections, en français et en '
              'anglais à la fois.',
        ),
      ),
      (BlockType.heading2, t('Undo and redo', 'Annuler et rétablir')),
      (
        BlockType.paragraph,
        t(
          'Ctrl/Cmd+Z undoes the last change of the note, across its blocks: '
              'typing, a line cut with Enter, a block deleted, merged or '
              'moved, a paste, a replace all. Ctrl/Cmd+Shift+Z or Ctrl+Y '
              'redoes it. The arrows at the top of the note do the same.',
          'Ctrl/Cmd+Z annule la dernière modification de la note, sur tous '
              'ses blocs : la frappe, une ligne coupée avec Entrée, un bloc '
              'supprimé, fusionné ou déplacé, un collage, un remplacer tout. '
              'Ctrl/Cmd+Maj+Z ou Ctrl+Y la rétablit. Les flèches en haut de la '
              'note font de même.',
        ),
      ),
      (BlockType.heading2, t('See the links', 'Voir les liens')),
      (
        BlockType.paragraph,
        t(
          'The graph button at the top of a note draws it with the notes it '
              'links to, the notes that link to it and its tags, one or two '
              'levels out. Tap a note of the graph to open it or to put it in '
              'the middle; back returns to the previous one. Graph, in the '
              'menu, draws all your notes, filtered by tag or by date.',
          'Le bouton graphe en haut d\'une note la dessine avec les notes '
              'vers lesquelles elle pointe, celles qui pointent vers elle et '
              'ses tags, sur un ou deux niveaux. Touche une note du graphe '
              'pour l\'ouvrir ou la mettre au centre ; retour revient à la '
              'précédente. Graphe, dans le menu, dessine toutes tes notes, '
              'filtrées par tag ou par date.',
        ),
      ),
      (BlockType.heading2, t('Search by meaning', 'Chercher par le sens')),
      (
        BlockType.paragraph,
        t(
          'Turn on Settings → Semantic search to find notes by what they mean, '
              'not only by their words: "how do I grow vegetables" finds a note '
              'about tomatoes. Each note then lists its related notes, and '
              'typing [[ suggests close ones. A $mb MB model is downloaded once; '
              'after that everything stays on this device.',
          'Active Réglages → Recherche sémantique pour trouver les notes par ce '
              'qu\'elles veulent dire, pas seulement par leurs mots : « comment '
              'faire pousser des légumes » trouve une note sur les tomates. '
              'Chaque note montre alors ses notes proches, et taper [[ en '
              'suggère. Un modèle de $mb Mo est téléchargé une fois ; ensuite '
              'tout reste sur cet appareil.',
        ),
      ),
      (
        BlockType.heading2,
        t('Export and import Markdown', 'Exporter et importer du Markdown'),
      ),
      (
        BlockType.paragraph,
        t(
          'The download button of a note or folder saves it as Markdown: '
              'one .md file, or a .zip when there are images, PDFs or '
              'sub-folders. The backup menu exports everything the same way, '
              'and imports Markdown files from your device.',
          'Le bouton de téléchargement d\'une note ou d\'un dossier '
              'l\'enregistre en Markdown : un fichier .md, ou un .zip s\'il y a '
              'des images, des PDF ou des sous-dossiers. Le menu de '
              'sauvegarde exporte tout de la même façon, et importe des '
              'fichiers Markdown depuis ton appareil.',
        ),
      ),
      (
        BlockType.heading2,
        t('Sort the home list', 'Trier la liste d\'accueil'),
      ),
      (
        BlockType.paragraph,
        t(
          'The strip under the home bar orders notes and folders by hand, by '
              'title, by creation or by last change; folders come first. The '
              'choice is kept. The button at its end shows the list as a grid '
              'or as rows. On a wide window, both are in the menu at the left.',
          'Le bandeau sous la barre d\'accueil range les notes et les dossiers '
              'à la main, par titre, par création ou par dernière modification ; '
              'les dossiers viennent en premier. Le choix est conservé. Le '
              'bouton au bout montre la liste en grille ou en lignes. Sur une '
              'fenêtre large, les deux sont dans le menu à gauche.',
        ),
      ),
      (BlockType.heading2, t('Select and copy', 'Sélectionner et copier')),
      (
        BlockType.paragraph,
        t(
          'Ctrl/Cmd+A selects the text of a block; press it a second time to '
              'select every block of the note. Ctrl/Cmd+C then copies the whole '
              'note as Markdown, ready to paste into any other app: headings, '
              'lists, links and tags are kept, and a block reference is '
              'replaced by the text it points to. Backspace, Delete and Escape '
              'only end the selection.',
          'Ctrl/Cmd+A sélectionne le texte d\'un bloc ; appuie une seconde '
              'fois pour sélectionner tous les blocs de la note. Ctrl/Cmd+C '
              'copie alors toute la note en Markdown, prête à coller dans '
              'n\'importe quelle application : titres, listes, liens et tags '
              'sont conservés, et une référence de bloc est remplacée par le '
              'texte qu\'elle désigne. Retour arrière, Suppr et Échap ne font '
              'que terminer la sélection.',
        ),
      ),
      (BlockType.heading2, t('App lock', 'Verrouillage')),
      (
        BlockType.paragraph,
        t(
          'Settings > Security asks for a code (and, if the device has them, '
              'your fingerprint or face) when the app opens and when it comes '
              'back. It hides your notes from others on this screen but does '
              'not encrypt them. A forgotten code cannot be recovered: only '
              'restoring a backup opens the app again, so keep a recent one.',
          'Réglages > Sécurité demande un code (et, si l\'appareil le '
              'permet, ton empreinte ou ton visage) à l\'ouverture de l\'app et à '
              'son retour. Il cache tes notes aux autres sur cet écran mais ne '
              'les chiffre pas. Un code oublié ne peut pas être retrouvé : seule '
              'la restauration d\'une sauvegarde rouvre l\'app, alors garde-en '
              'une récente.',
        ),
      ),
      (BlockType.heading2, t('Side menu', 'Menu latéral')),
      (
        BlockType.paragraph,
        t(
          'On a wide window (desktop), the buttons of the home bar named in '
              'these notes are in the menu at the left, with their names. Its '
              'top button folds it to a column of icons.',
          'Sur une fenêtre large (ordinateur), les boutons de la barre '
              'd\'accueil cités dans ces notes sont dans le menu à gauche, avec '
              'leur nom. Son bouton du haut le replie en une colonne d\'icônes.',
        ),
      ),
      (
        BlockType.heading2,
        t('Pins, daily note, aliases', 'Épingles, note du jour, alias'),
      ),
      (
        BlockType.paragraph,
        t(
          'The pin of a note or folder puts it in a row at the top of the home '
              'screen, whatever folder is shown; drag the pinned items to order '
              'them. The today button of the home bar (Ctrl/Cmd+D) opens the '
              'note of today in the Journal folder, made the first time; its '
              'title format is in the settings, and changing it renames the '
              'notes already made. The calendar shows a month: '
              'a dot for each daily note, the tasks due each day, the notes '
              'written and the notes whose date property names the day; tap a '
              'day to see them, or to write its daily note. It can be turned '
              'off in the settings menu. The sliders button of a '
              'note gives it aliases, other names a link can use, and '
              'properties of your own. In the home search, type key:value and '
              'a space (for example type:book or status:"in progress") to keep '
              'only the notes with that property; key: alone keeps those that '
              'have it, whatever its value.',
          'L\'épingle d\'une note ou d\'un dossier le met dans une rangée en haut '
              'de l\'accueil, quel que soit le dossier affiché ; fais glisser les '
              'éléments épinglés pour les ordonner. Le bouton aujourd\'hui de la '
              'barre d\'accueil (Ctrl/Cmd+D) ouvre la note du jour dans le dossier '
              'Journal, créée la première fois ; le format de son titre est dans '
              'les réglages, et en changer renomme les notes déjà créées. Le calendrier montre un mois : un point '
              'pour chaque note du jour, les tâches à faire chaque jour, les '
              'notes écrites et celles dont la propriété date nomme le jour ; '
              'touche un jour pour les voir, ou pour écrire sa note du jour. On '
              'peut le désactiver dans le menu des réglages. Le bouton à '
              'curseurs d\'une note lui donne '
              'des alias, d\'autres noms utilisables dans un lien, et des '
              'propriétés à toi. Dans la recherche de l\'accueil, tape '
              'clé:valeur suivi d\'un espace (par exemple type:livre ou '
              'statut:"en cours") pour ne garder que les notes qui ont cette '
              'propriété ; clé: seul garde celles qui l\'ont, quelle que soit '
              'sa valeur.',
        ),
      ),
      (BlockType.heading2, t('Templates', 'Modèles')),
      (
        BlockType.paragraph,
        t(
          'A template is a note of the Templates folder. Hold the + '
              'button and choose "Note from a template" to make a new note '
              'from one: its blocks and properties '
              'are copied, and {{date}}, {{time}} and {{title}} are filled in. '
              'The settings menu can also choose the template of the daily '
              'note.',
          'Un modèle est une note du dossier Templates. Garde le doigt '
              'sur le bouton + et choisis « Note depuis un modèle » pour créer '
              'une note à partir d\'un modèle : ses blocs et ses '
              'propriétés sont copiés, et {{date}}, {{time}} et {{title}} sont '
              'remplis. Le menu des réglages peut aussi choisir le modèle de la '
              'note du jour.',
        ),
      ),
      (BlockType.heading2, t('Find and replace', 'Rechercher et remplacer')),
      (
        BlockType.paragraph,
        t(
          'The magnifier of a note (Ctrl/Cmd+F) searches its blocks as you '
              'type and highlights what it finds; Enter and Shift+Enter go to '
              'the next and previous one. The arrow at the left of the bar '
              'opens Replace: one occurrence, or all of them at once (Undo in '
              'the message, and a version in the history).',
          'La loupe d\'une note (Ctrl/Cmd+F) cherche dans ses blocs pendant '
              'que tu tapes et surligne ce qu\'elle trouve ; Entrée et '
              'Maj+Entrée vont au suivant et au précédent. La flèche à gauche '
              'de la barre ouvre Remplacer : une occurrence, ou toutes d\'un '
              'coup (Annuler dans le message, et une version dans '
              'l\'historique).',
        ),
      ),
      (BlockType.heading2, t('Backup and Markdown', 'Sauvegarde et Markdown')),
      (
        BlockType.paragraph,
        t(
          'A backup is made for you every day (backup button, Automatic backup: '
              'choose its folder, say how many to keep). The backup button in '
              'the home bar also saves everything in one zip: the '
              'database, a JSON copy of the tree, and a readable notes folder '
              'with one Markdown file per note. Restore brings it all back. '
              'Pasting Markdown into a note turns it into blocks, and on '
              'desktop you can drop Markdown files or folders on the home '
              'screen, on a folder or on a breadcrumb to import them as notes.',
          'Une sauvegarde est faite pour toi chaque jour (bouton de sauvegarde, '
              'Sauvegarde automatique : choisis son dossier et le nombre à '
              'garder). Le bouton de sauvegarde de la barre d\'accueil '
              'enregistre aussi tout dans '
              'un seul zip : la base de données, une copie JSON de l\'arbre et '
              'un dossier de notes lisibles avec un fichier Markdown par note. '
              'La restauration remet tout en place. Coller du Markdown dans une '
              'note le transforme en blocs, et sur ordinateur tu peux déposer '
              'des fichiers ou dossiers Markdown sur l\'écran d\'accueil, sur '
              'un dossier ou sur le fil d\'Ariane pour les importer comme '
              'notes.',
        ),
      ),
      (BlockType.heading2, t('Tasks', 'Tâches')),
      (
        BlockType.paragraph,
        t(
          'Type "[ ] " at the start of a block, or / then To-do, to make a '
              'checkbox item you can tick. A right click on it sets a due '
              'date, written as @2026-12-01 (add a time with @2026-12-01 '
              '14:30). The checklist button in the home bar lists every open '
              'task, note by note, and a notification reminds you of each '
              'due date (the bell turns it on or off).',
          'Tape « [ ] » au début d\'un bloc, ou / puis Tâche, pour faire une '
              'case à cocher. Un clic droit dessus définit une échéance, '
              'écrite @2026-12-01 (ajoute une heure avec @2026-12-01 14:30). '
              'Le bouton liste de la barre d\'accueil montre toutes les '
              'tâches ouvertes, note par note, et une notification te '
              'rappelle chaque échéance (la cloche l\'active ou la coupe).',
        ),
      ),
      (
        BlockType.todoItem,
        t('try ticking this one', 'essaie de cocher celle-ci'),
      ),
      (BlockType.heading2, t('Where to go next', 'Pour aller plus loin')),
      (
        BlockType.paragraph,
        t(
          'Open [[${titles.linking}]] to learn how notes connect to each other.',
          'Ouvre [[${titles.linking}]] pour voir comment les notes se relient.',
        ),
      ),
      (
        BlockType.paragraph,
        t(
          'Tip: this sentence names ${titles.linking} without linking to it, so it '
              'shows up under "Unlinked mentions" at the bottom of that note.',
          'Astuce : cette phrase nomme ${titles.linking} sans le lier, donc elle '
              'apparaît sous « Mentions non liées » en bas de cette note.',
        ),
      ),
      (
        BlockType.paragraph,
        t(
          'Tags for this note: #welcome #guide/basics',
          'Tags de cette note : #welcome #guide/basics',
        ),
      ),
      // Added last on purpose: block ids follow the place of a block, so a
      // section added in the middle would give the blocks after it other ids
      // than on a device set up before (sync design §5.6).
      (
        BlockType.heading2,
        t('Sync between devices', 'Synchro entre appareils'),
      ),
      (
        BlockType.paragraph,
        t(
          'Settings > Devices and sync pairs this device with another one on '
              'the same network, after checking a 6-digit code on both '
              'screens; then they sync by themselves, with no server. The '
              'home screen then shows when the last sync was, or that it '
              'failed; a tap opens the list of devices, where each can be '
              'renamed, synced now or forgotten.',
          'Réglages > Appareils et synchronisation associe cet appareil à un autre '
              'sur le même réseau, après vérification d\'un code à 6 chiffres '
              'sur les deux écrans ; ensuite ils se synchronisent seuls, sans '
              'serveur. L\'accueil indique alors la dernière synchro, ou son '
              'échec ; un appui ouvre la liste des appareils, où chacun peut '
              'être renommé, synchronisé tout de suite ou oublié.',
        ),
      ),
    ];
    return _build(noteId, items, {3: transcludedId});
  }

  static List<(Block, String)> _linking(
    String noteId,
    String transcludedId,
    bool fr,
  ) {
    String t(String en, String french) => fr ? french : en;
    final titles = _titles(fr ? 'fr' : 'en');
    final items = <(BlockType, String)>[
      (BlockType.heading1, titles.linking),
      (
        BlockType.paragraph,
        t(
          'This note shows how notes connect. It links back to '
              '[[${titles.welcome}]], which links here: look at the Backlinks list '
              'at the bottom of the screen.',
          'Cette note montre comment les notes se relient. Elle renvoie vers '
              '[[${titles.welcome}]], qui renvoie ici : regarde la liste des '
              'rétroliens en bas de l\'écran.',
        ),
      ),
      (BlockType.heading2, t('Links', 'Liens')),
      (
        BlockType.paragraph,
        t(
          'Type two opening square brackets to search your notes and insert a '
              'link, then tap the link to open the note. A link is the title of '
              'the note, so renaming a note rewrites every link to it. '
              'Backspace right after a link removes it whole.',
          'Tape deux crochets ouvrants pour chercher dans tes notes et '
              'insérer un lien, puis touche le lien pour ouvrir la note. Un '
              'lien est le titre de la note : renommer une note réécrit donc '
              'tous les liens qui y mènent. Retour arrière juste après un lien '
              'le supprime en entier.',
        ),
      ),
      (
        BlockType.paragraph,
        t(
          'A link to a note that does not exist yet is dashed and red, like '
              '[[My first idea]]. Tap it and Cephal offers to create the note.',
          'Un lien vers une note qui n\'existe pas encore est rouge et '
              'pointillé, comme [[My first idea]]. Touche-le et Cephal te '
              'propose de créer la note.',
        ),
      ),
      (
        BlockType.heading2,
        t('Backlinks and mentions', 'Rétroliens et mentions'),
      ),
      (
        BlockType.paragraph,
        t(
          'Under every note, Backlinks lists the blocks that link to it. '
              'Unlinked mentions lists the blocks that only name it in plain '
              'text, each with a Link button that turns the mention into a '
              'link.',
          'Sous chaque note, Rétroliens liste les blocs qui y renvoient. '
              'Mentions non liées liste les blocs qui la nomment seulement en '
              'texte simple, chacun avec un bouton Lier qui transforme la '
              'mention en lien.',
        ),
      ),
      (BlockType.heading2, t('Tags', 'Tags')),
      (
        BlockType.paragraph,
        t(
          'Type a hash sign in a block to pick or create a tag, like '
              '#guide/tags. A slash nests tags: #guide/tags and #guide/basics '
              'both belong to #guide. The tag button in the home bar opens the '
              'Tags page, where you can see every tag with its count, and '
              'rename or delete one everywhere at once.',
          'Tape un dièse dans un bloc pour choisir ou créer un tag, comme '
              '#guide/tags. Une barre oblique imbrique les tags : #guide/tags '
              'et #guide/basics appartiennent tous deux à #guide. Le bouton '
              'tags de la barre d\'accueil ouvre la page Tags, où tu vois '
              'chaque tag avec son nombre, et où tu peux en renommer ou en '
              'supprimer un partout d\'un coup.',
        ),
      ),
      (BlockType.heading2, t('Block references', 'Références de blocs')),
      (
        BlockType.paragraph,
        t(
          'Type two opening parentheses to search a block and reference it. A '
              'block that holds only a reference shows the content of the '
              'original, and editing it edits the original. This one comes '
              'from the first note:',
          'Tape deux parenthèses ouvrantes pour chercher un bloc et le '
              'référencer. Un bloc qui ne contient qu\'une référence affiche '
              'le contenu de l\'original, et le modifier modifie l\'original. '
              'Celui-ci vient de la première note :',
        ),
      ),
      (BlockType.paragraph, '(($transcludedId))'),
      (
        BlockType.paragraph,
        t(
          'The original block shows a link badge with the number of blocks '
              'that reference it; tap it to see them. Deleting a referenced '
              'block asks you first.',
          'Le bloc original affiche un badge avec le nombre de blocs qui le '
              'référencent ; touche-le pour les voir. Supprimer un bloc '
              'référencé te demande d\'abord confirmation.',
        ),
      ),
      (BlockType.heading2, t('Reorganising notes', 'Réorganiser les notes')),
      (
        BlockType.paragraph,
        t(
          'The tree button at the top of a note moves things around without '
              'breaking anything: move the block you are in to another note, '
              'turn it into a note of its own (a link takes its place), split '
              'the note from that block on, or merge another note into this '
              'one. Links, tags and block references follow, and a message '
              'right after lets you undo. The clock button keeps the earlier '
              'versions of the note for 30 days: pick one, see what differs, '
              'and restore it.',
          'Le bouton en arbre en haut d\'une note réorganise sans rien casser '
              ': déplace le bloc où tu es vers une autre note, transforme-le '
              'en note à part entière (un lien prend sa place), scinde la '
              'note à partir de ce bloc, ou fusionne une autre note dans '
              'celle-ci. Les liens, les tags et les références de blocs '
              'suivent, et un message juste après permet d\'annuler. Le bouton '
              'horloge garde les versions précédentes de la note 30 jours : '
              'choisis-en une, vois ce qui diffère, et restaure-la.',
        ),
      ),
      (
        BlockType.paragraph,
        t(
          'Tags for this note: #guide/tags',
          'Tags de cette note : #guide/tags',
        ),
      ),
    ];
    return _build(noteId, items, const {});
  }

  /// Blocks of one note; [fixedIds] gives the id of the block at an index, for
  /// a block another note references.
  static List<(Block, String)> _build(
    String noteId,
    List<(BlockType, String)> items,
    Map<int, String> fixedIds,
  ) {
    final now = DateTime.now();
    return [
      for (var i = 0; i < items.length; i++)
        (
          Block(
            id: fixedIds[i] ?? IdFactory.named('sample:$noteId:$i'),
            parentId: noteId,
            type: items[i].$1,
            order: i.toDouble(),
            createdAt: now,
            updatedAt: now,
          ),
          items[i].$2,
        ),
    ];
  }
}
