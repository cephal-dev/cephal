import 'package:Cephal/services/database/block_database.dart';
import 'package:Cephal/services/database/block_property_database.dart';
import 'package:Cephal/services/markdown_importer.dart';
import 'package:Cephal/web/page_fetcher.dart';
import 'package:Cephal/web/readable_page.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// A page kept as a note.
class CapturedPage {
  CapturedPage(this.noteId, this.title, {required this.hasArticle});

  final String noteId;

  /// The note's title (the page's, made unique).
  final String title;

  /// False when only the page's description could be read.
  final bool hasArticle;
}

/// Web page capture (FR-9.8): a link becomes a note holding the page's
/// readable text, searchable and readable offline. The note starts with the
/// link itself (a bookmark with its preview) and keeps it in a `source`
/// property.
class WebCapture {
  WebCapture({PageFetcher? fetcher, this.indexMedia = true})
    : fetcher = fetcher ?? PageFetcher();

  final PageFetcher fetcher;

  /// Passed on to [MarkdownImporter]; tests turn it off.
  final bool indexMedia;

  /// The property that keeps the page's address on its note.
  static const sourceKey = 'source';

  static const _sharedKey = 'webCapture.shared';

  /// Whether a link shared from another app is captured (true by default) or
  /// kept as a bookmark only.
  static Future<bool> capturesShared() async =>
      (await SharedPreferences.getInstance()).getBool(_sharedKey) ?? true;

  static Future<void> setCapturesShared(bool value) async =>
      (await SharedPreferences.getInstance()).setBool(_sharedKey, value);

  /// Fetches [url] and writes its page as a note in [parentId] (null = the
  /// root). Throws a [FetchException] when the page cannot be read.
  Future<CapturedPage> capture(String url, {String? parentId}) async {
    final uri = Uri.parse(url.trim());
    final fetched = await fetcher.fetch(uri);
    final page = ReadablePage.parse(
      ReadablePage.decode(fetched.bytes, contentType: fetched.contentType),
      fetched.url,
    );
    return save(page, source: url.trim(), parentId: parentId);
  }

  /// Writes [page] as a note. [source] is the link as it was given, which
  /// the note keeps (a redirect may lead elsewhere).
  Future<CapturedPage> save(
    ReadablePage page, {
    required String source,
    String? parentId,
  }) async {
    final noteId = await MarkdownImporter(
      indexMedia: indexMedia,
    ).importText(markdownOf(page, source: source), parentId: parentId);
    final db = await BlockDatabase.instance.database;
    await BlockPropertyDatabase.setValue(db, noteId, sourceKey, source);
    final title =
        (await db.rawQuery(
              'SELECT content FROM block_content WHERE block_id = ?',
              [noteId],
            )).firstOrNull?['content']
            as String? ??
        page.title;
    return CapturedPage(noteId, title, hasArticle: page.hasArticle);
  }

  /// The note's Markdown: the title, the link, a line naming the site and the
  /// author, then the article, or the description when no article was found.
  static String markdownOf(ReadablePage page, {required String source}) {
    final byline = [
      if (page.siteName != null) page.siteName!,
      if (page.author != null && page.author != page.siteName) page.author!,
      if (_day(page.published) case final day?) day,
    ].join(' · ');
    return [
      '# ${page.title}',
      '<$source>',
      if (byline.isNotEmpty) '*${byline.replaceAll('*', '')}*',
      if (page.hasArticle)
        page.markdown
      else if (page.description != null)
        page.description!,
    ].join('\n');
  }

  /// The day of an ISO 8601 date (2026-12-18), or null.
  static String? _day(String? published) {
    if (published == null) return null;
    final m = RegExp(r'^\d{4}-\d{2}-\d{2}').firstMatch(published.trim());
    return m?.group(0);
  }
}
