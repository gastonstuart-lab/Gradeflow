import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:gradeflow/config/gradeflow_live_v2_release.dart';
import 'package:gradeflow/services/auth_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('production-configured registration rejects local account creation', () async {
    SharedPreferences.setMockInitialValues({'classes': 'preserve fictional sentinel'});
    final auth = AuthService();
    try {
      expect(await auth.register('new@example.invalid', 'Fictional Teacher', null), isFalse);
      expect(auth.currentUser, isNull);
      expect(auth.isAuthenticated, isFalse);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString('users'), isNull);
      expect(prefs.getString('current_user'), isNull);
      expect(prefs.getString('classes'), 'preserve fictional sentinel');
    } finally {
      auth.dispose();
    }
  }, skip: !GradeFlowLiveV2Release.enabled);
}
