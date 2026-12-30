import 'dart:async';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';
import 'package:gradeflow/models/school_notice_models.dart';
import 'package:gradeflow/models/school_timetable_models.dart';
import 'package:gradeflow/repositories/attendance_followup_repository.dart';
import 'package:gradeflow/services/auth_service.dart';
import 'package:gradeflow/services/firebase_service.dart';
import 'package:gradeflow/services/school_timetable_parser.dart';

abstract class SchoolTimetableRepository {
  Future<NoticeAccessGrant?> loadAccessGrant(String uid);

  Stream<PublishedSchoolTimetable?> watchPublishedTimetable(String schoolKey);

  Future<void> publishTimetable(PublishedSchoolTimetable timetable);
}

class FirestoreSchoolTimetableRepository implements SchoolTimetableRepository {
  FirestoreSchoolTimetableRepository({FirebaseFirestore? firestore})
      : _firestore = firestore;

  final FirebaseFirestore? _firestore;
  FirebaseFirestore get _db => _firestore ?? FirebaseFirestore.instance;

  DocumentReference<Map<String, dynamic>> _docRef(String schoolKey) => _db
      .collection('schools')
      .doc(schoolKey)
      .collection('publishedTimetable')
      .doc('current');

  @override
  Future<NoticeAccessGrant?> loadAccessGrant(String uid) async {
    try {
      final doc = await _db.collection('communicationAccess').doc(uid).get();
      if (!doc.exists) return null;
      return NoticeAccessGrant.tryFromData(uid, doc.data());
    } on FirebaseException catch (e) {
      if (e.code == 'permission-denied') return null;
      rethrow;
    }
  }

  @override
  Stream<PublishedSchoolTimetable?> watchPublishedTimetable(String schoolKey) {
    return _docRef(schoolKey).snapshots().map((snap) {
      if (!snap.exists) return null;
      return PublishedSchoolTimetable.tryFromData(schoolKey, snap.data());
    });
  }

  @override
  Future<void> publishTimetable(PublishedSchoolTimetable timetable) async {
    await _docRef(timetable.schoolKey).set(timetable.toMap());
  }
}

class InMemorySchoolTimetableRepository implements SchoolTimetableRepository {
  InMemorySchoolTimetableRepository({Map<String, NoticeAccessGrant>? grants})
      : _grants = Map<String, NoticeAccessGrant>.from(grants ?? const {});

  final Map<String, NoticeAccessGrant> _grants;
  final Map<String, PublishedSchoolTimetable> _bySchool = {};
  final StreamController<void> _changes = StreamController<void>.broadcast();

  @override
  Future<NoticeAccessGrant?> loadAccessGrant(String uid) async => _grants[uid];

  @override
  Stream<PublishedSchoolTimetable?> watchPublishedTimetable(
    String schoolKey,
  ) async* {
    yield _bySchool[schoolKey];
    await for (final _ in _changes.stream) {
      yield _bySchool[schoolKey];
    }
  }

  @override
  Future<void> publishTimetable(PublishedSchoolTimetable timetable) async {
    _bySchool[timetable.schoolKey] = timetable;
    if (!_changes.isClosed) _changes.add(null);
  }

  void dispose() {
    unawaited(_changes.close());
  }
}

/// Real-time school-wide published timetable service.
///
/// Administration / Head Teachers publish the master `.xlsx` timetable (from
/// Google Drive or local file), and every teacher & Office user receives live
/// free-period availability and the Academic Affairs timetable grid immediately.
class SchoolTimetableService extends ChangeNotifier {
  SchoolTimetableService({
    SchoolTimetableRepository? repository,
    bool? useCloudBackend,
  })  : _repository = repository ?? FirestoreSchoolTimetableRepository(),
        _useCloudBackendOverride = useCloudBackend;

  final SchoolTimetableRepository _repository;
  final bool? _useCloudBackendOverride;

  String? _boundUid;
  int _generation = 0;
  bool _loading = false;
  String? _error;
  NoticeAccessGrant? _grant;
  PublishedSchoolTimetable? _published;
  StreamSubscription<PublishedSchoolTimetable?>? _sub;

  bool get _cloudEnabled =>
      _useCloudBackendOverride ?? FirebaseService.isAvailable;

  bool get isLoading => _loading;
  String? get error => _error;
  NoticeAccessGrant? get grant => _grant;
  bool get hasAccess => _grant != null;
  bool get canPublish => _grant != null && grantHasOfficeAccess(_grant!);
  PublishedSchoolTimetable? get published => _published;
  bool get hasPublishedTimetable =>
      _published != null && _published!.lessons.isNotEmpty;

  void syncAuth(AuthService auth) {
    final uid = auth.isAuthenticated ? auth.currentUser?.userId : null;
    if (uid == _boundUid) return;
    _boundUid = uid;
    _generation++;
    _resetState();
    if (uid == null || !_cloudEnabled) {
      notifyListeners();
      return;
    }
    unawaited(_bindUser(uid, _generation));
  }

  Future<void> bindForUid(String? uid) async {
    _boundUid = uid;
    _generation++;
    _resetState();
    if (uid == null || !_cloudEnabled) {
      notifyListeners();
      return;
    }
    await _bindUser(uid, _generation);
  }

  void _resetState() {
    unawaited(_sub?.cancel());
    _sub = null;
    _loading = false;
    _error = null;
    _grant = null;
    _published = null;
  }

  Future<void> _bindUser(String uid, int gen) async {
    _loading = true;
    _error = null;
    notifyListeners();
    try {
      final grant = await _repository.loadAccessGrant(uid);
      if (gen != _generation) return;
      _grant = grant;
      if (grant == null) {
        _loading = false;
        notifyListeners();
        return;
      }
      _sub = _repository.watchPublishedTimetable(grant.schoolKey).listen(
        (tt) {
          if (gen != _generation) return;
          _published = tt;
          _loading = false;
          notifyListeners();
        },
        onError: (Object err) {
          if (gen != _generation) return;
          _error = err.toString();
          _loading = false;
          notifyListeners();
        },
      );
    } catch (err) {
      if (gen != _generation) return;
      _error = err.toString();
      _loading = false;
      notifyListeners();
    }
  }

  /// Parses a multi-sheet `.xlsx` master teacher timetable (forgiving of minor
  /// time typos) and publishes it to the school so all teachers & Office users
  /// update immediately.
  Future<PublishedSchoolTimetable?> parseAndPublishXlsx({
    required Uint8List bytes,
    required String fileName,
    String? sourceDriveFileId,
    String? sourceDriveMimeType,
  }) async {
    final g = _grant;
    if (g == null || !canPublish) return null;
    _error = null;
    try {
      final parsed = SchoolTimetableParser.parseMasterXlsx(bytes);
      if (parsed.lessons.isEmpty) {
        _error =
            'No timetable lessons found in "$fileName". Expected one tab per teacher with Period / Monday–Friday columns.';
        notifyListeners();
        return null;
      }
      final tt = PublishedSchoolTimetable(
        schoolKey: g.schoolKey,
        semesterLabel: parsed.semesterLabel,
        sourceFileName: fileName,
        publishedByName: g.displayName,
        publishedAt: DateTime.now(),
        teachers: parsed.teachers,
        lessons: parsed.lessons,
        warnings: parsed.warnings,
        sourceDriveFileId: sourceDriveFileId,
        sourceDriveMimeType: sourceDriveMimeType,
      );
      await _repository.publishTimetable(tt);
      _published = tt;
      notifyListeners();
      return tt;
    } catch (err) {
      _error = err.toString();
      notifyListeners();
      return null;
    }
  }

  /// Evaluates genuine free-period availability for [staffDisplayName] on
  /// `(dateIso, period)`. Never implies someone is free if the published
  /// timetable does not contain them.
  CoverCandidateAvailability evaluateCandidate({
    required String staffDisplayName,
    required String dateIso,
    required String period,
    String? subjectHint,
    required bool hasCoverConflict,
  }) {
    if (hasCoverConflict) {
      return const CoverCandidateAvailability(
        kind: CoverAvailabilityKind.coverConflict,
        busyLabel: 'Already covering',
      );
    }
    final tt = _published;
    if (tt == null || tt.teachers.isEmpty) {
      return const CoverCandidateAvailability(
        kind: CoverAvailabilityKind.timetableUnlinked,
      );
    }
    final parsedDate = DateTime.tryParse(dateIso);
    final dayIdx = parsedDate != null ? (parsedDate.weekday - 1) : 0;
    if (dayIdx < 0 || dayIdx > 4) {
      return const CoverCandidateAvailability(
        kind: CoverAvailabilityKind.timetableUnlinked,
      );
    }
    final resolved = tt.resolveTeacherName(staffDisplayName);
    if (resolved == null) {
      return const CoverCandidateAvailability(
        kind: CoverAvailabilityKind.timetableUnlinked,
      );
    }
    final load = tt.dailyLoadForTeacher(resolved, dayOfWeek: dayIdx);
    final teaching = tt.lessonForTeacher(
      resolved,
      dayOfWeek: dayIdx,
      period: period,
    );
    if (teaching != null) {
      return CoverCandidateAvailability(
        kind: CoverAvailabilityKind.teaching,
        dailyLoad: load,
        busyLabel: teaching.shortLabel,
      );
    }
    final hint = (subjectHint ?? '').trim().toLowerCase();
    final subjects = tt.subjectsForTeacher(resolved);
    final matchesSubject = hint.isNotEmpty &&
        subjects.any((s) => s.contains(hint) || hint.contains(s.split(' ').first));
    return CoverCandidateAvailability(
      kind: matchesSubject
          ? CoverAvailabilityKind.recommendedFreeSubject
          : CoverAvailabilityKind.free,
      dailyLoad: load,
    );
  }

  @override
  void dispose() {
    _resetState();
    super.dispose();
  }
}
