import 'package:shared_preferences/shared_preferences.dart';
import 'package:gradeflow/os/activities/activity_library.dart';

/// Explicitly device-local and account-scoped. Never stores a student roster.
class LocalActivityLibraryStore implements ActivityLibraryStore {
  LocalActivityLibraryStore(String owner) : _key='activities.library.v1.${Uri.encodeComponent(owner)}';
  final String _key;
  @override Future<String?> read() async =>
    (await SharedPreferences.getInstance()).getString(_key);
  @override Future<void> write(String data) async {
    final ok=await (await SharedPreferences.getInstance()).setString(_key,data);
    if(!ok) throw StateError('Could not save this activity on this device.');
  }
}
