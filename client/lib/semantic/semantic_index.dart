import 'dart:async';

import 'package:Cephal/models/block.dart';
import 'package:Cephal/semantic/embedder.dart';
import 'package:Cephal/semantic/model_store.dart';
import 'package:Cephal/semantic/semantic_text.dart';
import 'package:Cephal/semantic/vectors.dart';
import 'package:Cephal/services/attachment_store.dart';
import 'package:Cephal/services/database/block_database.dart';
import 'package:Cephal/services/database/note_tree_sql.dart';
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
  });

  final String noteId;
  final String noteTitle;

  /// The block of the note that matched best.
  final String blockId;
  final String blockText;

  /// Cosine similarity, from -1 to 1.
  final double similarity;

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
/// Every text block of a note gets a vector, computed on the device by
/// granite-embedding ([Embedder]), which reads French and English. Each note also gets the mean of its blocks' vectors,
/// kept in memory: a search scores every note by that mean first, then the
/// blocks of the best notes only. That keeps a search at 50 000 notes to a
/// scan of 50 000 vectors.
///
/// The index follows the text: blocks that are new or whose text changed
/// since their vector are embedded again, in the background, a few at a
/// time ([update], started by [requestUpdate] after a save). Vectors of
/// deleted blocks go with them (foreign keys). Everything is off by default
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
  static const version = '${ModelStore.modelName}/1';

  /// The least cosine of a match. granite's cosines sit lower than
  /// bge-micro's: 0.53 lets through the same share of unrelated pairs as 0.6
  /// did with bge-micro (`docs/benchmarks/multilingual-models.md`).
  static const defaultMinSimilarity = 0.53;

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
  Map<String, Float32List>? _notes;

  bool get enabled => _enabled;
  IndexProgress get progress => _progress;

  /// The model changed while the features were on (granite after
  /// bge-micro): the old model and its vectors are gone, and the new one
  /// waits for the user to agree to its download.
  bool get modelChanged => _modelChanged;
  bool _modelChanged = false;

  ModelStore get store =>
      _store ??= ModelStore(AttachmentStore.instance.baseDir);

  set store(ModelStore value) => _store = value;

  // -------------------------------------------------------------- schema

  static Future<void> onCreate(DatabaseExecutor db, int version) async {
    await db.execute('''
      CREATE TABLE IF NOT EXISTS block_embedding (
        block_id TEXT PRIMARY KEY REFERENCES block(id) ON DELETE CASCADE,
        note_id TEXT NOT NULL,
        hash INTEGER NOT NULL,
        scale REAL NOT NULL,
        vector BLOB NOT NULL,
        updated_at INTEGER NOT NULL
      )
    ''');
    await db.execute(
      'CREATE INDEX IF NOT EXISTS idx_block_embedding_note '
      'ON block_embedding(note_id)',
    );
    await db.execute('''
      CREATE TABLE IF NOT EXISTS note_embedding (
        note_id TEXT PRIMARY KEY REFERENCES block(id) ON DELETE CASCADE,
        scale REAL NOT NULL,
        vector BLOB NOT NULL,
        blocks INTEGER NOT NULL
      )
    ''');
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
    await db.delete('block_embedding');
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
  /// blocks got a vector.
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
  static String get _types => [
    ...textTypes,
    ..._mediaTypes,
  ].map((t) => "'${t.name}'").join(', ');

  static const _mediaTypes = [
    BlockType.image,
    BlockType.document,
    BlockType.file,
  ];
  static bool _isMedia(Object? type) => _mediaTypes.any((t) => t.name == type);

  /// Looks at every block, or only at the blocks of [notes] (and the
  /// blocks whose vector says they were in them).
  Future<int> _updateOnce(Embedder embedder, {Set<String>? notes}) async {
    final generation = _generation;
    final db = await BlockDatabase.instance.database;
    final dirty = <String>{...?notes};
    final scope = notes?.toList() ?? const <String>[];
    final marks = List.filled(scope.length, '?').join(',');
    // The blocks of those notes at any depth (FR-3.28), walking down from
    // them, and the blocks whose vector says they were in them. An `OR` of
    // the two would read every block.
    final notesOf = NoteTreeSql.blocksOfNotes(notes == null ? null : marks);
    final inScope =
        notes == null
            ? ''
            : 'AND b.id IN (SELECT block_id FROM block_note '
                'UNION SELECT block_id FROM block_embedding '
                'WHERE note_id IN ($marks))';

    // Blocks that no longer qualify (type changed, out of a note).
    final gone = await db.rawQuery(
      '''
      WITH RECURSIVE $notesOf
      SELECT e.block_id, e.note_id FROM block_embedding e
      JOIN block b ON b.id = e.block_id
      LEFT JOIN block_note bn ON bn.block_id = b.id
      WHERE (b.type NOT IN ($_types) OR bn.note_id IS NULL)
      $inScope
    ''',
      [...scope, ...scope],
    );
    if (gone.isNotEmpty) {
      await db.transaction((txn) async {
        for (final r in gone) {
          dirty.add(r['note_id'] as String);
          await txn.delete(
            'block_embedding',
            where: 'block_id = ?',
            whereArgs: [r['block_id']],
          );
        }
      });
    }
    // Blocks deleted with the text (foreign keys): their note's mean is stale.
    // (A note looked at alone is computed again anyway.)
    for (final r
        in notes != null
            ? const <Map<String, Object?>>[]
            : await db.rawQuery('''
      SELECT n.note_id FROM note_embedding n
      LEFT JOIN (SELECT note_id, COUNT(*) AS c FROM block_embedding
                 GROUP BY note_id) e ON e.note_id = n.note_id
      WHERE e.c IS NULL OR e.c <> n.blocks
      UNION
      SELECT DISTINCT e.note_id FROM block_embedding e
      LEFT JOIN note_embedding n ON n.note_id = e.note_id
      WHERE n.note_id IS NULL
    ''')) {
      dirty.add(r['note_id'] as String);
    }

    final rows = await db.rawQuery(
      '''
      WITH RECURSIVE $notesOf
      SELECT b.id, b.type, bn.note_id AS note_id, c.content,
             x.value AS extracted, e.hash, e.note_id AS old_note
      FROM block_note bn
      CROSS JOIN block b ON b.id = bn.block_id
      JOIN block_content c ON c.block_id = b.id
      LEFT JOIN block_property x
        ON x.block_id = b.id AND x.key = 'extracted_text'
      LEFT JOIN block_embedding e ON e.block_id = b.id
      WHERE b.type IN ($_types)
        AND (e.block_id IS NULL OR c.updated_at > e.updated_at
             OR x.updated_at > e.updated_at
             OR e.note_id <> bn.note_id)
        $inScope
    ''',
      [...scope, ...scope],
    );

    final todo = <({String id, String note, String text, int hash})>[];
    final now = DateTime.now().millisecondsSinceEpoch;
    await db.transaction((txn) async {
      for (final r in rows) {
        final id = r['id'] as String;
        final note = r['note_id'] as String;
        final old = r['old_note'] as String?;
        // A media block is read by its extracted text, not its file name.
        final text = prepare(
          ((_isMedia(r['type']) ? r['extracted'] : r['content']) as String?) ??
              '',
        );
        if (!worthEmbedding(text)) {
          if (old != null) {
            dirty.add(old);
            await txn.delete(
              'block_embedding',
              where: 'block_id = ?',
              whereArgs: [id],
            );
          }
          continue;
        }
        final hash = textHash(text);
        if (r['hash'] == hash) {
          // Same text: only where it lives may have changed.
          if (old != note) dirty.addAll([note, if (old != null) old]);
          await txn.update(
            'block_embedding',
            {'note_id': note, 'updated_at': now},
            where: 'block_id = ?',
            whereArgs: [id],
          );
          continue;
        }
        if (old != null && old != note) dirty.add(old);
        todo.add((id: id, note: note, text: text, hash: hash));
      }
    });

    _progress = IndexProgress(0, todo.length);
    notifyListeners();
    for (var start = 0; start < todo.length; start += batchSize) {
      if (generation != _generation || !_enabled) return start;
      final batch = todo.sublist(
        start,
        (start + batchSize).clamp(0, todo.length),
      );
      final vectors = await embedder.embed([for (final b in batch) b.text]);
      if (generation != _generation || !_enabled) return start;
      final at = DateTime.now().millisecondsSinceEpoch;
      await db.transaction((txn) async {
        for (var i = 0; i < batch.length; i++) {
          final q = Vectors.quantize(vectors[i]);
          // The block may have gone while its vector was computed.
          final exists = await txn.query(
            'block',
            columns: ['id'],
            where: 'id = ?',
            whereArgs: [batch[i].id],
          );
          if (exists.isEmpty) continue;
          await txn.insert('block_embedding', {
            'block_id': batch[i].id,
            'note_id': batch[i].note,
            'hash': batch[i].hash,
            'scale': q.scale,
            'vector': q.bytes,
            'updated_at': at,
          }, conflictAlgorithm: ConflictAlgorithm.replace);
          dirty.add(batch[i].note);
        }
      });
      _progress = IndexProgress(start + batch.length, todo.length);
      notifyListeners();
      if (pause > Duration.zero) await Future<void>.delayed(pause);
    }

    await _refreshNotes(db, dirty);
    return todo.length;
  }

  /// Computes the mean vector of each note of [noteIds] again.
  Future<void> _refreshNotes(Database db, Set<String> noteIds) async {
    if (noteIds.isEmpty) return;
    final ids = noteIds.toList();
    for (var i = 0; i < ids.length; i += 500) {
      final chunk = ids.sublist(i, (i + 500).clamp(0, ids.length));
      final marks = List.filled(chunk.length, '?').join(',');
      final rows = await db.rawQuery(
        'SELECT note_id, scale, vector FROM block_embedding '
        'WHERE note_id IN ($marks)',
        chunk,
      );
      final byNote = <String, List<Float32List>>{};
      for (final r in rows) {
        (byNote[r['note_id'] as String] ??= []).add(
          Vectors.dequantize(r['vector'] as Uint8List, r['scale'] as double),
        );
      }
      await db.transaction((txn) async {
        for (final id in chunk) {
          final vectors = byNote[id];
          if (vectors == null || vectors.isEmpty) {
            await txn.delete(
              'note_embedding',
              where: 'note_id = ?',
              whereArgs: [id],
            );
            _notes?.remove(id);
            continue;
          }
          final mean = Vectors.mean(vectors, vectors.first.length);
          final q = Vectors.quantize(mean);
          await txn.insert('note_embedding', {
            'note_id': id,
            'scale': q.scale,
            'vector': q.bytes,
            'blocks': vectors.length,
          }, conflictAlgorithm: ConflictAlgorithm.replace);
          _notes?[id] = Vectors.dequantize(q.bytes, q.scale);
        }
      });
    }
  }

  // --------------------------------------------------------------- search

  Future<Map<String, Float32List>> _noteVectors(Database db) async {
    final cached = _notes;
    if (cached != null) return cached;
    final out = <String, Float32List>{};
    for (final r in await db.query('note_embedding')) {
      out[r['note_id'] as String] = Vectors.dequantize(
        r['vector'] as Uint8List,
        r['scale'] as double,
      );
    }
    return _notes = out;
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
    double minSimilarity = defaultMinSimilarity,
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

  /// Notes by their mean vector first, then the blocks of the best ones.
  Future<List<SemanticMatch>> _matches(
    Float32List vector, {
    required int limit,
    required double minSimilarity,
    required Set<String> exclude,
  }) async {
    final db = await BlockDatabase.instance.database;
    final notes = await _noteVectors(db);
    final candidates = <(String, double)>[];
    for (final MapEntry(key: id, value: v) in notes.entries) {
      if (exclude.contains(id)) continue;
      candidates.add((id, Vectors.dot(vector, v)));
    }
    candidates.sort((a, b) => b.$2.compareTo(a.$2));
    final shortlist = [
      for (final c in candidates.take((limit * 10).clamp(50, 200))) c.$1,
    ];
    if (shortlist.isEmpty) return const [];

    final marks = List.filled(shortlist.length, '?').join(',');
    final rows = await db.rawQuery('''
      SELECT e.block_id, e.note_id, e.scale, e.vector, c.content,
             t.content AS title, b.type
      FROM block_embedding e
      JOIN block b ON b.id = e.block_id
      JOIN block_content c ON c.block_id = e.block_id
      JOIN block_content t ON t.block_id = e.note_id
      WHERE e.note_id IN ($marks)
    ''', shortlist);

    final best = <String, SemanticMatch>{};
    for (final r in rows) {
      final note = r['note_id'] as String;
      final score = Vectors.dot(
        vector,
        Vectors.dequantize(r['vector'] as Uint8List, r['scale'] as double),
      );
      final current = best[note];
      if (current != null && current.similarity >= score) continue;
      best[note] = SemanticMatch(
        noteId: note,
        noteTitle: (r['title'] as String?) ?? '',
        blockId: r['block_id'] as String,
        // A media block shows its file name.
        blockText:
            _isMedia(r['type'])
                ? ((r['content'] as String?) ?? '').split('/').last
                : (r['content'] as String?) ?? '',
        similarity: score,
      );
    }
    final out =
        best.values.where((m) => m.similarity >= minSimilarity).toList()
          ..sort((a, b) => b.similarity.compareTo(a.similarity));
    return out.take(limit).toList();
  }

  /// How many blocks and notes have a vector.
  Future<({int blocks, int notes})> counts() async {
    final db = await BlockDatabase.instance.database;
    final b = await db.rawQuery('SELECT COUNT(*) AS n FROM block_embedding');
    final n = await db.rawQuery('SELECT COUNT(*) AS n FROM note_embedding');
    return (blocks: b.first['n'] as int, notes: n.first['n'] as int);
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
