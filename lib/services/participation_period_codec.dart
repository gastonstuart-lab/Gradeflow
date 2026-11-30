import 'dart:convert';
import '../models/grade_item.dart';
import '../models/grading_category.dart';
import '../models/student_score.dart';
import 'participation_grade_projection.dart';
import 'participation_ledger_repository.dart';
import 'participation_period_transaction.dart';

/// Private history and its grade receipts travel inside the period dataset.
/// No incident reasons or notes are included in academic Excel projections.
class ParticipationPeriodCodec {
  static String encode(ParticipationPeriodSnapshot value) => jsonEncode({
        'version': 1,
        'owner': value.ownerId,
        'class': value.classId,
        'period': value.periodId,
        'revision': value.revision,
        'category': value.category.categoryId,
        'reserved': value.reservedIds,
        'lessons': value.lessons.map(ParticipationLedgerCodec.encode).toList(),
        'bindings': [
          for (final binding in value.bindings)
            {
              'lesson': ParticipationLedgerCodec.keyFor(binding.scope),
              'assessment': binding.assessmentId,
              'revision': binding.ledgerRevision,
              'scores': binding.lastScores,
            }
        ],
      });

  static ParticipationPeriodSnapshot decode(String raw,
      {required List<GradingCategory> categories,
      required List<GradeItem> assessments,
      required List<StudentScore> scores,
      int? revision,
      bool sealed = false}) {
    final json = jsonDecode(raw) as Map<String, dynamic>;
    if (json['version'] != 1 || json.length != 9) {
      throw const FormatException('Unsupported period participation data');
    }
    final category = categories
        .singleWhere((c) => c.categoryId == json['category'] && c.isActive);
    final lessons = (json['lessons'] as List)
        .map((s) => ParticipationLedgerCodec.decode(s as String))
        .toList();
    final byKey = {
      for (final lesson in lessons)
        ParticipationLedgerCodec.keyFor(lesson.scope): lesson
    };
    final bindings = (json['bindings'] as List).map((rawBinding) {
      final b = Map<String, dynamic>.from(rawBinding as Map);
      final lesson = byKey[b['lesson']];
      if (lesson == null || b.length != 4) {
        throw const FormatException('Unknown participation lesson binding');
      }
      return ParticipationAssessmentBinding(
          scope: lesson.scope,
          assessmentId: b['assessment'] as String,
          ledgerRevision: b['revision'] as int,
          lastScores: Map<String, int>.from(b['scores'] as Map));
    }).toList();
    final value = ParticipationPeriodSnapshot(
        ownerId: json['owner'] as String,
        classId: json['class'] as String,
        periodId: json['period'] as String,
        revision: revision ?? json['revision'] as int,
        sealed: sealed,
        category: category,
        assessments: assessments,
        scores: scores,
        reservedIds: (json['reserved'] as List).cast<String>(),
        lessons: lessons,
        bindings: bindings);
    if (value.reservedIds.toSet().length != value.reservedIds.length ||
        bindings.length != lessons.length ||
        bindings.map((b) => b.assessmentId).toSet().length != bindings.length) {
      throw StateError('Duplicate or incomplete participation receipts');
    }
    for (final binding in bindings) {
      final ledger = lessons.singleWhere((l) => l.scope == binding.scope);
      final item = assessments.singleWhere(
          (a) => a.gradeItemId == binding.assessmentId && a.isActive);
      final marks =
          scores.where((s) => s.gradeItemId == binding.assessmentId).toList();
      if (item.classId != value.classId ||
          item.categoryId != category.categoryId ||
          item.maxScore != 100 ||
          binding.ledgerRevision != ledger.revision ||
          binding.lastScores.length != ledger.studentIds.length ||
          marks.length != ledger.studentIds.length ||
          marks.map((s) => s.studentId).toSet().length != marks.length ||
          ledger.studentIds.any((id) =>
              binding.lastScores[id] != ledger.scoreFor(id) ||
              marks.where((s) => s.studentId == id).singleOrNull?.score !=
                  ledger.scoreFor(id))) {
        throw StateError('Participation grades do not match private history');
      }
    }
    return value;
  }

  /// Generic grade edits and older clients cannot erase or rewrite history.
  static void requireAppendOnly(
      ParticipationPeriodSnapshot before, ParticipationPeriodSnapshot after) {
    if (before.ownerId != after.ownerId ||
        before.classId != after.classId ||
        before.periodId != after.periodId ||
        before.category.categoryId != after.category.categoryId ||
        jsonEncode(before.reservedIds) != jsonEncode(after.reservedIds)) {
      throw StateError('Participation identity changed');
    }
    for (final prior in before.lessons) {
      final next =
          after.lessons.where((l) => l.scope == prior.scope).singleOrNull;
      if (next == null ||
          next.studentIds.length != prior.studentIds.length ||
          !next.studentIds.containsAll(prior.studentIds) ||
          next.events.length < prior.events.length ||
          List.generate(prior.events.length, (i) => i)
              .any((i) => !prior.events[i].sameIntent(next.events[i]))) {
        throw StateError('Private participation history is append only');
      }
      final oldBinding =
          before.bindings.singleWhere((b) => b.scope == prior.scope);
      final newBinding =
          after.bindings.singleWhere((b) => b.scope == prior.scope);
      if (oldBinding.assessmentId != newBinding.assessmentId) {
        throw StateError('Existing lesson assessment cannot change');
      }
    }
  }
}
