import 'package:client/models/folder.dart';
import 'package:client/services/factories/id_factory.dart';

class FolderFactory {
  static Folder create({String name = '', String? folderId}) {
    final now = DateTime.now();
    final folderId = IdFactory.generate();

    return Folder(id: folderId, name: name, createdAt: now, updatedAt: now);
  }
}
