import 'package:flutter_test/flutter_test.dart';
import 'package:gradeflow/config/gradeflow_live_v2_release.dart';
import 'package:gradeflow/config/planner_v2_emulator_safety.dart';
import 'package:gradeflow/config/planner_v2_staging_safety.dart';
import 'package:gradeflow/services/emulator_classroom_participation.dart';

void main() {
  test(
      'live Stage 2B release build enables Classroom V2, grading periods, and saved participation cleanly',
      () {
    expect(GradeFlowLiveV2Release.enabled, isTrue,
        reason: 'Release builds must preserve GRADEFLOW_LIVE_CLASSROOM_V2=true.');
    expect(EmulatorClassroomParticipation.cloudPeriodsFlag, isTrue,
        reason:
            'Release builds must preserve GRADEFLOW_CLOUD_GRADING_PERIODS=true.');
    expect(EmulatorClassroomParticipation.cloudEnabledFlag, isTrue,
        reason:
            'Release builds must preserve GRADEFLOW_CLOUD_CLASSROOM_PARTICIPATION=true.');
    expect(PlannerV2StagingSafety.authenticatedV2Mode, isTrue);
    expect(PlannerV2StagingSafety.protectedTestingMode, isFalse);
    expect(PlannerV2StagingSafety.stagingEnabled, isFalse);
    expect(PlannerV2EmulatorSafety.enabled, isFalse);
  });
}
