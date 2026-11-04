import 'package:Cephal/models/block.dart';
import 'package:Cephal/services/database/block_content_database.dart';
import 'package:Cephal/services/database/block_database.dart';
import 'package:Cephal/services/database/block_reference_database.dart';
import 'package:Cephal/services/database/link_database.dart';
import 'package:Cephal/services/database/tag_database.dart';
import 'package:Cephal/services/factories/block_content_factory.dart';
import 'package:Cephal/services/factories/block_factory.dart';
import 'package:Cephal/utils/block_parser.dart';

import 'package:sqflite/sqflite.dart';

/// The "Getting started" folder created on the first launch: two notes that
/// show every feature by using it. Edit or delete them freely.
class SampleContent {
  SampleContent._();

  static const folderName = 'Getting started';
  static const welcomeTitle = 'Welcome to Cephal';
  static const linkingTitle = 'Linking and organising';

  /// The paragraph of the first note that the second one transcludes.
  static const _transcludedText =
      'Every line is a block. Press Enter to start a new one, press Backspace '
      'in an empty block to remove it, and drag a block by its handle to '
      'reorder it. Changes are saved on their own a couple of seconds after '
      'you stop typing.';

  /// Creates the folder and its notes. Call it once, on a brand new database.
  static Future<void> seed(Database db) async {
    final folder = BlockFactory.create(type: BlockType.folder, order: 0);
    final welcome = BlockFactory.create(
      type: BlockType.note,
      parent: folder.id,
      order: 0,
    );
    final linking = BlockFactory.create(
      type: BlockType.note,
      parent: folder.id,
      order: 1,
    );
    final transcludedBlock = BlockFactory.create();

    final welcomeBlocks = _welcome(welcome.id, transcludedBlock.id);
    final linkingBlocks = _linking(linking.id, transcludedBlock.id);

    await db.transaction((txn) async {
      Future<void> add(Block block, String text) async {
        await BlockDatabase.instance.insertBlock(block, txn: txn);
        await BlockContentDatabase.instance.insertBlockContent(
          BlockContentFactory.create(blockId: block.id, content: text),
          block,
          txn: txn,
        );
      }

      await add(folder, folderName);
      await add(welcome, welcomeTitle);
      await add(linking, linkingTitle);
      for (final (block, text) in [...welcomeBlocks, ...linkingBlocks]) {
        await add(block, text);
      }

      // The indexes are rebuilt from the text, like a save of the note does.
      // Code is not read for tags, links or references.
      final texts = [
        for (final entry in [...welcomeBlocks, ...linkingBlocks])
          if (entry.$1.type != BlockType.code) entry,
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

  static List<(Block, String)> _welcome(String noteId, String transcludedId) {
    final items = <(BlockType, String)>[
      (BlockType.heading1, welcomeTitle),
      (
        BlockType.paragraph,
        'Cephal is a notebook that lives on this device: everything you write '
            'is stored locally, as blocks. This folder holds two example notes '
            'that explain the app by using it. Edit them, or delete the '
            'folder whenever you like.',
      ),
      (BlockType.heading2, 'Blocks'),
      (BlockType.paragraph, _transcludedText),
      (BlockType.heading2, 'Headings and lists'),
      (
        BlockType.paragraph,
        'Type "# ", "## " or "### " at the start of a block to make a '
            'heading, and "- " to make a list item:',
      ),
      (BlockType.listItem, 'one item per block'),
      (BlockType.listItem, 'press Enter on an empty item to leave the list'),
      (BlockType.heading2, 'Quotes, numbered lists and code'),
      (
        BlockType.paragraph,
        'Type "> " for a quote, "1. " for a numbered list, or three '
            'backticks for a code block. In code, Enter adds a line and Enter '
            'on an empty last line leaves the block; nothing in it is read as '
            'a heading, a link or a tag.',
      ),
      (BlockType.quote, 'This block is a quote.'),
      (BlockType.numberedItem, 'numbers follow each other'),
      (BlockType.numberedItem, 'and start again after any other block'),
      (BlockType.code, 'print("hello")\n# not a heading, not a tag'),
      (BlockType.heading2, 'The slash menu'),
      (
        BlockType.paragraph,
        'Type a slash at the start of a word to open a menu: choose a block '
            'type with the arrow keys and Enter, or insert an image or a PDF '
            'straight into the note. A cross on the image or the PDF removes '
            'it again, and its file with it.',
      ),
      (BlockType.heading2, 'Folders and the home screen'),
      (
        BlockType.paragraph,
        'The folder button creates a folder. Drag a note onto a folder to '
            'move it in, onto a breadcrumb to move it up, or onto the drop '
            'zone to send it back to the root. The + button adds a note, a '
            'quick note, an image or a PDF.',
      ),
      (BlockType.heading2, 'Quick capture and sharing'),
      (
        BlockType.paragraph,
        'Quick note (also Ctrl/Cmd+N on desktop, or the app-icon shortcut on '
            'a phone) opens an empty note in the Inbox. Text, links, images '
            'and PDFs shared from other apps land in the Inbox too. A note '
            'you leave empty is not kept.',
      ),
      (BlockType.heading2, 'Web links, images and PDFs'),
      (
        BlockType.paragraph,
        'Paste a web address alone in a block and it becomes a bookmark with '
            'a preview. Images and PDFs are copied into the app, and the text '
            'they contain is read in the background so that search can find '
            'it.',
      ),
      (BlockType.heading2, 'Search'),
      (
        BlockType.paragraph,
        'The search bar looks in every block. Type a hash sign there to pick '
            'a tag: it stays in the bar as a chip you can remove with its '
            'cross. Add several tags, and the words you type are searched '
            'only in the notes that carry all of them. Try the tag below.',
      ),
      (BlockType.heading2, 'Select and copy'),
      (
        BlockType.paragraph,
        'Ctrl/Cmd+A selects the text of a block; press it a second time to '
            'select every block of the note. Ctrl/Cmd+C then copies the whole '
            'note as Markdown, ready to paste into any other app: headings, '
            'lists, links and tags are kept, and a block reference is '
            'replaced by the text it points to. Backspace, Delete and Escape '
            'only end the selection.',
      ),
      (BlockType.heading2, 'Where to go next'),
      (
        BlockType.paragraph,
        'Open [[$linkingTitle]] to learn how notes connect to each other.',
      ),
      (
        BlockType.paragraph,
        'Tip: this sentence names $linkingTitle without linking to it, so it '
            'shows up under "Unlinked mentions" at the bottom of that note.',
      ),
      (BlockType.paragraph, 'Tags for this note: #welcome #guide/basics'),
    ];
    return _build(noteId, items, {3: transcludedId});
  }

  static List<(Block, String)> _linking(String noteId, String transcludedId) {
    final items = <(BlockType, String)>[
      (BlockType.heading1, linkingTitle),
      (
        BlockType.paragraph,
        'This note shows how notes connect. It links back to '
            '[[$welcomeTitle]], which links here: look at the Backlinks list '
            'at the bottom of the screen.',
      ),
      (BlockType.heading2, 'Links'),
      (
        BlockType.paragraph,
        'Type two opening square brackets to search your notes and insert a '
            'link, then tap the link to open the note. A link is the title of '
            'the note, so renaming a note rewrites every link to it. '
            'Backspace right after a link removes it whole.',
      ),
      (
        BlockType.paragraph,
        'A link to a note that does not exist yet is dashed and red, like '
            '[[My first idea]]. Tap it and Cephal offers to create the note.',
      ),
      (BlockType.heading2, 'Backlinks and mentions'),
      (
        BlockType.paragraph,
        'Under every note, Backlinks lists the blocks that link to it. '
            'Unlinked mentions lists the blocks that only name it in plain '
            'text, each with a Link button that turns the mention into a '
            'link.',
      ),
      (BlockType.heading2, 'Tags'),
      (
        BlockType.paragraph,
        'Type a hash sign in a block to pick or create a tag, like '
            '#guide/tags. A slash nests tags: #guide/tags and #guide/basics '
            'both belong to #guide. The tag button in the home bar opens the '
            'Tags page, where you can see every tag with its count, and '
            'rename or delete one everywhere at once.',
      ),
      (BlockType.heading2, 'Block references'),
      (
        BlockType.paragraph,
        'Type two opening parentheses to search a block and reference it. A '
            'block that holds only a reference shows the content of the '
            'original, and editing it edits the original. This one comes '
            'from the first note:',
      ),
      (BlockType.paragraph, '(($transcludedId))'),
      (
        BlockType.paragraph,
        'The original block shows a link badge with the number of blocks '
            'that reference it; tap it to see them. Deleting a referenced '
            'block asks you first.',
      ),
      (BlockType.paragraph, 'Tags for this note: #guide/tags'),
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
            id: fixedIds[i] ?? BlockFactory.create().id,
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
