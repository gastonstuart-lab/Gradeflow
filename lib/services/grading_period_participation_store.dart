import 'dart:convert';
import '../models/grading_period.dart';
import '../repositories/grading_period_repository.dart';
import 'participation_period_codec.dart';
import 'participation_period_transaction.dart';

/// Uses the grading repository's existing atomic revision boundary. Ledger,
/// receipts, assessments and marks therefore survive/reject together.
/// Production registration remains disabled; use the isolated emulator adapter.
class GradingPeriodParticipationStore implements ParticipationPeriodStore {
  GradingPeriodParticipationStore(this.repository,
      {required this.classId,
      required this.periodId,
      required this.categoryId,
      required List<String> reservedDefaultIds})
      : reservedDefaultIds = List.unmodifiable(reservedDefaultIds);
  final GradingPeriodRepository repository;
  final String classId, periodId, categoryId;
  final List<String> reservedDefaultIds;

  Future<GradingPeriodBook> _book() async {
    final book = await repository.load(classId);
    if (book == null ||
        book.ownerId != repository.ownerId ||
        book.classId != classId) {
      throw StateError('Participation gradebook is unavailable');
    }
    return book;
  }

  ParticipationPeriodSnapshot _view(GradingPeriodBook book) {
    final period = book.periods.singleWhere((p) => p.periodId == periodId);
    if (period.policyVersion != GradingPeriod.nativeCalculationVersion) {
      throw StateError(
          'Participation requires an explicitly native grading period');
    }
    final d = period.dataset;
    final raw = d.participationJson;
    final view = raw == null
        ? ParticipationPeriodSnapshot(
            ownerId: book.ownerId,
            classId: classId,
            periodId: periodId,
            revision: book.revision,
            sealed: period.isSealed,
            category: d.categories
                .singleWhere((c) => c.categoryId == categoryId && c.isActive),
            assessments: d.assessments,
            scores: d.scores,
            reservedIds: reservedDefaultIds)
        : ParticipationPeriodCodec.decode(raw,
            categories: d.categories,
            assessments: d.assessments,
            scores: d.scores,
            revision: book.revision,
            sealed: period.isSealed);
    if (view.periodId != periodId ||
        view.category.categoryId != categoryId ||
        view.reservedIds.length != reservedDefaultIds.length ||
        List.generate(reservedDefaultIds.length, (i) => i)
            .any((i) => view.reservedIds[i] != reservedDefaultIds[i])) {
      throw StateError('Explicit participation mapping changed');
    }
    return view;
  }

  @override
  Future<ParticipationPeriodSnapshot> load() async => _view(await _book());

  @override
  Future<bool> compareAndSet(ParticipationPeriodSnapshot next,
      {required int expectedRevision}) async {
    final book = await _book();
    if (book.revision != expectedRevision || book.activePeriodId != periodId)
      return false;
    final previous = _view(book);
    if (previous.sealed || next.sealed || next.revision != expectedRevision + 1)
      return false;
    ParticipationPeriodCodec.requireAppendOnly(previous, next);
    final boundIds = next.bindings.map((b) => b.assessmentId).toSet();
    final oldItems = {for (final a in previous.assessments) a.gradeItemId: a};
    if (previous.assessments.any((old) => !next.assessments.any((a) =>
            a.gradeItemId == old.gradeItemId &&
            jsonEncode(a.toJson()) == jsonEncode(old.toJson()))) ||
        next.assessments.any((a) =>
            !oldItems.containsKey(a.gradeItemId) &&
            !boundIds.contains(a.gradeItemId))) {
      throw StateError('Participation cannot replace unrelated assessments');
    }
    String unrelated(ParticipationPeriodSnapshot value) {
      final rows = value.scores
          .where((s) => !boundIds.contains(s.gradeItemId))
          .map((s) => jsonEncode(s.toJson()))
          .toList()
        ..sort();
      return jsonEncode(rows);
    }

    if (unrelated(previous) != unrelated(next)) {
      throw StateError('Participation cannot replace unrelated grades');
    }
    final roster = book.active.dataset.students.map((s) => s.studentId).toSet();
    for (final lesson in next.lessons
        .where((l) => !previous.lessons.any((old) => old.scope == l.scope))) {
      if (lesson.studentIds.length != roster.length ||
          !lesson.studentIds.containsAll(roster)) {
        throw StateError(
            'Opening participation requires the exact class roster');
      }
    }
    final json = book.active.dataset.toJson()
      ..['schemaVersion'] = 2
      ..['participationJson'] = ParticipationPeriodCodec.encode(next)
      ..['assessments'] = next.assessments.map((a) => a.toJson()).toList()
      ..['scores'] = next.scores.map((s) => s.toJson()).toList();
    final updated = GradingPeriod(
        periodId: periodId,
        label: book.active.label,
        createdAt: book.active.createdAt,
        policyVersion: book.active.policyVersion,
        dataset: GradebookDataset.fromJson(json));
    final value = GradingPeriodBook(
        ownerId: book.ownerId,
        classId: classId,
        revision: next.revision,
        activePeriodId: periodId,
        periods: [
          for (final p in book.periods) p.periodId == periodId ? updated : p
        ]);
    try {
      await repository.compareAndSet(value, expectedRevision: expectedRevision);
      return true;
    } catch (_) {
      // Lost acknowledgements remain uncertain. The transaction's stable event
      // ID can be replayed after load; never replace it with a fresh operation.
      rethrow;
    }
  }
}
