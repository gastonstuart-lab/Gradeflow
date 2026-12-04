import 'package:flutter_test/flutter_test.dart';
import 'package:gradeflow/config/gradeflow_live_v2_release.dart';
import 'package:gradeflow/config/planner_v2_staging_safety.dart';

void main() {
  test('live release enables approved classroom without staging or preview mode', () {
    expect(GradeFlowLiveV2Release.enabled, isTrue,
        reason: 'Release builds must preserve GRADEFLOW_LIVE_CLASSROOM_V2=true.');
    expect(PlannerV2StagingSafety.authenticatedV2Mode, isTrue);
    expect(PlannerV2StagingSafety.protectedTestingMode, isFalse);
    expect(PlannerV2StagingSafety.stagingEnabled, isFalse);
  });
}
