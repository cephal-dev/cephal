import 'dart:async';
import 'dart:convert';
import 'dart:ffi';
import 'dart:io';
import 'dart:isolate';

import 'package:Cephal/spell/spell_backend.dart';
import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;

/// Spell checking with Hunspell (FR-3.25), the checker of Linux desktops.
/// The library is the system's `libhunspell`; the French and English
/// dictionaries are shipped with the app (`assets/dictionaries/`), with the
/// system's `/usr/share/hunspell` as a fallback. Hunspell runs in a
/// background isolate: loading a dictionary takes a moment and must never
/// delay typing.
class HunspellBackend extends SpellBackend {
  HunspellBackend({List<String>? dictionaryDirs})
    : _dirs = dictionaryDirs ?? defaultDictionaryDirs();

  final List<String> _dirs;
  _Worker? _worker;

  /// Where dictionaries are looked for, first found wins.
  static List<String> defaultDictionaryDirs() {
    final exeDir = p.dirname(Platform.resolvedExecutable);
    return [
      if (Platform.environment['CEPHAL_DICT_DIR'] case final dir?) dir,
      p.join(exeDir, 'data', 'flutter_assets', 'assets', 'dictionaries'),
      '/usr/share/hunspell',
      '/usr/share/myspell',
      '/usr/share/myspell/dicts',
    ];
  }

  /// The dictionary names tried for a language, in order.
  static const _names = {
    'fr': ['fr', 'fr_FR'],
    'en': ['en_US', 'en', 'en_GB'],
    'de': ['de_DE', 'de'],
    'es': ['es', 'es_ES'],
    'it': ['it_IT', 'it'],
  };

  /// The `.aff` file (without extension) of [language], or null.
  String? dictionaryOf(String language) {
    for (final dir in _dirs) {
      for (final name in _names[language] ?? [language]) {
        final base = p.join(dir, name);
        if (File('$base.aff').existsSync() && File('$base.dic').existsSync()) {
          return base;
        }
      }
    }
    return null;
  }

  /// Whether the Hunspell library can be loaded here.
  static bool get libraryAvailable {
    try {
      _openLibrary();
      return true;
    } catch (_) {
      return false;
    }
  }

  @override
  Future<Set<String>> languages() async {
    if (!libraryAvailable) return {};
    return {
      for (final language in _names.keys)
        if (dictionaryOf(language) != null) language,
    };
  }

  Future<_Worker> _start() async => _worker ??= await _Worker.spawn();

  @override
  Future<Set<String>> unknown(String language, List<String> words) async {
    final base = dictionaryOf(language);
    if (base == null || words.isEmpty) return {};
    final worker = await _start();
    final result = await worker.ask(['unknown', base, words]);
    return (result as List).cast<String>().toSet();
  }

  @override
  Future<List<String>> suggest(String language, String word) async {
    final base = dictionaryOf(language);
    if (base == null) return const [];
    final worker = await _start();
    final result = await worker.ask(['suggest', base, word]);
    return (result as List).cast<String>();
  }

  @override
  Future<void> dispose() async {
    _worker?.close();
    _worker = null;
  }
}

DynamicLibrary _openLibrary() {
  Object? last;
  for (final name in const [
    'libhunspell-1.7.so.0',
    'libhunspell-1.7.so',
    'libhunspell.so',
    'libhunspell-1.6.so.0',
  ]) {
    try {
      return DynamicLibrary.open(name);
    } catch (e) {
      last = e;
    }
  }
  throw StateError('Hunspell not found: $last');
}

/// The background isolate that owns the Hunspell handles.
class _Worker {
  _Worker(this._isolate, this._send, this._replies);

  final Isolate _isolate;
  final SendPort _send;
  final ReceivePort _replies;
  final Map<int, Completer<Object?>> _pending = {};
  int _next = 0;

  static Future<_Worker> spawn() async {
    final replies = ReceivePort();
    final isolate = await Isolate.spawn(_main, replies.sendPort);
    final completer = Completer<SendPort>();
    late _Worker worker;
    replies.listen((message) {
      if (message is SendPort) {
        completer.complete(message);
        return;
      }
      final [id as int, result] = message as List;
      worker._pending.remove(id)?.complete(result);
    });
    worker = _Worker(isolate, await completer.future, replies);
    return worker;
  }

  Future<Object?> ask(List<Object> request) {
    final id = _next++;
    final completer = _pending[id] = Completer<Object?>();
    _send.send([id, ...request]);
    return completer.future;
  }

  void close() {
    _isolate.kill(priority: Isolate.immediate);
    _replies.close();
    for (final c in _pending.values) {
      c.complete(const <String>[]);
    }
    _pending.clear();
  }

  static void _main(SendPort replies) {
    final requests = ReceivePort();
    replies.send(requests.sendPort);
    final hunspell = _Hunspell(_openLibrary());
    requests.listen((message) {
      final [id as int, kind as String, base as String, arg] = message as List;
      Object result;
      try {
        final handle = hunspell.handle(base);
        result = switch (kind) {
          'unknown' => [
            for (final w in (arg as List).cast<String>())
              if (!hunspell.spell(handle, w)) w,
          ],
          _ => hunspell.suggest(handle, arg as String),
        };
      } catch (e) {
        debugPrint('Hunspell failed: $e');
        result = const <String>[];
      }
      replies.send([id, result]);
    });
  }
}

typedef _CreateC = Pointer<Void> Function(Pointer<Char>, Pointer<Char>);
typedef _SpellC = Int Function(Pointer<Void>, Pointer<Char>);
typedef _SpellDart = int Function(Pointer<Void>, Pointer<Char>);
typedef _SuggestC =
    Int Function(Pointer<Void>, Pointer<Pointer<Pointer<Char>>>, Pointer<Char>);
typedef _SuggestDart =
    int Function(Pointer<Void>, Pointer<Pointer<Pointer<Char>>>, Pointer<Char>);
typedef _FreeListC =
    Void Function(Pointer<Void>, Pointer<Pointer<Pointer<Char>>>, Int);
typedef _FreeListDart =
    void Function(Pointer<Void>, Pointer<Pointer<Pointer<Char>>>, int);

/// The few functions of Hunspell's C API that are needed. The dictionaries
/// shipped are UTF-8 (`SET UTF-8`).
class _Hunspell {
  _Hunspell(DynamicLibrary lib)
    : _create = lib.lookupFunction<_CreateC, _CreateC>('Hunspell_create'),
      _spell = lib.lookupFunction<_SpellC, _SpellDart>('Hunspell_spell'),
      _suggest = lib.lookupFunction<_SuggestC, _SuggestDart>(
        'Hunspell_suggest',
      ),
      _freeList = lib.lookupFunction<_FreeListC, _FreeListDart>(
        'Hunspell_free_list',
      );

  final _CreateC _create;
  final _SpellDart _spell;
  final _SuggestDart _suggest;
  final _FreeListDart _freeList;
  final Map<String, Pointer<Void>> _handles = {};

  Pointer<Void> handle(String base) => _handles.putIfAbsent(base, () {
    final aff = _utf8('$base.aff');
    final dic = _utf8('$base.dic');
    try {
      final h = _create(aff, dic);
      if (h == nullptr) throw StateError('Hunspell could not load $base');
      return h;
    } finally {
      _free(aff);
      _free(dic);
    }
  });

  bool spell(Pointer<Void> handle, String word) {
    final w = _utf8(word);
    try {
      return _spell(handle, w) != 0;
    } finally {
      _free(w);
    }
  }

  List<String> suggest(Pointer<Void> handle, String word) {
    final w = _utf8(word);
    final list = _malloc<Pointer<Pointer<Char>>>(sizeOf<Pointer>());
    try {
      final n = _suggest(handle, list, w);
      final result = <String>[
        for (var i = 0; i < n; i++) _fromUtf8(list.value[i]),
      ];
      if (n > 0) _freeList(handle, list, n);
      return result;
    } finally {
      _free(w);
      _free(list);
    }
  }
}

// A tiny allocator over the C library, so that `package:ffi` is not needed.
final DynamicLibrary _libc = DynamicLibrary.process();
final _mallocC = _libc
    .lookupFunction<Pointer<Void> Function(Size), Pointer<Void> Function(int)>(
      'malloc',
    );
final _freeC = _libc
    .lookupFunction<Void Function(Pointer<Void>), void Function(Pointer<Void>)>(
      'free',
    );

Pointer<T> _malloc<T extends NativeType>(int bytes) {
  final p = _mallocC(bytes);
  if (p == nullptr) throw StateError('Out of memory');
  return p.cast<T>();
}

void _free(Pointer pointer) => _freeC(pointer.cast());

Pointer<Char> _utf8(String text) {
  final bytes = utf8.encode(text);
  final p = _malloc<Uint8>(bytes.length + 1);
  p.asTypedList(bytes.length + 1)
    ..setAll(0, bytes)
    ..[bytes.length] = 0;
  return p.cast();
}

String _fromUtf8(Pointer<Char> p) {
  final bytes = p.cast<Uint8>();
  var length = 0;
  while (bytes[length] != 0) {
    length++;
  }
  return utf8.decode(bytes.asTypedList(length), allowMalformed: true);
}
