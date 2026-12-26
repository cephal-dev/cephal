import 'package:Cephal/models/block.dart';
import 'package:Cephal/models/block_node.dart';
import 'package:Cephal/models/table_model.dart';
import 'package:Cephal/models/table_tree.dart';
import 'package:Cephal/services/database/block_content_database.dart';
import 'package:Cephal/services/database/block_database.dart';
import 'package:Cephal/services/database/block_property_database.dart';
import 'package:Cephal/services/database/tag_database.dart';
import 'package:Cephal/services/factories/block_content_factory.dart';
import 'package:Cephal/services/factories/id_factory.dart';
import 'package:Cephal/utils/block_parser.dart';
import 'package:Cephal/utils/markdown_parser.dart';
import 'package:Cephal/web/page_fetcher.dart';
import 'package:Cephal/web/page_syntax.dart';
import 'package:Cephal/web/readable_page.dart';
import 'package:sqflite/sqflite.dart';

/// The readable text of a web page, kept under its link in a note (FR-9.8,
/// `docs/DERIVED_TEXT_DESIGN.md`).
class PageText {
  PageText({PageFetcher? fetcher}) : fetcher = fetcher ?? PageFetcher();

  final PageFetcher fetcher;

  /// Fetches the page at [url] and reads it. Throws a [FetchException] when
  /// the page cannot be read.
  Future<ReadablePage> read(String url) async {
    final fetched = await fetcher.fetch(Uri.parse(url.trim()));
    return ReadablePage.parse(
      ReadablePage.decode(fetched.bytes, contentType: fetched.contentType),
      fetched.url,
    );
  }

  /// The page's text as Markdown: a line naming the site and the author,
  /// then the article, or the description when no article was found. Nothing
  /// in it is a link to a note, a reference or a tag ([PageSyntax]).
  static String markdownOf(ReadablePage page) {
    final byline = [
      if (page.siteName != null) page.siteName!,
      if (page.author != null && page.author != page.siteName) page.author!,
      if (dayOf(page.published) case final day?) day,
    ].join(' · ');
    return [
      if (byline.isNotEmpty)
        PageSyntax.plain('*${byline.replaceAll('*', '')}*'),
      if (page.hasArticle)
        page.markdown
      else if (page.description != null)
        PageSyntax.plain(page.description!),
    ].join('\n');
  }

  /// The day of an ISO 8601 date (2026-12-18), or null.
  static String? dayOf(String? published) {
    if (published == null) return null;
    final m = RegExp(r'^\d{4}-\d{2}-\d{2}').firstMatch(published.trim());
    return m?.group(0);
  }

  /// [markdown] as blocks, nested under the block [parentId]: each block's
  /// parent, type and text, in document order. Files named in it stay
  /// text; a table is a block per column, row and cell (FR-3.24).
  static List<BlockNode> nodesUnder(String parentId, String markdown) {
    final parsed = MarkdownParser.parse(markdown);
    final items = parsed.pasteBlocks;
    final parents = parsed.pasteParents;
    final made = <String>[];
    final nodes = <BlockNode>[];
    for (var k = 0; k < items.length; k++) {
      final item = items[k];
      final p = k < parents.length ? parents[k] : null;
      final parent = p == null || p >= k ? parentId : made[p];
      // Increasing among the blocks of each parent.
      final siblingOrder = k.toDouble();
      if (item.type == BlockType.table) {
        final table = TableTree.nodesFor(
          TableModel.parse(item.text),
          parentId: parent,
          order: siblingOrder,
        );
        made.add(table.first.id);
        nodes.addAll(table);
        continue;
      }
      final id = IdFactory.generate();
      made.add(id);
      final now = DateTime.now();
      nodes.add(
        BlockNode(
          id: id,
          parentId: parent,
          type: item.type,
          order: siblingOrder,
          blockContent: BlockContentFactory.create(
            blockId: id,
            content: item.text,
          ),
          children: [],
          createdAt: now,
          updatedAt: now,
        ),
      );
    }
    return nodes;
  }

  static const _tableParts = {
    BlockType.table,
    BlockType.tableColumn,
    BlockType.tableRow,
  };

  /// Writes [markdown] as blocks under the link [linkId], folded when
  /// [folded]. Returns the ids of the blocks written.
  static Future<List<String>> writeUnder(
    Transaction txn,
    String linkId,
    String markdown, {
    required bool folded,
  }) async {
    final nodes = nodesUnder(linkId, markdown);
    for (final n in nodes) {
      final block = Block(
        id: n.id,
        parentId: n.parentId,
        type: n.type,
        order: n.order,
        createdAt: n.createdAt,
        updatedAt: n.updatedAt,
      );
      await BlockDatabase.instance.insertBlock(block, txn: txn);
      await BlockContentDatabase.instance.insertBlockContent(
        BlockContentFactory.create(
          blockId: n.id,
          content: n.blockContent.content ?? '',
        ),
        block,
        txn: txn,
      );
    }
    await TagDatabase.syncTags(txn, {
      for (final n in nodes)
        if (!n.type.isVerbatim && !_tableParts.contains(n.type))
          n.id: BlockParser.extractTags(n.blockContent.content ?? ''),
    });
    if (folded && nodes.isNotEmpty) {
      await BlockPropertyDatabase.setValue(
        txn,
        linkId,
        BlockPropertyDatabase.keyCollapsed,
        '1',
      );
    }
    return [for (final n in nodes) n.id];
  }
}
