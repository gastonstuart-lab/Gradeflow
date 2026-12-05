import 'package:flutter/foundation.dart';
import 'package:gradeflow/models/personal_link_library.dart';
import 'package:gradeflow/repositories/personal_link_store.dart';

class PersonalLinkController extends ChangeNotifier {
  PersonalLinkController(this.owner, this.store, {required this.isCurrent});
  final String owner;
  final PersonalLinkStore store;
  final bool Function() isCurrent;
  PersonalLinkLibrary book = PersonalLinkLibrary.initial();
  PersonalLinkLibrary? _undo;
  bool loading = true, busy = false, disposed = false;
  String? error;
  bool get canEdit =>
      !loading && !busy && error == null && !disposed && isCurrent();
  Future<void> load() async {
    if (busy || disposed || !isCurrent()) return;
    loading = true;
    error = null;
    notifyListeners();
    try {
      final loaded = await store.load(owner);
      if (!disposed && isCurrent()) {
        book = loaded;
        _undo = null;
      }
    } catch (_) {
      if (!disposed)
        error = 'Could not load your links. Check your connection and retry.';
    } finally {
      if (!disposed) {
        loading = false;
        notifyListeners();
      }
    }
  }

  Future<bool> change(void Function(PersonalLinkLibrary) edit) async {
    if (!canEdit) return false;
    final next = book.copy();
    try {
      edit(next);
      next.validate(owner);
    } catch (e) {
      error = e is FormatException ? e.message : 'Could not update links.';
      notifyListeners();
      return false;
    }
    return _save(next);
  }

  Future<bool> _save(PersonalLinkLibrary next) async {
    busy = true;
    error = null;
    notifyListeners();
    try {
      if (!isCurrent()) throw StateError('Account changed');
      final saved = await store.save(owner, next);
      if (disposed || !isCurrent()) return false;
      _undo = book.copy();
      book = saved;
      return true;
    } catch (e) {
      if (!disposed)
        error = e is LinkLibraryConflict
            ? e.toString()
            : 'Links were not saved. Your previous library is intact. Reload and try again.';
      return false;
    } finally {
      if (!disposed) {
        busy = false;
        notifyListeners();
      }
    }
  }

  bool get canUndo => _undo != null && canEdit;
  Future<bool> undo() async {
    if (!canUndo) return false;
    return _save(_undo!.copy(revision: book.revision));
  }

  Future<bool> pin(PersonalLink link) => change((b) {
        final i = b.links.indexWhere((x) => x.id == link.id);
        b.links[i] = b.links[i].copy(pinned: !b.links[i].pinned);
      });
  Future<bool> move(String id, int destination) => change((b) {
        final i = b.links.indexWhere((x) => x.id == id);
        if (i < 0 || destination < 0 || destination >= b.links.length) return;
        final item = b.links.removeAt(i);
        b.links.insert(destination, item);
      });
  Future<bool> remove(PersonalLink link) => change((b) {
        if (link.builtIn)
          throw const FormatException(
              'Built-in tools can be unpinned, not deleted.');
        b.links.removeWhere((x) => x.id == link.id);
      });
  @override
  void dispose() {
    disposed = true;
    super.dispose();
  }
}
