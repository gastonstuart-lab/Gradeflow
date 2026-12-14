import 'package:gradeflow/models/class_note_item.dart';
import 'package:gradeflow/services/user_cloud_list_sync.dart';

class ClassNoteService {
  ClassNoteService({
    UserCloudListSync cloudSync = const UserCloudListSync(),
  }) : _cloudSync = cloudSync;

  final UserCloudListSync _cloudSync;

  static String _key(String classId, String userId) =>
      'class_notes_v1:$userId:$classId';

  Future<List<ClassNoteItem>> load({
    required String classId,
    required String userId,
  }) async {
    final rawItems = await _cloudSync.load(
      userId: userId,
      localKey: _key(classId, userId),
      collection: 'classNotes',
      docId: classId,
    );
    return rawItems.map(ClassNoteItem.fromJson).toList();
  }

  Future<void> save({
    required String classId,
    required String userId,
    required List<ClassNoteItem> items,
  }) async {
    final data = items.map((item) => item.toJson()).toList();
    await _cloudSync.save(
      userId: userId,
      localKey: _key(classId, userId),
      collection: 'classNotes',
      docId: classId,
      items: data,
    );
  }

  Future<void> clear({
    required String classId,
    required String userId,
  }) async {
    await _cloudSync.clear(
      userId: userId,
      localKey: _key(classId, userId),
      collection: 'classNotes',
      docId: classId,
    );
  }
}
