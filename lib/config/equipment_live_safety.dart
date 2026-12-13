import 'package:flutter/foundation.dart';
import 'package:gradeflow/config/gradeflow_existing_project_preview.dart';
import 'package:gradeflow/config/planner_v2_emulator_safety.dart';
import 'package:gradeflow/config/planner_v2_firebase_config.dart';
import 'package:gradeflow/config/planner_v2_staging_safety.dart';

/// Opt-in live production gate for Equipment Centre on gradeflow-20260113.
class EquipmentLiveSafety {
  const EquipmentLiveSafety._();

  static const projectId = 'gradeflow-20260113';
  static const enabled = bool.fromEnvironment(
    'GRADEFLOW_LIVE_EQUIPMENT',
    defaultValue: false,
  );

  static bool permitted({
    required bool enabled,
    required bool staging,
    required bool preview,
    required bool synthetic,
    required bool emulator,
    required bool isWeb,
    required String configuredProject,
    required Uri origin,
  }) =>
      enabled &&
      !staging &&
      !preview &&
      !synthetic &&
      !emulator &&
      isWeb &&
      configuredProject == projectId &&
      origin.scheme == 'https' &&
      !origin.hasPort &&
      origin.userInfo.isEmpty &&
      (origin.host == '$projectId.web.app' ||
          origin.host == '$projectId.firebaseapp.com');

  static bool get routeAvailable => permitted(
        enabled: enabled,
        staging: PlannerV2StagingSafety.stagingEnabled,
        preview: GradeFlowExistingProjectPreview.enabled,
        synthetic: GradeFlowExistingProjectPreview.syntheticOnly,
        emulator: PlannerV2EmulatorSafety.enabled,
        isWeb: kIsWeb,
        configuredProject: !PlannerV2StagingSafety.stagingEnabled
            ? PlannerV2FirebaseConfig.currentPlatform.projectId
            : '',
        origin: Uri.base,
      );
}
