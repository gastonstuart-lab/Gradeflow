import 'dart:convert';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:http/http.dart' as http;
import '../models/grading_period.dart';
import '../models/grading_rollover_request.dart';
import '../services/historical_grade_export_adapter.dart';
import 'grading_period_repository.dart';
import 'grading_period_storage.dart';

/// Durable grading-period repository supporting both the loopback emulator
/// coordinator and authenticated Cloud Functions (`allow write: if false`).
class FirestoreGradingPeriodRepository
    implements GradingPeriodRepository, TrustedGradingRolloverRepository {
  final FirebaseFirestore _db;
  final FirebaseAuth _auth;
  final Uri _coordinator;
  final FirebaseFunctions? _functions;
  final bool isCloud;
  @override
  final String ownerId;

  FirestoreGradingPeriodRepository._(
    this._db,
    this._auth,
    this.ownerId,
    this._coordinator, {
    FirebaseFunctions? functions,
    this.isCloud = false,
  }) : _functions = functions;

  factory FirestoreGradingPeriodRepository.emulator({
    required FirebaseFirestore firestore,
    required FirebaseAuth auth,
    String host = '127.0.0.1',
    int port = 8085,
    Uri? coordinator,
  }) {
    coordinator ??= Uri.parse('http://127.0.0.1:8787/rollover');
    if (!firestore.app.options.projectId.startsWith('demo-') ||
        firestore.app.name != auth.app.name ||
        !['127.0.0.1', 'localhost', '::1'].contains(host) ||
        port < 1 ||
        port > 65535 ||
        auth.currentUser == null ||
        coordinator.scheme != 'http' ||
        !['127.0.0.1', 'localhost', '::1'].contains(coordinator.host) ||
        coordinator.path != '/rollover' ||
        coordinator.hasQuery ||
        coordinator.userInfo.isNotEmpty) {
      throw ArgumentError('A signed-in loopback demo emulator is required');
    }
    if (firestore.settings.host != '$host:$port') {
      firestore.settings = const Settings(persistenceEnabled: false);
      firestore.useFirestoreEmulator(host, port);
    }
    return FirestoreGradingPeriodRepository._(
        firestore, auth, auth.currentUser!.uid, coordinator);
  }

  /// Cloud-backed repository backed by authenticated Cloud Functions so
  /// `gradingPeriodBooks/**` stays `allow write: if false` in Firestore rules.
  factory FirestoreGradingPeriodRepository.cloud({
    required FirebaseFirestore firestore,
    required FirebaseAuth auth,
    FirebaseFunctions? functions,
  }) {
    if (firestore.app.name != auth.app.name || auth.currentUser == null) {
      throw ArgumentError('A signed-in Firebase account is required');
    }
    return FirestoreGradingPeriodRepository._(
      firestore,
      auth,
      auth.currentUser!.uid,
      Uri.parse('https://invalid.local/rollover-disabled'),
      functions: functions ?? FirebaseFunctions.instanceFor(region: 'us-central1'),
      isCloud: true,
    );
  }

  FirebaseFunctions get _callableClient =>
      _functions ?? FirebaseFunctions.instanceFor(region: 'us-central1');

  /// Bootstraps revision 0 (adopting existing class records or seeding 20
  /// defaults) via trusted server transaction without touching legacy docs.
  Future<GradingPeriodBook> ensurePeriod(
    String classId, {
    String? label,
  }) async {
    _check();
    _id(classId);
    if (!isCloud) {
      final existing = await load(classId);
      if (existing != null) return existing;
      throw StateError('Grading period bootstrap requires cloud mode');
    }
    final callable = _callableClient.httpsCallable(
      'ensureClassroomParticipationPeriod',
      options: HttpsCallableOptions(timeout: const Duration(seconds: 35)),
    );
    final result = await callable.call<dynamic>({
      'classId': classId,
      if (label != null && label.trim().isNotEmpty) 'label': label.trim(),
      'at': DateTime.now().toUtc().toIso8601String(),
    });
    _check();
    final body = Map<String, dynamic>.from(result.data as Map);
    final book = GradingPeriodBook.fromJson(
      Map<String, dynamic>.from(body['book'] as Map),
    );
    if (book.ownerId != ownerId || book.classId != classId) {
      throw StateError('Response scope mismatch');
    }
    return book;
  }

  @override
  Future<GradingPeriodBook> rolloverTrusted(
      GradingRolloverRequest request) async {
    _check();
    if (request.ownerId != ownerId) throw StateError('Account mismatch');
    if (isCloud) {
      final callable = _callableClient.httpsCallable(
        'rolloverGradingPeriod',
        options: HttpsCallableOptions(timeout: const Duration(seconds: 35)),
      );
      final result = await callable.call<dynamic>(request.toJson());
      _check();
      final body = Map<String, dynamic>.from(result.data as Map);
      final book = GradingPeriodBook.fromJson(
        Map<String, dynamic>.from(body['book'] as Map),
      );
      if (book.ownerId != ownerId || book.classId != request.classId) {
        throw StateError('Response scope mismatch');
      }
      return book;
    }
    final token = await _auth.currentUser!.getIdToken();
    final response = await http
        .post(_coordinator,
            headers: {
              'Authorization': 'Bearer $token',
              'Content-Type': 'application/json',
            },
            body: jsonEncode(request.toJson()))
        .timeout(const Duration(seconds: 35));
    _check();
    if (response.statusCode != 200) {
      throw StateError(
          'Trusted rollover rejected (${response.statusCode}); retain intent and retry if outcome is unknown');
    }
    final json = jsonDecode(response.body) as Map<String, dynamic>;
    final book = GradingPeriodBook.fromJson(
        Map<String, dynamic>.from(json['book'] as Map));
    if (book.ownerId != ownerId || book.classId != request.classId)
      throw StateError('Response scope mismatch');
    return book;
  }

  void _check() {
    if (_auth.currentUser?.uid != ownerId) throw StateError('Account changed');
  }

  DocumentReference<Map<String, dynamic>> _book(String classId) {
    _id(classId);
    return _db.doc('gradingPeriodBooks/$ownerId/classes/$classId');
  }

  @override
  Future<GradingPeriodBook?> load(String classId) async {
    _check();
    final ref = _book(classId);
    return _db.runTransaction((transaction) async {
      _check();
      return _read(transaction, ref);
    });
  }

  Future<GradingPeriodBook?> _read(
      Transaction tx, DocumentReference<Map<String, dynamic>> ref) async {
    final control = (await tx.get(ref)).data();
    if (control == null) return null;
    if (control['ownerId'] != ownerId ||
        control['classId'] != ref.id ||
        control['schemaVersion'] != 1) {
      throw StateError('Invalid stored grading scope/schema');
    }
    final ids = List<String>.from(control['periodIds'] as List);
    if (ids.length > 50)
      throw StateError('Period count exceeds bounded adapter');
    final periods = <GradingPeriod>[];
    for (final id in ids) {
      _id(id);
      final data = (await tx.get(ref.collection('periods').doc(id))).data();
      if (data == null ||
          data['ownerId'] != ownerId ||
          data['classId'] != ref.id ||
          data['periodId'] != id) {
        throw StateError('Missing or mis-scoped period');
      }
      periods.add(GradingPeriod.fromJson({
        ...data,
        'dataset': jsonDecode(data['datasetJson'] as String),
        'results': data['resultsJson'] == null
            ? null
            : jsonDecode(data['resultsJson'] as String),
      }));
    }
    return GradingPeriodBook(
        ownerId: ownerId,
        classId: ref.id,
        revision: control['revision'] as int,
        activePeriodId: control['activePeriodId'] as String,
        periods: periods);
  }

  @override
  Future<void> compareAndSet(GradingPeriodBook next,
      {required int? expectedRevision}) async {
    _check();
    if (next.ownerId != ownerId ||
        next.periods.length > 50 ||
        utf8.encode(jsonEncode(next.toJson())).length > 6000000) {
      throw ArgumentError('Invalid account or bounded storage size');
    }
    if (isCloud) {
      if (expectedRevision == null) {
        await ensurePeriod(next.classId, label: next.active.label);
        return;
      }
      final callable = _callableClient.httpsCallable(
        'updateActiveGradingPeriod',
        options: HttpsCallableOptions(timeout: const Duration(seconds: 35)),
      );
      await callable.call<dynamic>({
        'classId': next.classId,
        'periodId': next.activePeriodId,
        'expectedRevision': expectedRevision,
        'datasetJson': jsonEncode(next.active.dataset.toJson()),
      });
      _check();
      return;
    }
    final ref = _book(next.classId);
    final encoded = {for (final p in next.periods) p.periodId: _encode(p)};
    final rejection = await _db.runTransaction<StateError?>((tx) async {
      GradingPeriodBook? old;
      final receipt = ref.collection('operations').doc('${next.revision}');
      try {
        _check();
        old = await _read(tx, ref);
        if (old != null && old.activePeriodId != next.activePeriodId) {
          return StateError('Rollover requires the trusted coordinator');
        }
        validateGradingPeriodTransition(ownerId, old, next, expectedRevision);
        if ((await tx.get(receipt)).exists) {
          return StateError('Operation already committed');
        }
        // All fallible domain validation precedes writes. Return rejections
        // across the web SDK bridge, which otherwise boxes Dart exceptions.
        for (final p in next.periods) {
          if (p.isSealed) HistoricalGradeExportAdapter().calculate(p);
        }
      } on StateError catch (error) {
        return error;
      }
      // No writes occur until the entire source and receipt have been read.
      tx.set(ref, {
        'schemaVersion': 1,
        'ownerId': ownerId,
        'classId': next.classId,
        'revision': next.revision,
        'activePeriodId': next.activePeriodId,
        'periodIds': next.periods.map((p) => p.periodId).toList(),
      });
      for (final p in next.periods) {
        final previous =
            old?.periods.where((v) => v.periodId == p.periodId).firstOrNull;
        if (previous == null ||
            jsonEncode(previous.toJson()) != jsonEncode(p.toJson())) {
          tx.set(
              ref.collection('periods').doc(p.periodId), encoded[p.periodId]!);
        }
      }
      tx.set(receipt, {
        'ownerId': ownerId,
        'classId': next.classId,
        'revision': next.revision,
        'fromPeriodId': old?.activePeriodId,
        'toPeriodId': next.activePeriodId,
      });
      return null;
    });
    if (rejection != null) throw rejection;
  }

  Map<String, dynamic> _encode(GradingPeriod period) {
    _id(period.periodId);
    return encodeStoredPeriod(period);
  }

  static void _id(String id) {
    if (id.isEmpty ||
        id.contains('/') ||
        id == '.' ||
        id == '..' ||
        utf8.encode(id).length > 1000) {
      throw ArgumentError('Invalid document identity');
    }
  }
}
