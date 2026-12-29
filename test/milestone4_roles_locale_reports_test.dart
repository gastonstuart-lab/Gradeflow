import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gradeflow/components/admin/admin_reports_view.dart';
import 'package:gradeflow/models/school_calendar_models.dart';
import 'package:gradeflow/models/school_notice_models.dart';
import 'package:gradeflow/nav.dart';
import 'package:gradeflow/providers/app_providers.dart';
import 'package:gradeflow/repositories/attendance_followup_repository.dart';
import 'package:gradeflow/screens/admin_workspace_screen.dart';
import 'package:gradeflow/services/attendance_followup_service.dart';
import 'package:gradeflow/services/auth_service.dart';
import 'package:gradeflow/services/locale_controller.dart';
import 'package:gradeflow/services/school_calendar_service.dart';
import 'package:gradeflow/theme.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  test('NoticeAccessGrant parses officeScopes/departments and preserves legacy defaults',
      () {
    final legacyAdmin = NoticeAccessGrant.tryFromData('u-admin', {
      'active': true,
      'schoolKey': 'demo-school',
      'displayName': 'Alex Chen',
      'role': 'admin',
      'audienceIds': ['all-staff'],
    });
    expect(legacyAdmin?.hasOfficeScope(OfficeScopes.academicAffairs), isTrue);
    expect(legacyAdmin?.hasOfficeScope(OfficeScopes.attendanceOffice), isTrue);
    expect(legacyAdmin?.hasOfficeScope(OfficeScopes.equipmentAdmin), isFalse);

    final scopedEquip = NoticeAccessGrant.tryFromData('u-equip', {
      'active': true,
      'schoolKey': 'demo-school',
      'displayName': 'Pat Lin',
      'role': 'admin',
      'audienceIds': ['all-staff'],
      'officeScopes': ['equipment_admin', 'unknown_bad_scope'],
      'departments': ['it-ops'],
    });
    expect(scopedEquip?.officeScopes, [OfficeScopes.equipmentAdmin]);
    expect(scopedEquip?.departments, ['it-ops']);
    expect(scopedEquip?.hasOfficeScope(OfficeScopes.equipmentAdmin), isTrue);
    expect(scopedEquip?.hasOfficeScope(OfficeScopes.academicAffairs), isFalse);

    final leader = NoticeAccessGrant.tryFromData('u-lead', {
      'active': true,
      'schoolKey': 'demo-school',
      'displayName': 'Principal Wu',
      'role': 'admin',
      'audienceIds': ['all-staff'],
      'officeScopes': ['leadership'],
    });
    expect(leader?.hasOfficeScope(OfficeScopes.academicAffairs), isTrue);
    expect(leader?.hasOfficeScope(OfficeScopes.equipmentAdmin), isTrue);
  });

  test('LocaleController persists EN <-> Traditional Chinese across reloads',
      () async {
    final ctrl1 = LocaleController();
    await ctrl1.load();
    expect(ctrl1.isZh, isFalse);

    await ctrl1.toggle();
    expect(ctrl1.isZh, isTrue);
    expect(ctrl1.localeCode, 'zh_TW');

    final ctrl2 = LocaleController();
    await ctrl2.load();
    expect(ctrl2.isZh, isTrue);
    ctrl1.dispose();
    ctrl2.dispose();
  });

  test('buildUtf8BomCsv emits UTF-8 BOM and safely escapes quotes/commas', () {
    final csv = buildUtf8BomCsv(
      const ['Class', 'Note'],
      const [
        ['J2A Science', '林美雅, "Lab 2"'],
      ],
    );
    expect(csv.startsWith('\uFEFF'), isTrue);
    expect(csv, contains('"林美雅, ""Lab 2"""'));
  });

  testWidgets(
      'Admin V2 renders People, Exams & grades (role-gated), Reports, and Office Switcher with persisted locale',
      (tester) async {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    const admin = NoticeAccessGrant(
      uid: 'u-admin',
      schoolKey: 'demo-school',
      displayName: 'Alex Chen',
      role: NoticeStaffRole.admin,
      audienceIds: ['all-staff'],
      canPublishAudiences: ['all-staff'],
      officeScopes: [
        OfficeScopes.academicAffairs,
        OfficeScopes.attendanceOffice,
        OfficeScopes.leadership,
      ],
    );
    final attRepo = InMemoryAttendanceFollowUpRepository(
      grants: {'u-admin': admin},
    );
    final attSvc = AttendanceFollowUpService(
      repository: attRepo,
      useCloudBackend: true,
    );
    await attSvc.bindForUid('u-admin');

    final calRepo = InMemorySchoolCalendarRepository(
      grants: {'u-admin': admin},
    );
    await calRepo.publishCalendar(
      PublishedSchoolCalendar(
        schoolKey: 'demo-school',
        sourceFileName: 'Calendar.xlsx',
        publishedByName: 'Alex Chen',
        publishedAt: DateTime.utc(2026, 12, 30),
        events: const [
          PublishedSchoolEvent(
            title: 'Midterm Assessment Week',
            startIso: '2026-12-30',
            endIso: '2027-01-03',
          ),
        ],
      ),
    );
    final calSvc = SchoolCalendarService(
      repository: calRepo,
      useCloudBackend: true,
    );
    await calSvc.bindForUid('u-admin');

    final localeCtrl = LocaleController();
    await localeCtrl.load();

    addTearDown(() {
      localeCtrl.dispose();
      calSvc.dispose();
      calRepo.dispose();
      attSvc.dispose();
      attRepo.dispose();
    });

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<AuthService>(create: (_) => AuthService()),
          ChangeNotifierProvider<AttendanceFollowUpService>.value(
            value: attSvc,
          ),
          ChangeNotifierProvider<SchoolCalendarService>.value(value: calSvc),
          ChangeNotifierProvider<LocaleController>.value(value: localeCtrl),
          ChangeNotifierProvider<ThemeModeNotifier>(
            create: (_) => ThemeModeNotifier(),
          ),
        ],
        child: MaterialApp(
          theme: lightTheme,
          home: const AdminWorkspaceScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // Office Switcher replaces hardcoded pill when user holds multiple scopes.
    expect(find.byKey(const ValueKey('admin-office-switcher')), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('admin-nav-people')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('admin-people-classes-view')), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('admin-nav-exams')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('admin-exams-grades-view')), findsOneWidget);
    expect(find.text('Midterm Assessment Week'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('admin-nav-reports')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('admin-reports-view')), findsOneWidget);
    expect(find.byKey(const ValueKey('reports-export-cover-btn')), findsOneWidget);

    // Persisted bilingual toggle updates LocaleController
    await tester.tap(find.byKey(const ValueKey('admin-locale-toggle')));
    await tester.pumpAndSettle();
    expect(localeCtrl.isZh, isTrue);
    expect(find.text('報表中心'), findsWidgets);
  });

  test('postAuthDestination keeps Office user on /admin except explicit dual-role override',
      () {
    expect(
      AppRouter.postAuthDestination(AppRoutes.osHome, isOfficeUser: true),
      AppRoutes.admin,
    );
    expect(
      AppRouter.postAuthDestination(AppRoutes.admin, isOfficeUser: false),
      AppRoutes.osHome,
    );
  });
}
