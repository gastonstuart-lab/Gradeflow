import 'dart:async';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:excel/excel.dart';
import 'package:flutter/foundation.dart';
import 'package:gradeflow/models/school_calendar_models.dart';
import 'package:gradeflow/models/school_notice_models.dart';
import 'package:gradeflow/repositories/attendance_followup_repository.dart';
import 'package:gradeflow/services/auth_service.dart';
import 'package:gradeflow/services/firebase_service.dart';
import 'package:gradeflow/services/school_calendar_grid_parser.dart';

abstract class SchoolCalendarRepository {
  Future<NoticeAccessGrant?> loadAccessGrant(String uid);

  Stream<PublishedSchoolCalendar?> watchPublishedCalendar(String schoolKey);

  Future<void> publishCalendar(PublishedSchoolCalendar calendar);
}

class FirestoreSchoolCalendarRepository implements SchoolCalendarRepository {
  FirestoreSchoolCalendarRepository({FirebaseFirestore? firestore})
      : _firestore = firestore;

  final FirebaseFirestore? _firestore;
  FirebaseFirestore get _db => _firestore ?? FirebaseFirestore.instance;

  DocumentReference<Map<String, dynamic>> _docRef(String schoolKey) => _db
      .collection('schools')
      .doc(schoolKey)
      .collection('publishedCalendar')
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
  Stream<PublishedSchoolCalendar?> watchPublishedCalendar(String schoolKey) {
    return _docRef(schoolKey).snapshots().map((snap) {
      if (!snap.exists) return null;
      return PublishedSchoolCalendar.tryFromData(schoolKey, snap.data());
    });
  }

  @override
  Future<void> publishCalendar(PublishedSchoolCalendar calendar) async {
    await _docRef(calendar.schoolKey).set(calendar.toMap());
  }
}

class InMemorySchoolCalendarRepository implements SchoolCalendarRepository {
  InMemorySchoolCalendarRepository({Map<String, NoticeAccessGrant>? grants})
      : _grants = Map<String, NoticeAccessGrant>.from(grants ?? const {});

  final Map<String, NoticeAccessGrant> _grants;
  final Map<String, PublishedSchoolCalendar> _bySchool = {};
  final StreamController<void> _changes = StreamController<void>.broadcast();

  @override
  Future<NoticeAccessGrant?> loadAccessGrant(String uid) async => _grants[uid];

  @override
  Stream<PublishedSchoolCalendar?> watchPublishedCalendar(
    String schoolKey,
  ) async* {
    yield _bySchool[schoolKey];
    await for (final _ in _changes.stream) {
      yield _bySchool[schoolKey];
    }
  }

  @override
  Future<void> publishCalendar(PublishedSchoolCalendar calendar) async {
    _bySchool[calendar.schoolKey] = calendar;
    if (!_changes.isClosed) _changes.add(null);
  }

  void dispose() {
    unawaited(_changes.close());
  }
}

/// Real-time school-wide published semester calendar service.
///
/// Reuses [SchoolCalendarGridParser] so Administration can publish the
/// school's semester `.xlsx` calendar from Google Drive or local file once,
/// immediately lighting up the shared School calendar layer for all staff.
class SchoolCalendarService extends ChangeNotifier {
  SchoolCalendarService({
    SchoolCalendarRepository? repository,
    bool? useCloudBackend,
  })  : _repository = repository ?? FirestoreSchoolCalendarRepository(),
        _useCloudBackendOverride = useCloudBackend;

  final SchoolCalendarRepository _repository;
  final bool? _useCloudBackendOverride;

  String? _boundUid;
  int _generation = 0;
  bool _loading = false;
  String? _error;
  NoticeAccessGrant? _grant;
  PublishedSchoolCalendar? _published;
  StreamSubscription<PublishedSchoolCalendar?>? _sub;

  bool get _cloudEnabled =>
      _useCloudBackendOverride ?? FirebaseService.isAvailable;

  bool get isLoading => _loading;
  String? get error => _error;
  NoticeAccessGrant? get grant => _grant;
  bool get hasAccess => _grant != null;
  bool get canPublish => _grant != null && grantHasOfficeAccess(_grant!);
  PublishedSchoolCalendar? get published => _published;
  bool get hasPublishedCalendar =>
      _published != null && _published!.events.isNotEmpty;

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
      _sub = _repository.watchPublishedCalendar(grant.schoolKey).listen(
        (cal) {
          if (gen != _generation) return;
          _published = cal;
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

  Future<PublishedSchoolCalendar?> parseAndPublishXlsx({
    required Uint8List bytes,
    required String fileName,
    String? sourceDriveFileId,
    String? sourceDriveMimeType,
  }) async {
    final g = _grant;
    if (g == null || !canPublish) return null;
    _error = null;
    try {
      final excel = Excel.decodeBytes(bytes);
      final parsedEvents = <PublishedSchoolEvent>[];
      for (final sheet in excel.tables.values) {
        if (sheet.rows.isEmpty) continue;
        final rows = <List<String>>[
          for (final row in sheet.rows)
            [for (final cell in row) cell?.value?.toString().trim() ?? ''],
        ];
        if (!SchoolCalendarGridParser.matches(rows)) continue;
        final gridEvents = SchoolCalendarGridParser.parse(
          rows,
          filename: fileName,
        );
        for (final ev in gridEvents) {
          parsedEvents.add(
            PublishedSchoolEvent(
              title: ev.title,
              startIso: formatCalIso(ev.start),
              endIso: formatCalIso(ev.end),
              layer: 'school',
            ),
          );
        }
      }
      if (parsedEvents.isEmpty) {
        _error =
            'No calendar events found in "$fileName". Expected Month / Week / Sun–Sat / Date: Event columns.';
        notifyListeners();
        return null;
      }
      final cal = PublishedSchoolCalendar(
        schoolKey: g.schoolKey,
        sourceFileName: fileName,
        publishedByName: g.displayName,
        publishedAt: DateTime.now(),
        events: parsedEvents,
        sourceDriveFileId: sourceDriveFileId,
        sourceDriveMimeType: sourceDriveMimeType,
      );
      await _repository.publishCalendar(cal);
      _published = cal;
      notifyListeners();
      return cal;
    } catch (err) {
      _error = err.toString();
      notifyListeners();
      return null;
    }
  }

  @override
  void dispose() {
    _resetState();
    super.dispose();
  }
}
