// Times the semantic model in Dart, one block at a time on one thread, as
// the app's isolate computes it (FR-7.8). Compile it ahead of time to get the
// speed of a release build:
//
//   dart compile exe tool/benchmark/embed_speed.dart -o /tmp/embed_speed
//   /tmp/embed_speed <model folder> [<model folder>…]
//
// A folder holds granite (`model.safetensors`, `tokenizer.json`) or
// bge-micro (`model.safetensors`, `vocab.txt`).
import 'package:Cephal/semantic/embedder.dart';

const _texts = [
  'Réunion avec l’équipe jeudi à 14 h pour préparer le budget de 2027.',
  'Acheter du pain, des œufs et du lait en rentrant.',
  'Le théorème de Pythagore relie les longueurs des côtés d’un triangle '
      'rectangle : le carré de l’hypoténuse est égal à la somme des carrés '
      'des deux autres côtés. On le démontre de bien des façons, la plus '
      'connue par un découpage de carrés.',
  'Meeting notes: we agreed to ship the sync feature after the beta, once '
      'the background task works on both phones.',
];

Future<void> main(List<String> folders) async {
  for (final folder in folders) {
    final e = await LocalEmbedder.load(folder);
    for (final text in _texts) {
      e.embedOne(text);
    }
    for (final (label, texts) in [
      ('short (a line)', _texts.sublist(0, 2)),
      ('a paragraph', _texts.sublist(2, 3)),
      ('128 tokens', [_texts[2] * 4]),
    ]) {
      const runs = 30;
      final watch = Stopwatch()..start();
      for (var i = 0; i < runs; i++) {
        for (final t in texts) {
          e.embedOne(t);
        }
      }
      final ms = watch.elapsedMicroseconds / 1000 / runs / texts.length;
      print('$folder  $label: ${ms.toStringAsFixed(1)} ms per block');
    }
  }
}
