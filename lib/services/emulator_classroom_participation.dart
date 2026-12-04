import 'dart:convert';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import '../config/planner_v2_emulator_safety.dart';
import '../config/planner_v2_staging_safety.dart';
import '../repositories/firestore_grading_period_repository.dart';
import 'firebase_service.dart';
import 'lesson_participation_ledger.dart';
import 'participation_period_transaction.dart';

/// Shared by the classroom writer and gradebook reader in the loopback beta
/// and (when explicitly opted in) live/staging Cloud Functions.
abstract final class EmulatorClassroomParticipation {
  static const bool cloudEnabledFlag = bool.fromEnvironment(
    'GRADEFLOW_CLOUD_CLASSROOM_PARTICIPATION',
    defaultValue: false,
  );
  static const bool cloudPeriodsFlag = bool.fromEnvironment(
    'GRADEFLOW_CLOUD_GRADING_PERIODS',
    defaultValue: false,
  );

  static bool get emulatorEnabled =>
      kDebugMode &&
      kIsWeb &&
      PlannerV2EmulatorSafety.classroomParticipation &&
      PlannerV2EmulatorSafety.enabled &&
      PlannerV2EmulatorSafety.permitted(
        enabled: true,
        stagingEnabled: PlannerV2StagingSafety.stagingEnabled,
        projectId: PlannerV2StagingSafety.requiredStagingProjectId,
        originHost: Uri.base.host,
      ) &&
      FirebaseService.isAvailable;

  static bool get cloudEnabled =>
      cloudEnabledFlag &&
      !PlannerV2EmulatorSafety.enabled &&
      FirebaseService.isAvailable;

  static bool get enabled => emulatorEnabled || cloudEnabled;

  /// Trusted server-backed grading-period & vault repository (via Cloud
  /// Functions when explicitly opted in or in local emulator mode).
  static bool get periodsAvailable =>
      (emulatorEnabled || cloudEnabled || cloudPeriodsFlag) &&
      FirebaseService.isAvailable &&
      FirebaseAuth.instance.currentUser != null;

  static FirestoreGradingPeriodRepository periodRepositoryFor(String ownerId) {
    if (emulatorEnabled) {
      return repositoryFor(ownerId);
    }
    final auth = FirebaseAuth.instance;
    final database = FirebaseFirestore.instance;
    if (!FirebaseService.isAvailable || auth.currentUser?.uid != ownerId) {
      throw StateError('A signed-in Firebase account is required.');
    }
    return FirestoreGradingPeriodRepository.cloud(
      firestore: database,
      auth: auth,
      functions: FirebaseFunctions.instanceFor(region: 'us-central1'),
    );
  }

  static FirestoreGradingPeriodRepository repositoryFor(String ownerId) {
    if (!enabled) {
      throw StateError(
          'Classroom participation is not enabled for this build.');
    }
    final auth = FirebaseAuth.instance;
    final database = FirebaseFirestore.instance;
    if (auth.currentUser?.uid != ownerId) {
      throw StateError('A signed-in teacher account is required.');
    }
    if (emulatorEnabled) {
      if (database.app.options.projectId !=
              PlannerV2EmulatorSafety.demoProjectId ||
          database.settings.host != '127.0.0.1:8180' ||
          database.settings.sslEnabled != false) {
        throw StateError('A signed-in classroom emulator is required.');
      }
      return FirestoreGradingPeriodRepository.emulator(
          firestore: database, auth: auth, port: 8180);
    }
    return FirestoreGradingPeriodRepository.cloud(
        firestore: database, auth: auth);
  }

  static ParticipationPeriodRecorder recorderFor(
      String ownerId, ParticipationPeriodStore store) {
    if (emulatorEnabled) {
      return _CoordinatorParticipationRecorder(ownerId, store);
    }
    return _CloudFunctionParticipationRecorder(ownerId, store);
  }
}

class _CoordinatorParticipationRecorder implements ParticipationPeriodRecorder {
  const _CoordinatorParticipationRecorder(this.ownerId, this.store);

  final String ownerId;
  @override
  final ParticipationPeriodStore store;

  @override
  Future<ParticipationPeriodSnapshot> record({
    required LessonScope scope,
    required Iterable<String> roster,
    required String newAssessmentId,
    required DateTime at,
    required int expectedRevision,
    ParticipationEvent? event,
  }) async {
    // Recheck the same emulator/account gate before sending an ID token.
    EmulatorClassroomParticipation.repositoryFor(ownerId);
    if (scope.ownerId != ownerId || (event != null && event.scope != scope)) {
      throw StateError('Participation account or lesson changed.');
    }
    final operationId = event?.operationId ?? 'start-${scope.occurrenceId}';
    final kind = switch (event?.kind) {
      null => 'start',
      ParticipationEventKind.deduction => 'deduct',
      ParticipationEventKind.overrideScore => 'correct',
      ParticipationEventKind.undo => 'undo',
    };
    final auth = FirebaseAuth.instance;
    final token = await auth.currentUser!.getIdToken();
    if (token == null || auth.currentUser?.uid != ownerId) {
      throw StateError('Participation account changed.');
    }
    final response = await http
        .post(
          Uri.parse('http://127.0.0.1:8787/participation'),
          headers: {
            'Authorization': 'Bearer $token',
            'Content-Type': 'application/json',
          },
          body: jsonEncode({
            'kind': kind,
            'classId': scope.classId,
            'periodId': scope.periodId,
            'lessonId': scope.occurrenceId,
            'startsAt': scope.startsAt.toIso8601String(),
            'at': at.toUtc().toIso8601String(),
            'expectedRevision': expectedRevision,
            'operationId': operationId,
            if (event != null) 'studentId': event.studentId,
            if (kind == 'deduct') 'reason': event!.reason!.name,
            if (kind == 'correct') ...{
              'score': event!.points,
              'explanation': event.note,
            },
            if (kind == 'undo') 'targetOperationId': event!.targetOperationId,
          }),
        )
        .timeout(const Duration(seconds: 35));
    if (response.statusCode != 200 || auth.currentUser?.uid != ownerId) {
      throw StateError('Participation save could not be confirmed.');
    }
    final receipt = (jsonDecode(response.body) as Map)['receipt'] as Map;
    if (receipt['operationId'] != operationId ||
        receipt['periodId'] != scope.periodId ||
        receipt['revision'] != expectedRevision + 1) {
      throw StateError('Unexpected participation receipt.');
    }

    // Read back the persisted grade and history. Never synthesize local marks
    // from the command or fall back to a client-side write.
    final saved = await store.load();
    final lesson = saved.lessons.where((row) => row.scope == scope).single;
    if (auth.currentUser?.uid != ownerId ||
        saved.revision < expectedRevision + 1 ||
        (event != null &&
            !lesson.events.any((stored) => stored.sameIntent(event)))) {
      throw StateError('Participation readback could not be confirmed.');
    }
    return saved;
  }
}

class _CloudFunctionParticipationRecorder
    implements ParticipationPeriodRecorder {
  const _CloudFunctionParticipationRecorder(this.ownerId, this.store);

  final String ownerId;
  @override
  final ParticipationPeriodStore store;

  @override
  Future<ParticipationPeriodSnapshot> record({
    required LessonScope scope,
    required Iterable<String> roster,
    required String newAssessmentId,
    required DateTime at,
    required int expectedRevision,
    ParticipationEvent? event,
  }) async {
    EmulatorClassroomParticipation.repositoryFor(ownerId);
    if (scope.ownerId != ownerId || (event != null && event.scope != scope)) {
      throw StateError('Participation account or lesson changed.');
    }
    final operationId = event?.operationId ?? 'start-${scope.occurrenceId}';
    final kind = switch (event?.kind) {
      null => 'start',
      ParticipationEventKind.deduction => 'deduct',
      ParticipationEventKind.overrideScore => 'correct',
      ParticipationEventKind.undo => 'undo',
    };
    final auth = FirebaseAuth.instance;
    if (auth.currentUser?.uid != ownerId) {
      throw StateError('Participation account changed.');
    }
    final callable = FirebaseFunctions.instanceFor(region: 'us-central1')
        .httpsCallable(
      'recordClassroomParticipation',
      options: HttpsCallableOptions(timeout: const Duration(seconds: 35)),
    );
    final result = await callable.call<dynamic>({
      'kind': kind,
      'classId': scope.classId,
      'periodId': scope.periodId,
      'lessonId': scope.occurrenceId,
      'startsAt': scope.startsAt.toIso8601String(),
      'at': at.toUtc().toIso8601String(),
      'expectedRevision': expectedRevision,
      'operationId': operationId,
      if (event != null) 'studentId': event.studentId,
      if (kind == 'deduct') 'reason': event!.reason!.name,
      if (kind == 'correct') ...{
        'score': event!.points,
        'explanation': event.note,
      },
      if (kind == 'undo') 'targetOperationId': event!.targetOperationId,
    });
    if (auth.currentUser?.uid != ownerId) {
      throw StateError('Participation account changed.');
    }
    final body = Map<String, dynamic>.from(result.data as Map);
    final receipt = Map<String, dynamic>.from(body['receipt'] as Map);
    if (receipt['operationId'] != operationId ||
        receipt['periodId'] != scope.periodId ||
        receipt['revision'] != expectedRevision + 1) {
      throw StateError('Unexpected participation receipt.');
    }

    final saved = await store.load();
    final lesson = saved.lessons.where((row) => row.scope == scope).single;
    if (auth.currentUser?.uid != ownerId ||
        saved.revision < expectedRevision + 1 ||
        (event != null &&
            !lesson.events.any((stored) => stored.sameIntent(event)))) {
      throw StateError('Participation readback could not be confirmed.');
    }
    return saved;
  }
}
