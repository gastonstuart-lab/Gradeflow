import 'dart:typed_data';

/// Short-lived in-memory handoff for files picked or dropped inside Knowledge Hub
/// so class-specific importers (Students roster / Gradebook exams) can inspect
/// the exact bytes without forcing the teacher to re-pick the file.
class PendingKnowledgeHubFile {
  const PendingKnowledgeHubFile({
    required this.name,
    required this.bytes,
    required this.destination,
  });

  final String name;
  final Uint8List bytes;
  final String destination; // 'roster' | 'exams'
}

class KnowledgeHubHandoff {
  KnowledgeHubHandoff._();

  static PendingKnowledgeHubFile? _pending;

  static void stage(PendingKnowledgeHubFile file) {
    _pending = file;
  }

  static PendingKnowledgeHubFile? takeFor(String destination) {
    final current = _pending;
    if (current == null || current.destination != destination) return null;
    _pending = null;
    return current;
  }

  static PendingKnowledgeHubFile? peek() => _pending;

  static void clear() {
    _pending = null;
  }
}
