import 'package:Cephal/models/block_property.dart';
import 'package:Cephal/services/factories/id_factory.dart';

class BlockPropertyFactory {
  static BlockProperty create({
    required String blockId,
    required String key,
    required String value,
  }) {
    final now = DateTime.now();

    return BlockProperty(
      id: IdFactory.generate(),
      blockId: blockId,
      key: key,
      value: value,
      createdAt: now,
      updatedAt: now,
    );
  }
}
