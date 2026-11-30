import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';

import '../config/planner_v2_emulator_safety.dart';
import '../config/planner_v2_staging_safety.dart';
import '../repositories/firestore_grading_period_repository.dart';
import 'firebase_service.dart';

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
}
