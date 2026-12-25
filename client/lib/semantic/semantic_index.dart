import 'dart:async';

import 'package:Cephal/models/block.dart';
import 'package:Cephal/models/note_tree.dart';
import 'package:Cephal/semantic/embedder.dart';
import 'package:Cephal/semantic/model_store.dart';
import 'package:Cephal/semantic/note_chunks.dart';
import 'package:Cephal/semantic/semantic_text.dart';
import 'package:Cephal/semantic/note_vectors.dart';
import 'package:Cephal/semantic/vectors.dart';
import 'package:Cephal/services/attachment_store.dart';
import 'package:Cephal/services/database/block_content_database.dart';
import 'package:Cephal/services/database/block_database.dart';
import 'package:Cephal/services/database/note_tree_sql.dart';
import 'package:Cephal/semantic/similarity_scale.dart';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite/sqflite.dart';

/// A note found by meaning (FR-7.9, FR-7.10), with what explains it
/// (FR-7.12): its block closest to the query and how close it is.
class SemanticMatch {
  const SemanticMatch({
    required this.noteId,
    required this.noteTitle,
    required this.blockId,
    required this.blockText,
    required this.similarity,
    this.scale = SimilarityScale.search,
  });

  final String noteId;
  final String noteTitle;

  /// The block of the note that matched best.
  final String blockId;
  final String blockText;

  /// Cosine similarity, from -1 to 1: to compare matches, not to show.
  final double similarity;

  /// What was compared, which [percent] depends on.
  final SimilarityScale scale;

  /// How close it is, as shown: near 0 when nothing is in common.
  int get percent => scale.percent(similarity);

  @override
  String toString() =>
      'SemanticMatch($noteTitle, ${similarity.toStringAsFixed(3)}, $blockText)';
}

/// How far the background indexing is (FR-7.14).
class IndexProgress {
  const IndexProgress(this.done, this.total);
  final int done;
  final int total;
  bool get running => total > 0 && done < total;
}

/// The semantic index (FR-7.8 to FR-7.14).
///
/// Each note is cut into passages of at most 128 tokens ([NoteChunker],
/// `docs/semantic/CHUNKING.md`): consecutive blocks packed together, the
/// title and headings in front. Each passage gets a vector, computed on the
/// device by granite-embedding ([Embedder]), which reads French and English.
/// Each note also gets the mean of its passages' vectors, kept in memory: a
/// search scores every note by that mean first, then the passages of the
/// best notes only. That keeps a search at 50 000 notes to a scan of 50 000
/// vectors.
///
/// The index follows the text: a note whose blocks changed is cut again, and
/// only its passages whose text changed are embedded again, in the
/// background ([update], started by [requestUpdate] after a save). Vectors
/// of a deleted note go with it (foreign keys). Everything is off by default
/// (FR-7.13); turned off, the vectors are deleted.
class SemanticIndex extends ChangeNotifier {
  SemanticIndex({
    ModelStore? store,
    Future<Embedder> Function(String directory)? startEmbedder,
    this.batchSize = 8,
    this.pause = const Duration(milliseconds: 30),
    this.updateDelay = const Duration(seconds: 2),
    this.fullCheckInterval = const Duration(minutes: 2),
  }) : _store = store,
       _startEmbedder = startEmbedder ?? ((dir) => IsolateEmbedder.start(dir));

  static SemanticIndex instance = SemanticIndex();

  static const prefsKey = 'semantic.enabled';

  /// The [version] whose vectors are in the database, to notice a change.
  static const modelKey = 'semantic.model';

  /// Changing the model or how text is prepared changes this: the vectors
  /// already there are deleted and every one is computed again.
  static const version = '${ModelStore.modelName}/2';

  /// The least cosine of a match, shown as 17 %. It belongs to the model: it
  /// lets through the same share of unrelated texts as 0.53 did with the
  /// granite before (`docs/semantic/README.md`).
  static const defaultMinSimilarity = 0.73;

  /// The least cosine of a related note (FR-7.10), higher than a match's: a
  /// search has a question to answer, while a note with nothing close is
  /// better left alone. Measured on 300 articles (`SimilarityScale`): it keeps
  /// 95 % of the pairs of the same article and 10 % of the others. Shown as
  /// 30 %.
  static const relatedMinSimilarity = 0.80;

  /// Blocks with text worth a vector. Code is not: it is not prose.
  static const textTypes = [
    BlockType.paragraph,
    BlockType.heading1,
    BlockType.heading2,
    BlockType.heading3,
    BlockType.listItem,
    BlockType.numberedItem,
    BlockType.quote,
    BlockType.todoItem,
    BlockType.todoDone,
  ];

  ModelStore? _store;
  final Future<Embedder> Function(String directory) _startEmbedder;
  final int batchSize;
  final Duration pause;
  final Duration updateDelay;

  /// A look at every block takes seconds at 50 000 notes: after a save only
  /// the saved note is looked at, and the whole workspace at most this often.
  final Duration fullCheckInterval;

  bool _enabled = false;
  Future<Embedder>? _embedder;
  Timer? _updateTimer;
  bool _updating = false;
  bool _again = false;

  /// What the next update looks at: the whole workspace, or these notes.
  bool _pendingFull = true;
  final Set<String> _pendingNotes = {};
  DateTime? _lastFull;

  /// Bumped when the index is turned off or reset: a running update stops.
  int _generation = 0;

  IndexProgress _progress = const IndexProgress(0, 0);

  /// Note id → unit mean vector. Loaded at the first search.
  NoteVectors? _notes;

  bool get enabled => _enabled;
  IndexProgress get progress => _progress;

  /// The model changed while the features were on (granite-embedding R2
  /// after the first one): the old model and its vectors are gone, and the new one
  /// waits for the user to agree to its download.
  bool get modelChanged => _modelChanged;
  bool _modelChanged = false;

  ModelStore get store =>
      _store ??= ModelStore(AttachmentStore.instance.baseDir);

  set store(ModelStore value) => _store = value;

  // -------------------------------------------------------------- schema

  static Future<void> onCreate(DatabaseExecutor db, int version) async {
    // One vector per passage of a note (`NoteChunker`). [block_ids] are the
    // blocks it reads, separated by spaces, in document order.
    await db.execute('''
      CREATE TABLE IF NOT EXISTS chunk_embedding (
        note_id TEXT NOT NULL REFERENCES block(id) ON DELETE CASCADE,
        seq INTEGER NOT NULL,
        block_ids TEXT NOT NULL,
        media INTEGER NOT NULL DEFAULT 0,
        hash INTEGER NOT NULL,
        scale REAL NOT NULL,
        vector BLOB NOT NULL,
        PRIMARY KEY (note_id, seq)
      )
    ''');
    // What the blocks of a note looked like when its passages were made:
    // a full check reads the notes whose fingerprint changed only.
    await db.execute('''
      CREATE TABLE IF NOT EXISTS semantic_note (
        note_id TEXT PRIMARY KEY REFERENCES block(id) ON DELETE CASCADE,
        fingerprint TEXT NOT NULL
      )
    ''');
    // The mean of a note's passages; [blocks] is how many.
    await db.execute('''
      CREATE TABLE IF NOT EXISTS note_embedding (
        note_id TEXT PRIMARY KEY REFERENCES block(id) ON DELETE CASCADE,
        scale REAL NOT NULL,
        vector BLOB NOT NULL,
        blocks INTEGER NOT NULL
      )
    ''');
  }

  /// Version 15: passages replace one vector per block. The old vectors are
  /// derived data, computed again from the text.
  static Future<void> upgradeTo15(DatabaseExecutor db) async {
    await onCreate(db, 15);
    await db.execute('DROP TABLE IF EXISTS block_embedding');
    await db.delete('note_embedding');
  }

  // ------------------------------------------------------------- settings

  /// Reads the setting; when on, starts the model and an update.
  Future<void> init() async {
    final prefs = await SharedPreferences.getInstance();
    _enabled = prefs.getBool(prefsKey) ?? false;
    await _retireOldModel(prefs);
    if (_enabled && await store.isInstalled()) {
      requestUpdate(immediately: true);
    } else if (_enabled) {
      // The model went missing: the user is asked again.
      _enabled = false;
    }
    notifyListeners();
  }

  /// After a change of model, nothing of the old one is kept: its files,
  /// which nothing reads any more, and its vectors, which are in another
  /// space and cannot be compared with the new ones.
  Future<void> _retireOldModel(SharedPreferences prefs) async {
    await store.deleteRetired();
    if (prefs.getString(modelKey) == version) return;
    await clear();
    await prefs.setString(modelKey, version);
    _modelChanged = _enabled && !await store.isInstalled();
  }

  /// Turns the semantic features on, downloading the model first when it is
  /// not there (the caller has asked the user). Throws
  /// [ModelDownloadException] when the download fails.
  Future<void> enable({
    void Function(int received, int total)? onProgress,
  }) async {
    if (!await store.isInstalled()) {
      await store.download(onProgress: onProgress);
    }
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(prefsKey, true);
    await prefs.setString(modelKey, version);
    _enabled = true;
    _modelChanged = false;
    notifyListeners();
    requestUpdate(immediately: true);
  }

  /// Turns them off: no vector is computed or kept any more (FR-7.13). The
  /// model file stays, unless [deleteModel].
  Future<void> disable({bool deleteModel = false}) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(prefsKey, false);
    _enabled = false;
    _modelChanged = false;
    _generation++;
    _updateTimer?.cancel();
    final embedder = _embedder;
    _embedder = null;
    if (embedder != null) unawaited(embedder.then((e) => e.close()));
    await clear();
    if (deleteModel) await store.delete();
    _progress = const IndexProgress(0, 0);
    notifyListeners();
  }

  /// Deletes every vector.
  Future<void> clear() async {
    final db = await BlockDatabase.instance.database;
    await db.delete('chunk_embedding');
    await db.delete('semantic_note');
    await db.delete('note_embedding');
    _notes = null;
  }

  /// The database was replaced (a restore): the vectors in memory are stale.
  void reset() {
    _generation++;
    _notes = null;
    if (_enabled) requestUpdate();
  }

  /// For tests: on, with [embedder], without settings or download.
  @visibleForTesting
  void useEmbedder(Embedder embedder) {
    _embedder = Future.value(embedder);
    _enabled = true;
  }

  Future<Embedder>? _ready() {
    if (!_enabled) return null;
    return _embedder ??= _startEmbedder(store.directory);
  }

  // ------------------------------------------------------------- indexing

  /// Asks for an update once the user has stopped for [updateDelay]: of the
  /// note [noteId] (a save), or of the whole workspace (something imported,
  /// moved or restored), at most once per [fullCheckInterval].
  void requestUpdate({bool immediately = false, String? noteId}) {
    if (!_enabled) return;
    if (noteId != null) {
      _pendingNotes.add(noteId);
    } else {
      _pendingFull = true;
    }
    var delay = immediately ? Duration.zero : updateDelay;
    final last = _lastFull;
    if (_pendingFull && !immediately && last != null) {
      final wait = fullCheckInterval - DateTime.now().difference(last);
      if (wait > delay) delay = wait;
    }
    _updateTimer?.cancel();
    _updateTimer = Timer(delay, () => unawaited(_run()));
  }

  /// Embeds what is new or changed in the whole workspace. Returns how many
  /// passages got a vector.
  Future<int> update() {
    _pendingFull = true;
    return _run();
  }

  /// Embeds what is new or changed in [noteIds] only, as after a save.
  Future<int> updateNotes(Set<String> noteIds) {
    _pendingNotes.addAll(noteIds);
    return _run();
  }

  Future<int> _run() async {
    final ready = _ready();
    if (ready == null) return 0;
    if (_updating) {
      _again = true;
      return 0;
    }
    _updating = true;
    var embedded = 0;
    try {
      do {
        _again = false;
        final full = _pendingFull;
        final notes = {..._pendingNotes};
        _pendingFull = false;
        _pendingNotes.clear();
        if (full) _lastFull = DateTime.now();
        if (full || notes.isNotEmpty) {
          embedded += await _updateOnce(
            await ready,
            notes: full ? null : notes,
          );
        }
      } while (_again && _enabled);
    } catch (e) {
      debugPrint('Semantic index update failed: $e');
    } finally {
      _updating = false;
      _progress = const IndexProgress(0, 0);
      notifyListeners();
    }
    return embedded;
  }

  /// Text blocks, and the media whose text was extracted (#191): a PDF or a
  /// photo is found by the meaning of its text too.
  static String get _types =>
      [...textTypes, ..._mediaTypes].map((t) => "'${t.name}'").join(', ');

  static const _mediaTypes = [
    BlockType.image,
    BlockType.document,
    BlockType.file,
  ];
  static bool _isMedia(Object? type) => _mediaTypes.any((t) => t.name == type);

  static int? _headingLevel(Object? type) => switch (type) {
    'heading1' => 1,
    'heading2' => 2,
    'heading3' => 3,
    _ => null,
  };

  /// Notes read at once: their blocks are in memory together.
  static const _notesPerPass = 50;

  /// What changed in a note's blocks shows here: their number, the times
  /// their text, file text or place changed, their order and depth. A type
  /// changed to one that is not read, or a block moved out, changes the
  /// number.
  static String _fingerprintSql(String? marks) => '''
    WITH RECURSIVE ${NoteTreeSql.blocksOfNotes(marks)}
    SELECT bn.note_id AS note_id,
           COUNT(*) || ':' || TOTAL(b.updated_at) || ':' ||
           TOTAL(c.updated_at) || ':' || TOTAL(x.updated_at) || ':' ||
           TOTAL(b."order") || ':' || TOTAL(bn.depth) AS fingerprint
    FROM block_note bn
    CROSS JOIN block b ON b.id = bn.block_id
    LEFT JOIN block_content c ON c.block_id = b.id
    LEFT JOIN block_property x
      ON x.block_id = b.id AND x.key = 'extracted_text'
    WHERE b.type IN ($_types)
    GROUP BY bn.note_id
  ''';

  /// Makes the passages of every note whose blocks changed, or of [notes]
  /// only (after a save: always made again, which costs little, since a
  /// passage whose text did not change keeps its vector). Returns how many
  /// passages were embedded.
  Future<int> _updateOnce(Embedder embedder, {Set<String>? notes}) async {
    final generation = _generation;
    final db = await BlockDatabase.instance.database;

    final fingerprints = <String, String>{};
    final dirty = <String>[];
    if (notes == null) {
      for (final r in await db.rawQuery(_fingerprintSql(null))) {
        fingerprints[r['note_id'] as String] = r['fingerprint'] as String;
      }
      final stored = {
        for (final r in await db.query('semantic_note'))
          r['note_id'] as String: r['fingerprint'] as String,
      };
      for (final MapEntry(key: id, value: f) in fingerprints.entries) {
        if (stored[id] != f) dirty.add(id);
      }
      // Notes with nothing left to read, and means left without passages.
      dirty.addAll(stored.keys.where((id) => !fingerprints.containsKey(id)));
      for (final r in await db.rawQuery('''
        SELECT n.note_id FROM note_embedding n
        LEFT JOIN semantic_note s ON s.note_id = n.note_id
        WHERE s.note_id IS NULL
      ''')) {
        dirty.add(r['note_id'] as String);
      }
    } else {
      final ids = notes.toList();
      for (var i = 0; i < ids.length; i += _notesPerPass) {
        final part = ids.sublist(i, (i + _notesPerPass).clamp(0, ids.length));
        final marks = List.filled(part.length, '?').join(',');
        for (final r in await db.rawQuery(_fingerprintSql(marks), part)) {
          fingerprints[r['note_id'] as String] = r['fingerprint'] as String;
        }
      }
      dirty.addAll(ids);
    }

    final distinct = dirty.toSet().toList();
    if (distinct.isEmpty) return 0;
    _progress = IndexProgress(0, distinct.length);
    notifyListeners();
    var embedded = 0;
    for (var i = 0; i < distinct.length; i += _notesPerPass) {
      if (generation != _generation || !_enabled) break;
      final part = distinct.sublist(
        i,
        (i + _notesPerPass).clamp(0, distinct.length),
      );
      embedded += await _rebuild(db, embedder, part, fingerprints, generation);
      _progress = IndexProgress(i + part.length, distinct.length);
      notifyListeners();
    }
    return embedded;
  }

  /// Makes the passages of [noteIds] again, embeds the new ones, and writes
  /// each note's passages and mean in one transaction.
  Future<int> _rebuild(
    Database db,
    Embedder embedder,
    List<String> noteIds,
    Map<String, String> fingerprints,
    int generation,
  ) async {
    final marks = List.filled(noteIds.length, '?').join(',');
    // Every block, to put them in document order: a to-do's parent is its
    // list, which is not read.
    final rows = await db.rawQuery('''
      WITH RECURSIVE ${NoteTreeSql.blocksOfNotes(marks)}
      SELECT b.id, b.parent_id, b.type, bn.note_id, c.content,
             x.value AS extracted
      FROM block_note bn
      CROSS JOIN block b ON b.id = bn.block_id
      LEFT JOIN block_content c ON c.block_id = b.id
      LEFT JOIN block_property x
        ON x.block_id = b.id AND x.key = 'extracted_text'
      ORDER BY b."order", b.id
    ''', noteIds);
    final byNote = <String, List<Map<String, Object?>>>{};
    for (final r in rows) {
      (byNote[r['note_id'] as String] ??= []).add(r);
    }
    final old = <String, Map<int, (double, Uint8List)>>{};
    for (final r in await db.rawQuery(
      'SELECT note_id, hash, scale, vector FROM chunk_embedding '
      'WHERE note_id IN ($marks)',
      noteIds,
    )) {
      (old[r['note_id'] as String] ??= {})[r['hash'] as int] = (
        r['scale'] as double,
        r['vector'] as Uint8List,
      );
    }

    final chunker = NoteChunker(count: embedder.countTokens);
    final planned = <String, List<NoteChunk>>{};
    final todo = <({String text, int hash})>[];
    final asked = <int>{};
    for (final id in noteIds) {
      final chunks = await _chunksOf(chunker, id, byNote[id] ?? const []);
      planned[id] = chunks;
      final known = old[id] ?? const {};
      for (final c in chunks) {
        final hash = textHash(c.text);
        if (known.containsKey(hash) || !asked.add(hash)) continue;
        todo.add((text: c.text, hash: hash));
      }
    }

    final fresh = <int, (double, Uint8List)>{};
    for (var start = 0; start < todo.length; start += batchSize) {
      if (generation != _generation || !_enabled) return 0;
      final batch = todo.sublist(
        start,
        (start + batchSize).clamp(0, todo.length),
      );
      final vectors = await embedder.embed([for (final b in batch) b.text]);
      for (var k = 0; k < batch.length; k++) {
        final q = Vectors.quantize(vectors[k]);
        fresh[batch[k].hash] = (q.scale, q.bytes);
      }
      if (pause > Duration.zero) await Future<void>.delayed(pause);
    }
    if (generation != _generation || !_enabled) return 0;

    await db.transaction((txn) async {
      for (final id in noteIds) {
        await txn.delete(
          'chunk_embedding',
          where: 'note_id = ?',
          whereArgs: [id],
        );
        // The note may have gone while its passages were embedded.
        final exists = await txn.query(
          'block',
          columns: ['id'],
          where: 'id = ?',
          whereArgs: [id],
        );
        final chunks = exists.isEmpty ? const <NoteChunk>[] : planned[id]!;
        final vectors = <Float32List>[];
        for (var seq = 0; seq < chunks.length; seq++) {
          final c = chunks[seq];
          final hash = textHash(c.text);
          final (scale, bytes) = fresh[hash] ?? old[id]![hash]!;
          await txn.insert('chunk_embedding', {
            'note_id': id,
            'seq': seq,
            'block_ids': c.blockIds.join(' '),
            'media': c.media ? 1 : 0,
            'hash': hash,
            'scale': scale,
            'vector': bytes,
          });
          vectors.add(Vectors.dequantize(bytes, scale));
        }
        final fingerprint = fingerprints[id];
        if (exists.isEmpty || fingerprint == null) {
          await txn.delete(
            'semantic_note',
            where: 'note_id = ?',
            whereArgs: [id],
          );
        } else {
          await txn.insert('semantic_note', {
            'note_id': id,
            'fingerprint': fingerprint,
          }, conflictAlgorithm: ConflictAlgorithm.replace);
        }
        if (vectors.isEmpty) {
          await txn.delete(
            'note_embedding',
            where: 'note_id = ?',
            whereArgs: [id],
          );
          _notes?.remove(id);
          continue;
        }
        final q = Vectors.quantize(Vectors.mean(vectors, vectors.first.length));
        await txn.insert('note_embedding', {
          'note_id': id,
          'scale': q.scale,
          'vector': q.bytes,
          'blocks': vectors.length,
        }, conflictAlgorithm: ConflictAlgorithm.replace);
        final kept = _notes;
        if (kept != null) {
          final vector = Vectors.dequantize(q.bytes, q.scale);
          // The first note of all, or another model: read again when needed.
          if (kept.dimension == vector.length) {
            kept[id] = vector;
          } else {
            _notes = null;
          }
        }
      }
    });
    return todo.length;
  }

  /// The passages of the note [noteId] from its [rows], in sibling order.
  static Future<List<NoteChunk>> _chunksOf(
    NoteChunker chunker,
    String noteId,
    List<Map<String, Object?>> rows,
  ) async {
    final ordered = NoteTree.documentOrder(
      noteId,
      rows,
      id: (r) => r['id'] as String,
      parent: (r) => r['parent_id'] as String?,
    );
    // The title is the note's first direct child (nesting design I3).
    final titleRow = rows.where((r) => r['parent_id'] == noteId).firstOrNull;
    final title = prepare((titleRow?['content'] as String?) ?? '');
    final units = <ChunkUnit>[];
    for (final r in ordered) {
      if (identical(r, titleRow)) continue;
      final type = r['type'];
      if (_isMedia(type)) {
        final text = prepare((r['extracted'] as String?) ?? '');
        if (text.isEmpty) continue;
        units.add(
          ChunkUnit(
            r['id'] as String,
            text,
            source: _fileName(r['content'] as String?),
          ),
        );
      } else if (textTypes.any((t) => t.name == type)) {
        units.add(
          ChunkUnit(
            r['id'] as String,
            prepare((r['content'] as String?) ?? ''),
            headingLevel: _headingLevel(type),
          ),
        );
      }
    }
    return chunker.chunks(
      title,
      units,
      titleBlockId: titleRow?['id'] as String?,
    );
  }

  static String _fileName(String? reference) =>
      (reference ?? '').split('/').last;

  // --------------------------------------------------------------- search

  Future<NoteVectors> _noteVectors(Database db) async {
    final cached = _notes;
    if (cached != null) return cached;
    NoteVectors? out;
    for (final r in await db.query('note_embedding')) {
      final vector = Vectors.dequantize(
        r['vector'] as Uint8List,
        r['scale'] as double,
      );
      out ??= NoteVectors(vector.length);
      if (vector.length == out.dimension) out[r['note_id'] as String] = vector;
    }
    return _notes = out ?? NoteVectors(0);
  }

  /// The notes closest in meaning to [query] (FR-7.9), best first, at least
  /// [minSimilarity] close. Empty when the features are off.
  Future<List<SemanticMatch>> search(
    String query, {
    int limit = 10,
    double minSimilarity = defaultMinSimilarity,
    Set<String> excludeNoteIds = const {},
  }) async {
    final ready = _ready();
    final text = prepare(query);
    if (ready == null || !worthEmbedding(text)) return const [];
    final vector = (await (await ready).embed([text])).first;
    return _matches(
      vector,
      limit: limit,
      minSimilarity: minSimilarity,
      exclude: excludeNoteIds,
      query: query,
    );
  }

  /// [search] for what is being typed: the model takes one query at a time,
  /// and while one runs, a newer call replaces those still waiting, which
  /// complete with null without reaching it.
  Future<List<SemanticMatch>?> searchLatest(
    String query, {
    int limit = 10,
  }) async {
    final turn = ++_searchTurn;
    while (_searchBusy) {
      await _searchIdle.future;
      if (turn != _searchTurn) return null;
    }
    _searchBusy = true;
    try {
      return await search(query, limit: limit);
    } finally {
      _searchBusy = false;
      final idle = _searchIdle;
      _searchIdle = Completer<void>();
      idle.complete();
    }
  }

  int _searchTurn = 0;
  bool _searchBusy = false;
  Completer<void> _searchIdle = Completer<void>();

  /// The notes closest to the note [noteId] as a whole (FR-7.10). Empty when
  /// the note has no vector yet.
  Future<List<SemanticMatch>> related(
    String noteId, {
    int limit = 5,
    double minSimilarity = relatedMinSimilarity,
  }) async {
    if (!_enabled) return const [];
    final db = await BlockDatabase.instance.database;
    final vector = (await _noteVectors(db))[noteId];
    if (vector == null) return const [];
    return _matches(
      vector,
      limit: limit,
      minSimilarity: minSimilarity,
      exclude: {noteId},
    );
  }

  /// Notes by their mean vector first, then the passages of the best ones.
  /// A match shows the block of its passage that shares most words with
  /// [query] (its first one when none does, or with no query).
  Future<List<SemanticMatch>> _matches(
    Float32List vector, {
    required int limit,
    required double minSimilarity,
    required Set<String> exclude,
    String? query,
  }) async {
    final db = await BlockDatabase.instance.database;
    final notes = await _noteVectors(db);
    // None yet, or of another model.
    if (notes.dimension != vector.length) return const [];
    final shortlist = [
      for (final (id, _) in notes.closest(
        vector,
        (limit * 10).clamp(50, 200),
        exclude: exclude,
      ))
        id,
    ];
    if (shortlist.isEmpty) return const [];

    final marks = List.filled(shortlist.length, '?').join(',');
    final rows = await db.rawQuery('''
      SELECT note_id, block_ids, media, scale, vector
      FROM chunk_embedding WHERE note_id IN ($marks)
    ''', shortlist);

    final best = <String, (double, List<String>, bool)>{};
    for (final r in rows) {
      final note = r['note_id'] as String;
      final score = Vectors.dot(
        vector,
        Vectors.dequantize(r['vector'] as Uint8List, r['scale'] as double),
      );
      final current = best[note];
      if (current != null && current.$1 >= score) continue;
      best[note] = (
        score,
        (r['block_ids'] as String).split(' '),
        r['media'] == 1,
      );
    }
    final kept =
        best.entries.where((e) => e.value.$1 >= minSimilarity).toList()
          ..sort((a, b) => b.value.$1.compareTo(a.value.$1));
    if (kept.length > limit) kept.removeRange(limit, kept.length);
    if (kept.isEmpty) return const [];

    // The text of the blocks shown, and the notes' titles.
    final ids =
        {
          for (final e in kept) ...[e.key, ...e.value.$2],
        }.toList();
    final texts = <String, String>{};
    for (var i = 0; i < ids.length; i += BlockContentDatabase.maxParameters) {
      final part = ids.sublist(
        i,
        (i + BlockContentDatabase.maxParameters).clamp(0, ids.length),
      );
      for (final r in await db.query(
        'block_content',
        columns: ['block_id', 'content'],
        where: 'block_id IN (${List.filled(part.length, '?').join(',')})',
        whereArgs: part,
      )) {
        texts[r['block_id'] as String] = (r['content'] as String?) ?? '';
      }
    }

    final words = _words(query ?? '');
    return [
      for (final MapEntry(key: note, value: (score, blocks, media)) in kept)
        () {
          final shown = _closest(blocks, texts, words);
          return SemanticMatch(
            noteId: note,
            noteTitle: texts[note] ?? '',
            blockId: shown,
            // A media block shows its file name.
            blockText: media ? _fileName(texts[shown]) : texts[shown] ?? '',
            similarity: score,
            scale:
                query == null ? SimilarityScale.notes : SimilarityScale.search,
          );
        }(),
    ];
  }

  static final _word = RegExp(r'[\p{L}\p{N}]{3,}', unicode: true);

  static Set<String> _words(String text) => {
    for (final m in _word.allMatches(text.toLowerCase())) m.group(0)!,
  };

  /// The block of [blocks] that shares most words with [words]; the first
  /// one when none does.
  static String _closest(
    List<String> blocks,
    Map<String, String> texts,
    Set<String> words,
  ) {
    var shown = blocks.first;
    var most = 0;
    if (words.isEmpty) return shown;
    for (final id in blocks) {
      final shared = _words(texts[id] ?? '').intersection(words).length;
      if (shared > most) {
        most = shared;
        shown = id;
      }
    }
    return shown;
  }

  /// How many passages and notes have a vector.
  Future<({int passages, int notes})> counts() async {
    final db = await BlockDatabase.instance.database;
    final b = await db.rawQuery('SELECT COUNT(*) AS n FROM chunk_embedding');
    final n = await db.rawQuery('SELECT COUNT(*) AS n FROM note_embedding');
    return (passages: b.first['n'] as int, notes: n.first['n'] as int);
  }

  // ----------------------------------------------------------------- text

  /// See [SemanticText.prepare].
  static String prepare(String text) => SemanticText.prepare(text);

  /// See [SemanticText.worthEmbedding].
  static bool worthEmbedding(String text) => SemanticText.worthEmbedding(text);

  /// What tells that the [prepare]d text of a block changed since its
  /// vector.
  static int textHash(String prepared) => _hash('$version\n$prepared');

  /// FNV-1a, 32 bits.
  static int _hash(String s) {
    var h = 0x811c9dc5;
    for (final c in s.codeUnits) {
      h ^= c;
      h = (h * 0x01000193) & 0xffffffff;
    }
    return h;
  }
}
