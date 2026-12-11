import 'package:flutter/foundation.dart';
import 'package:gradeflow/config/planner_v2_staging_safety.dart';
import 'package:gradeflow/config/planner_v2_emulator_safety.dart';
import 'package:gradeflow/config/gradeflow_existing_project_preview.dart';
import 'package:gradeflow/config/gradeflow_live_v2_release.dart';

/// Dedicated, opt-in staging only. Never authorizes production or local demo access.
class EquipmentStagingSafety {
  const EquipmentStagingSafety._();
  static const projectId = 'gradeflow-staging-20261204';
  static const enabled = bool.fromEnvironment('GRADEFLOW_EQUIPMENT_STAGING');

  static bool permitted({
    required bool enabled, required bool staging, required bool preview,
    required bool synthetic, required bool live, required bool emulator,
    required bool isWeb, required String configuredProject, required Uri origin,
  }) => enabled && staging && !preview && !synthetic && !live && !emulator &&
    isWeb && configuredProject == projectId && origin.scheme == 'https' &&
    !origin.hasPort && origin.userInfo.isEmpty &&
    (origin.host == '$projectId.web.app' || origin.host == '$projectId.firebaseapp.com');

  static bool get routeAvailable => permitted(
    enabled: enabled, staging: PlannerV2StagingSafety.stagingEnabled,
    preview: GradeFlowExistingProjectPreview.enabled,
    synthetic: GradeFlowExistingProjectPreview.syntheticOnly,
    live: GradeFlowLiveV2Release.enabled, emulator: PlannerV2EmulatorSafety.enabled,
    isWeb: kIsWeb, configuredProject: PlannerV2StagingSafety.requiredStagingProjectId,
    origin: Uri.base);
}
