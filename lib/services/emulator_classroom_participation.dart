import 'dart:convert';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import '../config/planner_v2_emulator_safety.dart';
import '../config/planner_v2_staging_safety.dart';
import '../repositories/firestore_grading_period_repository.dart';
import 'firebase_service.dart';
import 'lesson_participation_ledger.dart';
import 'participation_period_transaction.dart';

/// Shared by the classroom writer and gradebook reader in the loopback beta.
abstract final class EmulatorClassroomParticipation {
  static bool get enabled =>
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

  static FirestoreGradingPeriodRepository repositoryFor(String ownerId) {
    if (!enabled)
      throw StateError('Classroom participation requires the emulator.');
    final auth = FirebaseAuth.instance;
    final database = FirebaseFirestore.instance;
    if (auth.currentUser?.uid != ownerId ||
        database.app.options.projectId !=
            PlannerV2EmulatorSafety.demoProjectId ||
        database.settings.host != '127.0.0.1:8180' ||
        database.settings.sslEnabled != false) {
      throw StateError('A signed-in classroom emulator is required.');
    }
    return FirestoreGradingPeriodRepository.emulator(
        firestore: database, auth: auth, port: 8180);
  }

  static ParticipationPeriodRecorder recorderFor(
      String ownerId, ParticipationPeriodStore store) {
    return _CoordinatorParticipationRecorder(ownerId, store);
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
