import '../models/class.dart';
import '../models/student.dart';
import '../models/grade_item.dart';
import '../models/grading_category.dart';
import '../models/grading_period.dart';
import '../models/student_score.dart';
import '../models/final_exam.dart';
import '../models/change_history.dart';
import '../services/grading_period_ui_controller.dart';
import '../services/participation_period_codec.dart';
import '../services/participation_period_transaction.dart';
import 'data_repository.dart';

/// Bridge used solely by the existing gradebook's injected service instances.
/// Unsupported operations fail closed instead of falling back to local/cloud.
class PeriodGradebookAdapter implements DataRepository {
  final GradingPeriodUiController session;
  final Class classRecord;
  final Map<String, List<ChangeHistory>> _historyByPeriod = {};
  PeriodGradebookAdapter(this.session, this.classRecord) {
    if (classRecord.classId != session.classId ||
        classRecord.teacherId != session.repository.ownerId) {
      throw ArgumentError('Wrong class/owner');
    }
  }

  void _scope(String id) {
    if (id != session.classId) throw StateError('Wrong class');
  }

  void _requireEditable() {
    if (session.selected.isSealed) {
      throw StateError('This period is read only');
    }
  }

  bool get isNativePolicy =>
      session.selected.policyVersion == GradingPeriod.nativeCalculationVersion;

  bool get isSealed => session.selected.isSealed;

  ParticipationPeriodSnapshot? get participationSnapshot {
    final period = session.selected;
    final raw = period.dataset.participationJson;
    if (raw == null) return null;
    return ParticipationPeriodCodec.decode(
      raw,
      categories: period.dataset.categories,
      assessments: period.dataset.assessments,
      scores: period.dataset.scores,
      revision: session.book?.revision,
      sealed: period.isSealed,
    );
  }

  Set<String> get boundParticipationAssessmentIds =>
      participationSnapshot?.bindings.map((b) => b.assessmentId).toSet() ??
      const <String>{};

  Set<String> get unopenedReservedParticipationIds {
    final snapshot = participationSnapshot;
    if (snapshot == null) return const <String>{};
    final bound = snapshot.bindings.map((b) => b.assessmentId).toSet();
    return snapshot.reservedIds.toSet().difference(bound);
  }

  List<ChangeHistory> _periodHistory() =>
      _historyByPeriod.putIfAbsent(session.selected.periodId, () => []);

  @override
  Future<List<Class>> loadClasses() async => [
        classRecord.copyWith(
          courseworkWeightPercent: isNativePolicy
              ? (session.selected.dataset.courseworkWeightPercent ?? 40)
              : 40,
        ),
      ];

  @override
  Future<void> saveClasses(List<Class> classes) async {
    _requireEditable();
    if (!isNativePolicy) {
      throw StateError(
          'Coursework/exam weighting is fixed at 40/60 for legacy periods.');
    }
    if (classes.length != 1) {
      throw ArgumentError('Expected a single class record.');
    }
    final updated = classes.single;
    if (updated.classId != session.classId ||
        updated.teacherId != session.repository.ownerId) {
      throw StateError('Wrong class/owner');
    }
    final percent = updated.courseworkWeightPercent;
    if (!percent.isFinite || percent < 0 || percent > 100) {
      throw ArgumentError.value(
          percent, 'courseworkWeightPercent', 'Expected 0–100');
    }
    await session.mutate('courseworkWeightPercent', percent);
  }

  @override
  Future<List<Student>> loadStudents(String id) async {
    _scope(id);
    return session.selected.dataset.students.toList();
  }

  @override
  Future<List<GradingCategory>> loadCategories(String id) async {
    _scope(id);
    return session.selected.dataset.categories.toList();
  }

  @override
  Future<List<GradeItem>> loadGradeItems(String id) async {
    _scope(id);
    return session.selected.dataset.assessments.toList();
  }

  @override
  Future<List<StudentScore>> loadScores(String id, String item) async {
    _scope(id);
    return session.selected.dataset.scores
        .where((s) => s.gradeItemId == item)
        .toList();
  }

  @override
  Future<List<FinalExam>> loadExams(String id) async {
    _scope(id);
    return session.selected.dataset.exams.toList();
  }

  @override
  Future<void> saveExams(String id, List<FinalExam> values) {
    _scope(id);
    _requireEditable();
    return session.mutate('exams', values.map((e) => e.toJson()).toList());
  }

  @override
  Future<void> saveGradeItems(String id, List<GradeItem> values) {
    _scope(id);
    _requireEditable();
    if (values.any((v) => v.classId != id)) {
      throw ArgumentError('Wrong class');
    }
    return session.mutate('assessments', [
      ...session.selected.dataset.assessments
          .where((a) => !values.any((v) => v.gradeItemId == a.gradeItemId))
          .map((a) => a.toJson()),
      ...values.map((v) => v.toJson()),
    ]);
  }

  @override
  Future<void> saveCategories(String id, List<GradingCategory> values) {
    _scope(id);
    _requireEditable();
    if (values.any((v) => v.classId != id)) {
      throw ArgumentError('Wrong class');
    }
    final merged = [
      ...session.selected.dataset.categories
          .where((a) => !values.any((v) => v.categoryId == a.categoryId)),
      ...values,
    ];
    final snapshot = participationSnapshot;
    if (snapshot != null &&
        merged
                .where((c) =>
                    c.categoryId == snapshot.category.categoryId && c.isActive)
                .length !=
            1) {
      throw StateError('Active participation category cannot be deactivated.');
    }
    return session.mutate(
        'categories', merged.map((v) => v.toJson()).toList());
  }

  @override
  Future<void> saveScores(String id, String item, List<StudentScore> values) {
    _scope(id);
    _requireEditable();
    if (boundParticipationAssessmentIds.contains(item)) {
      throw StateError(
          'Recorded participation scores must be edited or undone in Private participation.');
    }
    if (values.any((v) => v.gradeItemId != item)) {
      throw ArgumentError('Wrong assessment');
    }
    return session.mutate('scores', [
      ...session.selected.dataset.scores
          .where((s) => s.gradeItemId != item)
          .map((s) => s.toJson()),
      ...values.map((s) => s.toJson()),
    ]);
  }

  @override
  Future<List<ChangeHistory>> loadScoreHistory(String id,
      {int limit = 100}) async {
    _scope(id);
    return _periodHistory().take(limit).toList();
  }

  @override
  Future<void> addScoreHistory(String id, ChangeHistory entry,
      {int maxEntries = 100}) async {
    _scope(id);
    final history = _periodHistory();
    history.insert(0, entry);
    if (history.length > maxEntries) {
      history.removeRange(maxEntries, history.length);
    }
  }

  @override
  Future<void> deleteScoreHistoryEntry(String id, String changeId) async {
    _scope(id);
    _periodHistory().removeWhere((entry) => entry.changeId == changeId);
  }

  @override
  Future<bool> hasPendingWrites() async => session.busy;
  @override
  Future<void> flushPendingWrites() async {
    if (session.busy) throw StateError('Saving');
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnsupportedError(
      'Not available in the isolated grading-period gradebook');
}
